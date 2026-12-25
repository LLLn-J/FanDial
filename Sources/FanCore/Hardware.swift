import Foundation

public struct Fan: Equatable, Sendable {
    public let index: Int
    public let range: ClosedRange<Double>
    /// Measured speed, in rpm.
    public var speed: Double
    /// Speed the SMC is steering towards, in rpm.
    public var target: Double
    /// True while a fixed speed is set. False while macOS drives the fan.
    public var isManual: Bool

    public init(index: Int, range: ClosedRange<Double>, speed: Double, target: Double, isManual: Bool) {
        self.index = index
        self.range = range
        self.speed = speed
        self.target = target
        self.isManual = isManual
    }
}

public struct Temperatures: Equatable, Sendable {
    public var cpu: Double
    public var gpu: Double
    /// Hottest single CPU or GPU sensor.
    public var hottest: Double
}

public protocol FanHardware {
    var fanCount: Int { get }
    func fans() throws -> [Fan]
    func hottest() throws -> Double
    func setManual(_ index: Int, rpm: Double) throws
    func setAuto(_ index: Int) throws
}

public struct NoSensorsError: Error, CustomStringConvertible {
    public let description = "No CPU or GPU temperature sensors responded"
}

/// Fans and temperature sensors of an M5-generation Mac.
/// `F<n>md` is the mode (0 = macOS, 1 = fixed speed) and `F<n>Tg` the target in rpm.
public final class SMCHardware: FanHardware {
    private let smc: SMC
    private let ranges: [ClosedRange<Double>]
    private let cpuKeys: [String]
    private let gpuKeys: [String]

    public var fanCount: Int { ranges.count }

    public init() throws {
        smc = try SMC()
        ranges = try (0..<Int(smc.byte("FNum"))).map { [smc] in
            try smc.float("F\($0)Mn")...smc.float("F\($0)Mx")
        }
        let keys = smc.floatKeys(prefixes: ["Tp", "Tg"])
        cpuKeys = keys.filter { $0.hasPrefix("Tp") }
        gpuKeys = keys.filter { $0.hasPrefix("Tg") }
    }

    public func fans() throws -> [Fan] {
        try ranges.enumerated().map { index, range in
            Fan(
                index: index,
                range: range,
                speed: try smc.float("F\(index)Ac"),
                target: try smc.float("F\(index)Tg"),
                isManual: try smc.byte("F\(index)md") == 1
            )
        }
    }

    public func temperatures() throws -> Temperatures {
        let cpu = values(cpuKeys), gpu = values(gpuKeys)
        guard let hottest = (cpu + gpu).max() else { throw NoSensorsError() }
        return Temperatures(cpu: average(cpu), gpu: average(gpu), hottest: hottest)
    }

    public func hottest() throws -> Double {
        try temperatures().hottest
    }

    public func setManual(_ index: Int, rpm: Double) throws {
        try smc.setByte("F\(index)md", 1)
        try smc.setFloat("F\(index)Tg", rpm)
        guard try smc.byte("F\(index)md") == 1 else { throw SMCError.notApplied(key: "F\(index)md") }
    }

    public func setAuto(_ index: Int) throws {
        try smc.setByte("F\(index)md", 0)
        guard try smc.byte("F\(index)md") != 1 else { throw SMCError.notApplied(key: "F\(index)md") }
    }

    /// Sensors of sleeping cores report zero or nonsense, so only plausible readings count.
    private func values(_ keys: [String]) -> [Double] {
        keys.compactMap { try? smc.float($0) }.filter { (5...130).contains($0) }
    }

    private func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}
