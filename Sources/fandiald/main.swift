// Root helper. Holds the fans at a fixed speed while FanDial asks for it,
// and gives them back to macOS when FanDial quits, crashes or the Mac sleeps.

import CSMC
import FanCore
import Foundation
import IOKit.pwr_mgt
import os

let log = Logger(subsystem: "local.fandial", category: "helper")

@MainActor
final class Service {
    private let controller: FanController
    private var clients: Set<ObjectIdentifier> = []
    private var idleSince = ContinuousClock.now
    private var timer: DispatchSourceTimer?
    private var terminate: DispatchSourceSignal?
    fileprivate var powerPort: io_connect_t = 0

    init() throws {
        controller = try FanController(hardware: SMCHardware())
    }

    func start() {
        signal(SIGTERM, SIG_IGN)
        let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminate.setEventHandler { [unowned self] in quit("terminated") }
        terminate.resume()
        self.terminate = terminate

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(200))
        timer.setEventHandler { [unowned self] in tick() }
        timer.resume()
        self.timer = timer

        watchPower()
    }

    func connected(_ client: ObjectIdentifier) {
        clients.insert(client)
    }

    func disconnected(_ client: ObjectIdentifier) {
        clients.remove(client)
        idleSince = .now
        _ = perform("client left") { try controller.release(client) }
    }

    func hold(_ rpm: [Double], for client: ObjectIdentifier) -> String? {
        perform("hold \(rpm.map { Int($0) })") { try controller.hold(rpm, for: client) }
    }

    func release(_ client: ObjectIdentifier) -> String? {
        perform("release") { try controller.release(client) }
    }

    /// launchd starts the helper again as soon as FanDial needs it, so don't linger.
    private func tick() {
        if clients.isEmpty, idleSince.duration(to: .now) > .seconds(10) { quit("idle") }
        do { try controller.tick() } catch {
            log.error("gave the fans back to macOS: \(error, privacy: .public)")
        }
    }

    /// Failing here makes launchd start the helper again, which retries giving the fans back.
    private func quit(_ reason: String) {
        exit(perform(reason) { try controller.releaseAll() } == nil ? 0 : 1)
    }

    private func perform(_ action: String, _ body: () throws -> Void) -> String? {
        do {
            try body()
            log.notice("\(action, privacy: .public)")
            return nil
        } catch {
            log.error("\(action, privacy: .public) failed: \(error, privacy: .public)")
            return String(describing: error)
        }
    }

    // The SMC drops a fixed speed during sleep, so hand over cleanly and take it back on wake.
    private func watchPower() {
        var port: IONotificationPortRef?
        var notifier: io_object_t = 0
        powerPort = IORegisterForSystemPower(nil, &port, { _, _, message, argument in
            MainActor.assumeIsolated { service.powerChanged(message, argument) }
        }, &notifier)
        if let port { IONotificationPortSetDispatchQueue(port, .main) }
    }

    fileprivate func powerChanged(_ message: UInt32, _ argument: UnsafeMutableRawPointer?) {
        switch message {
        case smc_msg_will_sleep:
            _ = perform("sleep") { try controller.suspend() }
            IOAllowPowerChange(powerPort, Int(bitPattern: argument))
        case smc_msg_can_sleep:
            IOAllowPowerChange(powerPort, Int(bitPattern: argument))
        case smc_msg_did_wake:
            _ = perform("wake") { try controller.resume() }
        default:
            break
        }
    }
}

/// One connected client.
final class Session: NSObject, FanHelper {
    private let id: ObjectIdentifier
    init(id: ObjectIdentifier) { self.id = id }

    func hold(_ rpm: [Double], reply: @escaping @Sendable (String?) -> Void) {
        DispatchQueue.main.async { [id] in reply(service.hold(rpm, for: id)) }
    }

    func release(reply: @escaping @Sendable (String?) -> Void) {
        DispatchQueue.main.async { [id] in reply(service.release(id)) }
    }
}

final class Acceptor: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let id = ObjectIdentifier(connection)
        connection.exportedInterface = NSXPCInterface(with: FanHelper.self)
        connection.exportedObject = Session(id: id)
        connection.invalidationHandler = { DispatchQueue.main.async { service.disconnected(id) } }
        DispatchQueue.main.async { service.connected(id) }
        connection.resume()
        return true
    }
}

// launchd passes the code requirement that identifies the installed FanDial app.
guard CommandLine.arguments.count == 2 else {
    log.error("missing client requirement")
    exit(0)
}

let service: Service
do { service = try Service() } catch {
    log.error("can't start: \(error, privacy: .public)")
    exit(0)
}
service.start()

let acceptor = Acceptor()
let listener = NSXPCListener(machServiceName: Helper.label)
listener.setConnectionCodeSigningRequirement(CommandLine.arguments[1])
listener.delegate = acceptor
listener.resume()
dispatchMain()
