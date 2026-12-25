import CSMC
import Foundation

public enum SMCError: Error, CustomStringConvertible {
    case unavailable(kern_return_t)
    case failed(key: String, status: kern_return_t, result: UInt8)
    case unexpectedType(key: String)
    case notApplied(key: String)

    public var description: String {
        switch self {
        case .unavailable(let status):
            "Can't open the SMC (0x\(String(UInt32(bitPattern: status), radix: 16)))"
        case .failed(let key, let status, _) where status == kIOReturnNotPrivileged:
            "Writing \(key) needs root"
        case .failed(let key, let status, let result):
            "\(key) failed (0x\(String(UInt32(bitPattern: status), radix: 16)), SMC 0x\(String(result, radix: 16)))"
        case .unexpectedType(let key):
            "\(key) has an unexpected type"
        case .notApplied(let key):
            "\(key) was accepted but did not change"
        }
    }
}

/// Typed access to SMC keys. Not thread-safe: use one instance per queue or actor.
public final class SMC {
    private var connection: io_connect_t = 0

    public init() throws {
        let status = smc_open(&connection)
        guard status == KERN_SUCCESS else { throw SMCError.unavailable(status) }
    }

    deinit { IOServiceClose(connection) }

    public func byte(_ key: String) throws -> UInt8 {
        try read(key, size: 1)[0]
    }

    public func float(_ key: String) throws -> Double {
        let bytes = try read(key, size: 4)
        return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
    }

    public func setByte(_ key: String, _ value: UInt8) throws {
        try write(key, [value])
    }

    public func setFloat(_ key: String, _ value: Double) throws {
        try write(key, withUnsafeBytes(of: Float(value)) { Array($0) })
    }

    /// Every floating-point key whose name starts with one of `prefixes`.
    public func floatKeys(prefixes: [String]) -> [String] {
        guard let count = try? read("#KEY", size: 4) else { return [] }
        let total = count.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        var keys: [String] = []
        for index in 0..<total {
            var code: UInt32 = 0, result: UInt8 = 0
            guard smc_key_at(connection, index, &code, &result) == KERN_SUCCESS, result == 0 else { continue }
            let key = Self.name(code)
            guard prefixes.contains(where: key.hasPrefix) else { continue }
            var info = smc_info_t()
            guard smc_info(connection, code, &info, &result) == KERN_SUCCESS, result == 0,
                  info.type == Self.code("flt "), info.size == 4 else { continue }
            keys.append(key)
        }
        return keys
    }

    private func read(_ key: String, size: UInt32) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: Int(size)), result: UInt8 = 0
        let status = smc_read(connection, Self.code(key), size, &bytes, &result)
        guard status == KERN_SUCCESS, result == 0 else {
            throw SMCError.failed(key: key, status: status, result: result)
        }
        return bytes
    }

    private func write(_ key: String, _ bytes: [UInt8]) throws {
        var result: UInt8 = 0
        let status = smc_write(connection, Self.code(key), UInt32(bytes.count), bytes, &result)
        guard status == KERN_SUCCESS, result == 0 else {
            throw SMCError.failed(key: key, status: status, result: result)
        }
    }

    private static func code(_ key: String) -> UInt32 {
        key.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func name(_ code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }
}
