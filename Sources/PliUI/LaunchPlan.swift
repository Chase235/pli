import Foundation
import PliState
import PliProtocol

/// The app's half of starting a session (SPEC 6.2): the environment its launch spec carries. The helper builds the
/// command, names pli as the terminal and removes the families that name another one.
enum LaunchPlan {
    /// Set by terminals outside SPEC 6.2's families, or by the app's own settings, which no session needs.
    private static let droppedNames: Set<String> = ["LC_TERMINAL", "LC_TERMINAL_VERSION", "TERM_SESSION_ID"]
    private static let droppedPrefixes = ["PLI_"]

    /// The login environment a session starts from. Credentials pass through untouched. TMPDIR always leads to
    /// `runtime`, since a helper listens in the runtime folder of its own TMPDIR, and a launch with no locale at
    /// all gets a UTF-8 one, or wide text breaks. A `loginShell` replaces the inherited `SHELL`, so a frame starts the
    /// shell the account is set up with, however pli itself was launched. `cliFolder`, the bundle's folder holding `pli`,
    /// joins the end of `PATH`, so `pli` runs by name and one the user installed earlier still comes first.
    /// The record's key for a folder its frame's PATH gains (SPEC 11.15).
    static let pathFolderKey = "pathFolder"

    @MainActor static func environment(
        base: [String: String], runtime: RuntimeDirectory, locale: String, loginShell: String? = nil, room: Room = .personal,
        home: String = NSHomeDirectory(), record: SessionRecord? = nil, cliFolder: String? = nil
    ) -> [String: String] {
        var environment = base.filter { key, _ in
            !droppedNames.contains(key) && !droppedPrefixes.contains { key.hasPrefix($0) }
        }
        // The room's login and anything else its spec sets, fixed for the session's life.
        let launch = RoomLaunch(home: home, record: record, defaults: .standard)
        for (key, value) in RoomCatalog.spec(room)?.environment(launch) ?? [:] { environment[key] = value }
        if RuntimeDirectory.default(environment: environment) != runtime {
            environment["TMPDIR"] = runtime.temporaryDirectory
        }
        if let loginShell { environment["SHELL"] = loginShell }
        // The record's own folder is where setup found `claude` off the login PATH, which the frame needs to run it.
        for folder in [cliFolder, record?.extras[pathFolderKey]?.string].compactMap({ $0 }) {
            let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            environment["PATH"] = path.split(separator: ":").contains(Substring(folder)) ? path : path + ":" + folder
        }
        if ["LANG", "LC_ALL", "LC_CTYPE"].allSatisfy({ environment[$0] == nil }) {
            environment["LANG"] = utf8Locale(locale)
        }
        return environment
    }

    static func utf8Locale(_ identifier: String) -> String {
        let base = identifier.split(separator: "@").first.map(String.init) ?? ""
        let allowed = base.allSatisfy { $0.isASCII && ($0.isLetter || $0 == "_") }
        return base.contains("_") && allowed ? base + ".UTF-8" : "en_US.UTF-8"
    }

    static func name(worktree: String, home: String) -> String {
        if worktree == home { return "~" }
        let last = URL(fileURLWithPath: worktree).lastPathComponent
        return last.isEmpty ? worktree : last
    }
}

extension RuntimeDirectory {
    /// The folder this runtime folder sits in, which a helper takes from its TMPDIR.
    var temporaryDirectory: String {
        let base = path.dropLast(Self.name.count + 1)
        return base.isEmpty ? "/" : String(base)
    }
}
