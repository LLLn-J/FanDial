import Foundation

public struct InvalidSpeedsError: Error, CustomStringConvertible {
    public let description = "Expected one speed per fan"
}

/// Decides who drives the fans: macOS, or the client that most recently asked for a fixed speed.
/// Not thread-safe. The helper calls it from the main queue.
public final class FanController {
    /// A fixed speed holds until the hottest sensor averages `hot`. From there the fans speed up,
    /// reaching full speed at `critical`. Short spikes are smoothed out over about 12 seconds.
    static let hot = 100.0
    static let critical = 110.0
    static let smoothing = 0.15
    /// Failed ticks in a row before a fixed speed is abandoned.
    static let patience = 5

    private let hardware: any FanHardware
    private var holds: [(client: ObjectIdentifier, rpm: [Double])] = []
    private var heat: Double?
    private var isAsleep = false
    private var mustGiveBack = false
    private var failures = 0

    public init(hardware: any FanHardware) throws {
        self.hardware = hardware
        try giveBack() // A crashed helper may have left a fixed speed behind.
    }

    /// Holds each fan at a fixed speed for `client`, within the fan's own limits.
    public func hold(_ rpm: [Double], for client: ObjectIdentifier) throws {
        let fans = try hardware.fans()
        guard rpm.count == fans.count, rpm.allSatisfy(\.isFinite) else { throw InvalidSpeedsError() }
        holds.removeAll { $0.client == client }
        holds.append((client, zip(rpm, fans).map { rpm, fan in
            min(max(rpm, fan.range.lowerBound), fan.range.upperBound)
        }))
        do { try apply() } catch {
            try? releaseAll()
            throw error
        }
    }

    public func release(_ client: ObjectIdentifier) throws {
        holds.removeAll { $0.client == client }
        try apply()
    }

    public func releaseAll() throws {
        holds = []
        try giveBack()
    }

    public func suspend() throws {
        isAsleep = true
        try giveBack()
    }

    public func resume() throws {
        isAsleep = false
        try tick()
    }

    /// Call every 2 seconds. Speeds hot fans up, and takes back fans the system has reclaimed.
    public func tick() throws {
        if mustGiveBack { try giveBack() }
        guard !holds.isEmpty, !isAsleep else { return }
        do {
            let now = try hardware.hottest()
            heat = heat.map { $0 + (now - $0) * Self.smoothing } ?? min(now, Self.hot)
            try apply()
            failures = 0
        } catch {
            // Never hold the fans blind, but one bad reading, such as right after waking, is worth a retry.
            failures += 1
            if failures >= Self.patience {
                holds = []
                failures = 0
            }
            try? giveBack()
            throw error
        }
    }

    private func apply() throws {
        guard let rpm = holds.last?.rpm, !isAsleep else { return try giveBack() }
        for (fan, rpm) in zip(try hardware.fans(), rpm) {
            let target = speed(rpm, limit: fan.range.upperBound)
            if !fan.isManual || abs(fan.target - target) >= 1 {
                try hardware.setManual(fan.index, rpm: target)
            }
        }
    }

    /// Adds the overheating boost, in steps of 100 rpm so the fans don't hunt.
    private func speed(_ rpm: Double, limit: Double) -> Double {
        guard let heat, heat > Self.hot else { return rpm }
        let share = min((heat - Self.hot) / (Self.critical - Self.hot), 1)
        let boost = ((limit - rpm) * share / 100).rounded(.up) * 100
        return min(rpm + boost, limit)
    }

    /// Tries every fan even if one fails. `tick` keeps retrying until all of them are back.
    private func giveBack() throws {
        heat = nil
        mustGiveBack = false
        var failure: (any Error)?
        for index in 0..<hardware.fanCount {
            do { try hardware.setAuto(index) } catch { failure = failure ?? error }
        }
        if let failure {
            mustGiveBack = true
            throw failure
        }
    }
}
