import Foundation

public enum Helper {
    /// launchd label, Mach service name and file name of the root helper.
    public static let label = "local.fandial.helper"
}

/// Implemented by the root helper. A nil reply means success, otherwise it is the error text.
@objc public protocol FanHelper {
    /// Holds each fan at a fixed speed, in rpm, until released or until this connection closes.
    func hold(_ rpm: [Double], reply: @escaping @Sendable (String?) -> Void)
    func release(reply: @escaping @Sendable (String?) -> Void)
}
