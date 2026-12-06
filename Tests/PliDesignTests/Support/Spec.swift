import CoreGraphics
import Foundation
import Testing

/// docs/SPEC.md as the repository holds it, so the constants and the page cannot drift apart.
struct Spec {
    let text: String

    init() throws {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
    }

    /// Ends at the next heading of the same level or above, so a section keeps its subsections.
    func section(_ heading: String) throws -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let start = try #require(lines.firstIndex { $0.hasPrefix(heading) }, "SPEC.md has no heading \(heading)")
        let level = lines[start].prefix { $0 == "#" }.count
        let end = lines[(start + 1)...].firstIndex { line in
            let marks = line.prefix { $0 == "#" }.count
            return marks > 0 && marks <= level && line.dropFirst(marks).hasPrefix(" ")
        } ?? lines.endIndex
        return lines[(start + 1)..<end].joined(separator: "\n")
    }

    static func rows(under header: String, in body: String) throws -> [[String]] {
        let lines = body.split(separator: "\n").map(String.init)
        let start = try #require(lines.firstIndex { $0.hasPrefix(header) }, "no table under \(header)")
        return lines.dropFirst(start + 2).prefix { $0.hasPrefix("|") }.map { row in
            row.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }
}

/// A length as the spec writes it: 10, not 10.0.
func written(_ value: CGFloat) -> String {
    value == value.rounded() ? String(Int(value)) : String(Double(value))
}
