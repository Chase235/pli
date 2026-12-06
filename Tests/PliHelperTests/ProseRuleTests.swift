import Foundation
import Testing

/// The repository's prose rules, checked over the targets the helper and the `pli` command are built from.
@Suite struct ProseRuleTests {
    private static let folders = [
        "Sources/PliHelperCore", "Sources/PliHelper", "Sources/PliCLI", "Sources/PliClient", "Sources/PliSpawn",
        "Tests/PliHelperTests",
    ]

    private static func files() -> [String] {
        let manager = FileManager.default
        return folders.flatMap { folder -> [String] in
            let root = TestPaths.packageRoot + "/" + folder
            let found = manager.enumerator(atPath: root)?.compactMap { $0 as? String } ?? []
            return found.filter { $0.hasSuffix(".swift") || $0.hasSuffix(".c") || $0.hasSuffix(".h") }.map { root + "/" + $0 }
        }
    }

    @Test func noFileUsesABannedWordADashOrAnArrow() throws {
        // Spelled in two parts, so this file does not match itself.
        let banned = "sig" + "nals"
        var broken: [String] = []
        let files = Self.files()
        #expect(files.count > 30)
        for path in files {
            let text = try String(contentsOfFile: path, encoding: .utf8)
            for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let bad = line.lowercased().contains(banned) || line.unicodeScalars.contains { scalar in
                    scalar.value == 0x2013 || scalar.value == 0x2014 || (0x2190 ... 0x21FF).contains(scalar.value)
                        || (0x27F0 ... 0x27FF).contains(scalar.value) || (0x2900 ... 0x297F).contains(scalar.value)
                }
                if bad { broken.append("\(path.dropFirst(TestPaths.packageRoot.count + 1)):\(number + 1)") }
            }
        }
        #expect(broken.isEmpty, "\(broken)")
    }
}
