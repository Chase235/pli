import Foundation
import PliGit

/// How the Setup frame's Claude Code starts: named Setup, on Sonnet, with the guide appended to its system prompt and
/// pli's own commands allowed without asking, and the person's opening line as its first prompt.
enum SetupLaunch {
    static let opening = "Show me around pli."
    static let frameName = "Setup"
    /// Anthropic's Claude Code setup page, read 2026-12-15.
    static let installPage = URL(string: "https://code.claude.com/docs/en/setup")!

    static func arguments(guide: String, command: String) -> [String] {
        // `--allowedTools` takes every word up to the next option, so `--` ends its list before the opening line.
        ["-n", frameName, "--model", "sonnet", "--append-system-prompt-file", guide, "--allowedTools", "Bash(\(command) *)", "--", opening]
    }

    /// The folder that holds `claude`: where a login shell finds it, then the native installer's folders, never the app's
    /// own PATH, which a Dock launch leaves bare. A folder off the login PATH must ride with the frame (`pathFolder`).
    static func claudeFolder(
        searchPath: [String], home: String, isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String? {
        let folders = searchPath + [home + "/.local/bin", home + "/.claude/local"]
        return folders.first { isExecutable($0 + "/claude") }
    }
}

/// What setup reads from the Mac: where a login shell looks for programs, the guide, and whether a file runs. The app's
/// own launch sets ``AppController/setup`` to ``live``; a controller a test builds has none, so it never starts setup.
public struct SetupHost: Sendable {
    var searchPath: @Sendable () async -> [String]
    var template: @Sendable () -> String?
    var isExecutable: @Sendable (String) -> Bool

    public static let live = SetupHost(
        searchPath: { await ToolResolver().resolve().searchPath }, template: { SetupGuide.template(.main) },
        isExecutable: { FileManager.default.isExecutableFile(atPath: $0) })
}

/// Setup starts by itself once, on a launch that found no saved state, so no one who has used pli before sees it.
enum SetupTrigger {
    static let startedKey = "setupStarted"

    static func claim(fresh: Bool, defaults: UserDefaults) -> Bool {
        guard fresh, !defaults.bool(forKey: startedKey) else { return false }
        defaults.set(true, forKey: startedKey)
        return true
    }
}
