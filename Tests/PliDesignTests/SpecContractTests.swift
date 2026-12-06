import CoreGraphics
import Foundation
import Testing
import PliDesign

/// SPEC 15's tables, read off the page and held to the constants row by row.
@Suite struct SpecContractTests {
    let spec: Spec

    init() throws {
        spec = try Spec()
    }

    @Test func theTokenTableIsTheColorTokens() throws {
        let rows = try Spec.rows(under: "| Token | Graphite | Day |", in: spec.section("### 15.1 Color"))
        #expect(rows.map { unquoted($0[0]) } == ColorToken.allCases.map(\.rawValue))
        for row in rows {
            let token = try #require(ColorToken(rawValue: unquoted(row[0])), "15.1 names an unknown token \(row[0])")
            #expect(try color(row[1]) == ColorTokens.graphite[token], "\(token) in Graphite")
            #expect(try color(row[2]) == ColorTokens.day[token], "\(token) in Day")
        }
    }

    @Test func theTerminalTableIsTheTerminalPalettes() throws {
        let rows = try Spec.rows(under: "| Index | Graphite | Day |", in: spec.section("### 15.1 Color"))
        let hues = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        let names: [String] = hues + hues.map { "bright \($0)" }
        let labels: [String] = names.enumerated().map { "\($0.offset) \($0.element)" }
        #expect(rows.map { $0[0] } == labels + ["selection", "cursor"])
        for (index, row) in rows.prefix(16).enumerated() {
            #expect(try color(row[1]) == TerminalPalette.graphite.ansi[index], "ANSI \(index) in Graphite")
            #expect(try color(row[2]) == TerminalPalette.day.ansi[index], "ANSI \(index) in Day")
        }
        let selection = try #require(rows.first { $0[0] == "selection" })
        #expect(try color(selection[1]) == TerminalPalette.graphite.selection)
        #expect(try color(selection[2]) == TerminalPalette.day.selection)
        let cursor = try #require(rows.first { $0[0] == "cursor" })
        for (cell, appearance) in zip(cursor.dropFirst(), Appearance.allCases) {
            let parts = cell.components(separatedBy: ", glyph in ").map(unquoted)
            try #require(parts.count == 2, "a cursor cell names its block and its glyph: \(cell)")
            let block = try #require(ColorToken(rawValue: parts[0]))
            let glyph = try #require(ColorToken(rawValue: parts[1]))
            #expect(appearance.terminal.cursor == appearance.colors[block], "\(appearance) cursor")
            #expect(appearance.terminal.cursorText == appearance.colors[glyph], "\(appearance) cursor text")
        }
    }

    @Test func theDepthTableIsTheShadowLayers() throws {
        let rows = try Spec.rows(under: "| Level | Graphite | Day |", in: spec.section("### 15.4 Depth"))
        #expect(rows.count == Elevation.allCases.count)
        for row in rows {
            let level = try #require(Elevation.allCases.first { row[0].hasPrefix("\($0),") }, "15.4 names an unknown level \(row[0])")
            #expect(try layers(row[1]) == Depth.graphite[level], "\(level) in Graphite")
            #expect(try layers(row[2]) == Depth.day[level], "\(level) in Day")
        }
    }

    @Test func theHighlightAndTheScrimsAreWhatDepthWrites() throws {
        let depth = try spec.section("### 15.4 Depth")
        let (graphite, day) = (Depth.graphite.highlight, Depth.day.highlight)
        #expect(graphite.width == day.width, "15.4 gives one width for both palettes")
        let highlight = "A \(written(graphite.width)) pt highlight sits inside every card's top edge, with no blur: "
            + "white at \(percent(graphite.alpha)) percent in Graphite and \(percent(day.alpha)) percent in Day"
        let scrim = "lies over the content at \(hundredths(Motion.inactiveScrim(.graphite))) in Graphite "
            + "and \(hundredths(Motion.inactiveScrim(.day))) in Day, and at \(hundredths(Motion.liftedScrim)) while the frame is lifted"
        #expect(depth.contains(highlight), "15.4 should read: \(highlight)")
        #expect(depth.contains(scrim), "15.4 should read: \(scrim)")
    }

    private func unquoted(_ cell: String) -> String {
        cell.replacingOccurrences(of: "`", with: "")
    }

    private func color(_ cell: String) throws -> SRGB {
        let word = unquoted(cell)
        if word == "black" {
            return SRGB(hex: 0x000000)
        }
        let hex = try #require(word.hasPrefix("#") ? UInt32(word.dropFirst(), radix: 16) : nil, "not a color: \(cell)")
        return SRGB(hex: hex)
    }

    private func layers(_ cell: String) throws -> [ShadowLayer] {
        try cell.components(separatedBy: "; ").map { layer in
            let parts = layer.split(separator: " ").map(String.init)
            try #require(parts.count == 6, "a layer reads x, y, blur, spread, color and alpha: \(layer)")
            #expect(parts[0] == "0", "every layer falls straight down: \(layer)")
            let numbers = try [parts[1], parts[2], parts[3], parts[5]].map { part in
                try #require(Double(part), "not a number in \(layer)")
            }
            return ShadowLayer(offsetY: numbers[0], blur: numbers[1], spread: numbers[2], color: try color(parts[4]), alpha: numbers[3])
        }
    }

    private func percent(_ alpha: CGFloat) -> Int {
        Int((alpha * 100).rounded())
    }

    private func hundredths(_ value: CGFloat) -> String {
        String(format: "%.2f", Double(value))
    }
}
