import FanCore
import Foundation

/// `FanDial status`, `FanDial 4500` and `FanDial full` for use from Terminal.
@MainActor
enum Terminal {
    static func status() throws {
        try printReading(SMCHardware())
    }

    /// Holds every fan at `rpm`, or at full speed, until Ctrl-C.
    static func hold(_ rpm: Double?) async throws {
        let hardware = try SMCHardware()
        let speeds = try hardware.fans().map { rpm ?? $0.range.upperBound }
        let client = HelperClient()
        client.onRestart = { Task { try? await client.hold(speeds) } }
        try await client.hold(speeds)
        while true {
            try printReading(hardware)
            try await Task.sleep(for: .seconds(1))
        }
    }

    private static func printReading(_ hardware: SMCHardware) throws {
        let temperatures = try hardware.temperatures()
        let fans = try hardware.fans().map { fan in
            "fan \(fan.index) \(Int(fan.speed)) → \(Int(fan.target)) rpm \(fan.isManual ? "fixed" : "auto")"
        }
        let heat = "CPU \(Int(temperatures.cpu))°  GPU \(Int(temperatures.gpu))°  hottest \(Int(temperatures.hottest))°"
        print(([heat] + fans).joined(separator: "  |  "))
        fflush(stdout)
    }
}
