import FanCore
import Foundation

struct HelperError: Error, CustomStringConvertible {
    let description: String
}

/// Connection to the root helper. The helper gives the fans back to macOS as soon as it closes,
/// so quitting or crashing never leaves them at a fixed speed.
/// XPC calls its handlers on a background queue, so they are all marked `@Sendable`.
@MainActor
final class HelperClient {
    /// Called when the helper restarts and has forgotten what it was asked to hold.
    var onRestart: (() -> Void)?
    private var connection: NSXPCConnection?

    func hold(_ rpm: [Double]) async throws {
        try await call { helper, reply in helper.hold(rpm, reply: reply) }
    }

    /// Also disconnects, so that the helper can exit while macOS drives the fans.
    func release() async throws {
        try await call { helper, reply in helper.release(reply: reply) }
        connection?.invalidate()
        connection = nil
    }

    private func call(_ body: (any FanHelper, @escaping @Sendable (String?) -> Void) -> Void) async throws {
        let connection = connection ?? connect()
        // launchd doesn't report a helper it can't start, and can take 10 seconds to restart a crashed one.
        let timeout = Task {
            try await Task.sleep(for: .seconds(12))
            connection.invalidate()
        }
        defer { timeout.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable error in
                continuation.resume(throwing: error)
            }
            body(proxy as! any FanHelper) { @Sendable failure in
                if let failure {
                    continuation.resume(throwing: HelperError(description: failure))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func connect() -> NSXPCConnection {
        let connection = NSXPCConnection(machServiceName: Helper.label, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: (any FanHelper).self)
        connection.interruptionHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.onRestart?() }
        }
        connection.invalidationHandler = { @Sendable [weak self, id = ObjectIdentifier(connection)] in
            Task { @MainActor in
                guard let self, let current = self.connection, ObjectIdentifier(current) == id else { return }
                self.connection = nil
            }
        }
        connection.resume()
        self.connection = connection
        return connection
    }
}
