import Foundation

/// The guide the Setup frame's Claude Code reads as an appended system prompt: `Resources/setup.md`, with the path of
/// pli's command line tool written in, and the sections a build replaces swapped in.
enum SetupGuide {
    static let cliMark = "{{pli}}"
    static let fileName = "setup.md"

    /// Bodies by heading, replacing the shipped ones. A build with other rooms sets its own here.
    @MainActor static var sections: [String: String] = [:]

    /// The path as one shell word, single-quoted only when it has to be. The guide and the allowed-tools rule both use
    /// this spelling, so the agent's command matches the rule as written.
    static func command(cli: String) -> String {
        let plain = !cli.isEmpty && cli.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"), UInt8(ascii: "0") ... UInt8(ascii: "9"):
                true
            case UInt8(ascii: "_"), UInt8(ascii: "@"), UInt8(ascii: "%"), UInt8(ascii: "+"), UInt8(ascii: ":"), UInt8(ascii: ","),
                 UInt8(ascii: "."), UInt8(ascii: "/"), UInt8(ascii: "-"):
                true
            default:
                false
            }
        }
        return plain ? cli : "'" + cli.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    static func compose(_ template: String, command: String, sections: [String: String]) -> String {
        var lines: [String] = []
        var skipping = false
        for line in template.components(separatedBy: "\n") {
            if line.hasPrefix("## ") {
                skipping = false
                lines.append(line)
                if let body = sections[String(line.dropFirst(3))] {
                    lines.append(contentsOf: body.trimmingCharacters(in: .newlines).components(separatedBy: "\n"))
                    lines.append("")
                    skipping = true
                }
            } else if !skipping {
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n").replacingOccurrences(of: cliMark, with: command)
    }

    static func template(_ bundle: Bundle) -> String? {
        bundle.url(forResource: "setup", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// Written fresh each run, so a guide from an older pli never stays.
    static func write(_ text: String, to stateDirectory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
        let url = stateDirectory.appending(path: fileName)
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }
}
