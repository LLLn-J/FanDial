import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = FanModel()
    private var menuBar: MenuBar?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menuBar = MenuBar(model: model)
        self.menuBar = menuBar
        Task {
            Task { await model.start() }
            try? await Task.sleep(for: .milliseconds(500)) // First reading and menu bar layout.
            if model.helper != .ready { menuBar.open() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        menuBar?.open()
        return false
    }
}

@MainActor
func runInTerminal(_ body: @escaping @MainActor () async throws -> Void) -> Never {
    Task {
        do {
            try await body()
            exit(0)
        } catch {
            print("FanDial: \(error)")
            exit(1)
        }
    }
    dispatchMain()
}

switch CommandLine.arguments.dropFirst().first {
case "status":
    runInTerminal { try Terminal.status() }
case "full":
    runInTerminal { try await Terminal.hold(nil) }
case let speed? where Double(speed) != nil:
    runInTerminal { try await Terminal.hold(Double(speed)) }
default:
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
}
