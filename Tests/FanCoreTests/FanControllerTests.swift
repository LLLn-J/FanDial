import Testing
@testable import FanCore

/// Two fans with the limits of a 14-inch M5 Pro MacBook Pro, held in memory.
private final class FakeHardware: FanHardware {
    struct Failure: Error {}

    let limits: [ClosedRange<Double>] = [2000...8400, 2000...9072]
    var manual = [false, false]
    var targets = [2200.0, 2376.0]
    var temperature: Double? = 60
    var writes = 0
    var failingManual: Int?
    var failingAuto: Int?

    var fanCount: Int { limits.count }

    func fans() -> [Fan] {
        limits.indices.map {
            Fan(index: $0, range: limits[$0], speed: targets[$0], target: targets[$0], isManual: manual[$0])
        }
    }

    func hottest() throws -> Double {
        guard let temperature else { throw Failure() }
        return temperature
    }

    func setManual(_ index: Int, rpm: Double) throws {
        if failingManual == index { throw Failure() }
        writes += 1
        manual[index] = true
        targets[index] = rpm
    }

    func setAuto(_ index: Int) throws {
        if failingAuto == index { throw Failure() }
        manual[index] = false
    }
}

private final class Client {
    var id: ObjectIdentifier { ObjectIdentifier(self) }
}

struct FanControllerTests {
    private let hardware = FakeHardware()
    private let app = Client(), other = Client()

    private func tick(_ controller: FanController, times: Int) throws {
        for _ in 0..<times { try controller.tick() }
    }

    @Test func startsByGivingFansBackToMacOS() throws {
        hardware.manual = [true, true]
        _ = try FanController(hardware: hardware)
        #expect(hardware.manual == [false, false])
    }

    @Test func holdsTheRequestedSpeedWithoutRewritingIt() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([4000, 4500], for: app.id)
        try tick(controller, times: 10)
        #expect(hardware.manual == [true, true])
        #expect(hardware.targets == [4000, 4500])
        #expect(hardware.writes == 2)
    }

    @Test func staysWithinEachFansLimits() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([0, 99999], for: app.id)
        #expect(hardware.targets == [2000, 9072])
    }

    @Test(arguments: [[], [3000], [3000, 3000, 3000], [.nan, 3000], [3000, .infinity]])
    func rejectsInvalidSpeeds(_ rpm: [Double]) throws {
        let controller = try FanController(hardware: hardware)
        #expect(throws: InvalidSpeedsError.self) { try controller.hold(rpm, for: app.id) }
        #expect(hardware.manual == [false, false])
    }

    @Test func sustainedHeatRaisesFansToFullSpeedThenLetsThemSettle() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)

        hardware.temperature = 115
        try tick(controller, times: 40)
        #expect(hardware.targets == [8400, 9072])

        hardware.temperature = 70
        try tick(controller, times: 40)
        #expect(hardware.targets == [3000, 3000])
    }

    @Test func shortSpikesDontMoveTheFans() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)
        hardware.temperature = 75
        try tick(controller, times: 5)
        hardware.temperature = 106
        try tick(controller, times: 3)
        #expect(hardware.targets == [3000, 3000])
    }

    @Test func boostNeverSlowsAFanDown() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([8400, 9072], for: app.id)
        for temperature in stride(from: 60.0, through: 130, by: 5) {
            hardware.temperature = temperature
            try controller.tick()
            #expect(hardware.targets == [8400, 9072])
        }
    }

    @Test func givesFansBackWhileSensorsFailAndRecovers() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)
        hardware.temperature = nil
        #expect(throws: FakeHardware.Failure.self) { try controller.tick() }
        #expect(hardware.manual == [false, false])
        hardware.temperature = 60
        try controller.tick()
        #expect(hardware.manual == [true, true])
        #expect(hardware.targets == [3000, 3000])
    }

    @Test func abandonsTheHoldAfterRepeatedFailures() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)
        hardware.temperature = nil
        for _ in 0..<FanController.patience {
            #expect(throws: FakeHardware.Failure.self) { try controller.tick() }
        }
        hardware.temperature = 60
        try controller.tick()
        #expect(hardware.manual == [false, false])
    }

    @Test func givesBothFansBackWhenOneCantBeSet() throws {
        let controller = try FanController(hardware: hardware)
        hardware.failingManual = 1
        #expect(throws: FakeHardware.Failure.self) { try controller.hold([3000, 3000], for: app.id) }
        #expect(hardware.manual == [false, false])
    }

    @Test func keepsRetryingUntilEveryFanIsBack() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)
        hardware.failingAuto = 0
        #expect(throws: FakeHardware.Failure.self) { try controller.release(app.id) }
        #expect(hardware.manual == [true, false])
        hardware.failingAuto = nil
        try controller.tick()
        #expect(hardware.manual == [false, false])
    }

    @Test func takesBackAFanTheSystemReclaimed() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)
        hardware.manual[1] = false
        try controller.tick()
        #expect(hardware.manual == [true, true])
    }

    @Test func latestHoldWinsAndEarlierOneResumes() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([3000, 3000], for: app.id)
        try controller.hold([6000, 6000], for: other.id)
        #expect(hardware.targets == [6000, 6000])
        try controller.release(other.id)
        #expect(hardware.targets == [3000, 3000])
        try controller.release(app.id)
        #expect(hardware.manual == [false, false])
    }

    @Test func handsOverDuringSleepAndResumesOnWake() throws {
        let controller = try FanController(hardware: hardware)
        try controller.hold([5000, 5000], for: app.id)
        try controller.suspend()
        try controller.tick()
        #expect(hardware.manual == [false, false])
        try controller.resume()
        #expect(hardware.manual == [true, true])
        #expect(hardware.targets == [5000, 5000])
    }
}
