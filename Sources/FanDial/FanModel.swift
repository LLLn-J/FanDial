import FanCore
import Observation
import ServiceManagement
import os

/// Reads the SMC off the main thread.
actor FanReader {
    private var hardware: SMCHardware?

    func read() throws -> (fans: [Fan], temperatures: Temperatures) {
        let hardware = try hardware ?? SMCHardware()
        self.hardware = hardware
        return (try hardware.fans(), try hardware.temperatures())
    }
}

@MainActor @Observable
final class FanModel {
    enum Mode: String, CaseIterable {
        case auto, manual, full
    }

    enum HelperState {
        case missing, installing, failed, ready
    }

    private(set) var fans: [Fan] = []
    private(set) var temperatures: Temperatures?
    private(set) var helper: HelperState = HelperInstaller.isInstalled ? .ready : .missing
    private(set) var mode = Mode.auto
    /// Mode that could not be applied. Cleared by the next choice.
    private(set) var failed: Mode?
    /// Chosen speed of each fan in manual mode, as a share of its range.
    private(set) var levels: [Double]
    private(set) var isLinked: Bool
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored private var isPanelOpen = false
    @ObservationIgnored private let reader = FanReader()
    @ObservationIgnored private let client = HelperClient()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let log = Logger(subsystem: "local.fandial", category: "app")
    @ObservationIgnored private var sender: Task<Void, Never>?
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var missedReadings = 0

    init() {
        levels = defaults.array(forKey: "levels") as? [Double] ?? []
        isLinked = defaults.object(forKey: "linked") as? Bool ?? true
    }

    func start() async {
        client.onRestart = { [weak self] in
            guard let self, mode != .auto else { return }
            apply()
        }
        await refresh()
        if helper == .ready, let saved = defaults.string(forKey: "mode").flatMap(Mode.init), saved != .auto {
            select(saved)
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(isPanelOpen ? 1 : 3), tolerance: .milliseconds(300))
            await refresh()
        }
    }

    func panelOpened() {
        isPanelOpen = true
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if helper == .ready || helper == .missing { helper = HelperInstaller.isInstalled ? .ready : .missing }
        Task { await refresh() }
    }

    func panelClosed() {
        isPanelOpen = false
    }

    // MARK: State shown in the panel

    /// Mode the fans are actually in. Nil while another app holds them.
    var activeMode: Mode? {
        mode == .auto && sender == nil && fans.contains(where: \.isManual) ? nil : mode
    }

    /// Speed requested for a fan, in rpm. Nil while macOS decides.
    func requestedSpeed(of fan: Fan) -> Double? {
        switch mode {
        case .auto: nil
        case .manual: speed(level(of: fan), in: fan.range)
        case .full: fan.range.upperBound
        }
    }

    /// True while the helper runs a fan faster than requested because the Mac is too hot.
    func isBoosted(_ fan: Fan) -> Bool {
        guard mode == .manual, fan.isManual, let requested = requestedSpeed(of: fan) else { return false }
        return sender == nil && fan.target > requested + 50
    }

    // MARK: Actions

    func select(_ mode: Mode) {
        guard helper == .ready, !fans.isEmpty else { return }
        if mode == .manual, levels.count != fans.count { adoptCurrentSpeeds() }
        self.mode = mode
        failed = nil
        missedReadings = 0
        defaults.set(mode.rawValue, forKey: "mode")
        apply()
    }

    func setLevel(_ level: Double, of fan: Fan) {
        guard mode == .manual, levels.indices.contains(fan.index) else { return }
        let level = min(max(level, 0), 1)
        levels = isLinked ? levels.map { _ in level } : levels.enumerated().map { $0 == fan.index ? level : $1 }
        defaults.set(levels, forKey: "levels")
        apply()
    }

    func toggleLinked() {
        isLinked.toggle()
        defaults.set(isLinked, forKey: "linked")
        if isLinked, let first = fans.first, let highest = levels.max() { setLevel(highest, of: first) }
    }

    func toggleOpensAtLogin() {
        do {
            if opensAtLogin { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            log.error("login item: \(error, privacy: .public)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    func installHelper() {
        helper = .installing
        Task {
            try? await Task.sleep(for: .milliseconds(50)) // Lets the button redraw before the prompt blocks.
            do {
                try HelperInstaller.install()
                helper = HelperInstaller.isInstalled ? .ready : .failed
            } catch HelperInstaller.Failure.cancelled {
                helper = .missing
            } catch {
                log.error("install: \(String(describing: error), privacy: .public)")
                helper = .failed
            }
        }
    }

    // MARK: Talking to the helper

    /// Sends the current choice. Slider drags are sent at most every 150 ms, and the last value always is.
    private func apply() {
        isStale = true
        guard sender == nil else { return }
        sender = Task {
            while isStale {
                isStale = false
                await send()
                try? await Task.sleep(for: .milliseconds(150))
            }
            sender = nil
        }
    }

    private func send() async {
        let sent = mode
        do {
            if sent == .auto { try await client.release() } else { try await client.hold(fans.compactMap(requestedSpeed)) }
        } catch {
            log.error("\(sent.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
            if mode == sent { fail() }
        }
        await refresh()
    }

    private func fail() {
        failed = mode
        mode = .auto
        isStale = false
    }

    private func refresh() async {
        guard let reading = try? await reader.read() else { return }
        fans = reading.fans
        temperatures = reading.temperatures

        // The helper lets go when it can't control the fans safely. Sleep and wake take a moment, so allow for that.
        let isHeld = mode == .auto || sender != nil || fans.allSatisfy(\.isManual)
        missedReadings = isHeld ? 0 : missedReadings + 1
        if missedReadings > 5 {
            fail()
            apply() // Makes sure the helper has let go as well.
        }
    }

    // MARK: Speeds

    private func level(of fan: Fan) -> Double {
        levels.indices.contains(fan.index) ? levels[fan.index] : 0
    }

    private func speed(_ level: Double, in range: ClosedRange<Double>) -> Double {
        let speed = range.lowerBound + level * (range.upperBound - range.lowerBound)
        return min((speed / 50).rounded() * 50, range.upperBound)
    }

    /// Manual mode starts from what the fans are doing now.
    private func adoptCurrentSpeeds() {
        let current = fans.map { fan in
            min(max((fan.speed - fan.range.lowerBound) / (fan.range.upperBound - fan.range.lowerBound), 0), 1)
        }
        levels = isLinked ? current.map { _ in current.max() ?? 0 } : current
    }
}
