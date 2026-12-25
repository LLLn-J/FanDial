import AppKit
import FanCore
import Security

/// Installs the root helper that is allowed to write fan speeds.
/// The helper only accepts the exact build of FanDial that installed it.
@MainActor
enum HelperInstaller {
    enum Failure: Error {
        case cancelled
        case failed(String)
    }

    private static let binaryPath = "/Library/PrivilegedHelperTools/\(Helper.label)"
    private static let jobPath = "/Library/LaunchDaemons/\(Helper.label).plist"
    private static let bundledBinary = Bundle.main.bundleURL.appending(path: "Contents/Helpers/fandiald")
    private static let script = Bundle.main.bundleURL.appending(path: "Contents/Resources/helper.sh")

    /// True when the installed helper and its launchd job match this build.
    static var isInstalled: Bool {
        guard let job, let installed = NSDictionary(contentsOfFile: jobPath) else { return false }
        return installed == job as NSDictionary
            && FileManager.default.contentsEqual(atPath: binaryPath, andPath: bundledBinary.path)
    }

    /// Shows the macOS administrator prompt, then copies the helper into place and starts it.
    static func install() throws {
        guard let job else { throw Failure.failed("This build of FanDial has no code signature") }
        let plist = FileManager.default.temporaryDirectory.appending(path: "\(Helper.label).plist")
        try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: plist)
        defer { try? FileManager.default.removeItem(at: plist) }

        let command = [script.path, "install", plist.path]
            .map { "'" + $0.replacing("'", with: #"'\''"#) + "'" }
            .joined(separator: " ")
        let literal = command.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
        let source = """
            do shell script "/bin/sh \(literal)" \
            with prompt "FanDial needs to install its fan helper." with administrator privileges
            """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return }
        if error[NSAppleScript.errorNumber] as? Int == userCanceledErr { throw Failure.cancelled }
        throw Failure.failed(error[NSAppleScript.errorMessage] as? String ?? "Unknown error")
    }

    private static let job: [String: Any]? = clientRequirement.map {
        [
            "Label": Helper.label,
            "ProgramArguments": [binaryPath, $0],
            "MachServices": [Helper.label: true],
            "KeepAlive": ["SuccessfulExit": false],
            "AssociatedBundleIdentifiers": ["local.fandial.app"],
        ]
    }

    /// Code requirement that only this build of FanDial satisfies.
    private static let clientRequirement: String? = {
        var code: SecCode?, staticCode: SecStaticCode?, requirement: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess
        else { return nil }
        return text as String?
    }()
}
