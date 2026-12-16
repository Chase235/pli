import Darwin
import Foundation
import PliProtocol

extension SessionEnvironment {
    /// The running app's folders and helper. `PLI_SUPPORT_DIRECTORY` replaces Application Support/pli and `TMPDIR`
    /// moves the runtime folder, so a test run never touches the owner's own state or sessions.
    static func live(bundle: Bundle = .main, process: ProcessInfo = .processInfo) -> SessionEnvironment {
        let environment = process.environment
        let support = environment["PLI_SUPPORT_DIRECTORY"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support/pli", directoryHint: .isDirectory)
        let temporary = environment["TMPDIR"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSTemporaryDirectory()
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? Release.version
        let number = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return SessionEnvironment(
            runtime: (try? RuntimeDirectory(temporaryDirectory: temporary)) ?? .default(environment: environment),
            stateDirectory: support,
            helpersDirectory: support.appending(path: "helpers", directoryHint: .isDirectory),
            helperSource: helperSource(bundle), build: "pli \(version) (\(number))",
            processEnvironment: environment, home: NSHomeDirectory(), locale: Locale.current.identifier,
            loginShell: Account.loginShell(), cliFolder: cliFolder(bundle))
    }

    /// The bundle's `Contents/Resources/bin`, when the `pli` there runs.
    static func cliFolder(_ bundle: Bundle) -> String? {
        let folder = bundle.bundleURL.appending(path: "Contents/Resources/bin").path
        return FileManager.default.isExecutableFile(atPath: folder + "/pli") ? folder : nil
    }

    /// The bundled helper, or in a SwiftPM build the one beside the app's executable.
    static func helperSource(_ bundle: Bundle) -> URL? {
        let bundled = bundle.bundleURL.appending(path: "Contents/Helpers/pli-helper")
        let beside = bundle.executableURL?.deletingLastPathComponent().appending(path: "pli-helper")
        return [bundled, beside].compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
