import Foundation
import PliDesign
@testable import PliUI
import Testing

/// The bots file, from SPEC 11.16: `grok-bots.json` in pli's state folder lists the bots a person named,
/// a missing or malformed file lists none, and a bot without a known mark takes the marks in order.
@Suite struct GrokBotFileTests {
    private func write(_ text: String) throws -> URL {
        let support = try GrokTestBots.folder()
        try Data(text.utf8).write(to: support.appending(path: "grok-bots.json"))
        return support
    }

    @Test func aMissingOrMalformedFileListsNoBots() throws {
        #expect(GrokBotFile.bots(in: try GrokTestBots.folder()).isEmpty)
        for text in ["", "{", #"{"name": "Fern"}"#, #"[{"name": "Fern"}]"#, #"[{"name": 4, "role": "Plants"}]"#] {
            #expect(GrokBotFile.bots(in: try write(text)).isEmpty, "\(text)")
        }
    }

    @Test func theFileKeepsItsOrderAndNamedMarks() throws {
        let support = try write(#"""
            [{"name": "Fern", "role": "Plants", "mark": "tab"}, {"name": "Dory", "role": "Recipes", "mark": "orbit"}]
            """#)
        #expect(GrokBotFile.bots(in: support) == [
            GrokBot(name: "Fern", role: "Plants", mark: .tab), GrokBot(name: "Dory", role: "Recipes", mark: .orbit),
        ])
    }

    @Test func anUnknownOrMissingMarkTakesTheMarksInOrder() {
        let entries = [
            GrokBotFile.Entry(name: "Ludo", role: "Games"), GrokBotFile.Entry(name: "Fern", role: "Plants", mark: "wedge"),
            GrokBotFile.Entry(name: "Dory", role: "Recipes", mark: "star"), GrokBotFile.Entry(name: "Kestrel", role: "Travel"),
        ]
        #expect(GrokBotFile.bots(from: entries).map(\.mark) == [.orbit, .wedge, .explore, .squares], "a named mark is skipped")
        let eight = (1...8).map { GrokBotFile.Entry(name: "Bot \($0)", role: "Role") }
        #expect(GrokBotFile.bots(from: eight).map(\.mark) == GrokMark.allCases + [.wedge], "past seven they start again")
    }

    @Test func anEntryItWouldRefuseIsSkippedAndTheFirstOfANameWins() {
        let entries = [
            GrokBotFile.Entry(name: "Fern", role: "Plants"), GrokBotFile.Entry(name: "fern", role: "Again"),
            GrokBotFile.Entry(name: "Has_Underscore", role: "Role"), GrokBotFile.Entry(name: "Dory", role: ""),
            GrokBotFile.Entry(name: "Kestrel", role: "Travel"),
        ]
        #expect(GrokBotFile.bots(from: entries).map(\.name) == ["Fern", "Kestrel"])
        #expect(GrokBotFile.bots(from: entries).map(\.mark) == [.wedge, .orbit])
    }

    @Test func aNameAndARoleHaveLimits() {
        #expect(GrokBotFile.nameProblem("Fern") == nil && GrokBotFile.nameProblem(String(repeating: "a", count: 32)) == nil)
        #expect(GrokBotFile.nameProblem(String(repeating: "a", count: 33)) == "a bot's name is at most 32 characters")
        #expect(GrokBotFile.nameProblem("Fern_2") == "a bot's name cannot hold an underscore")
        #expect(GrokBotFile.nameProblem("Sc\u{7}out") == "a bot's name cannot hold a control character")
        #expect(GrokBotFile.nameProblem("") == "a bot's name cannot be blank or start or end with a space")
        #expect(GrokBotFile.nameProblem(" Fern") == "a bot's name cannot be blank or start or end with a space")
        #expect(GrokBotFile.roleProblem("Day trips") == nil && GrokBotFile.roleProblem(String(repeating: "r", count: 40)) == nil)
        #expect(GrokBotFile.roleProblem(String(repeating: "r", count: 41)) == "a bot's role is at most 40 characters")
        #expect(GrokBotFile.roleProblem("Line\nbreak") == "a bot's role cannot hold a control character")
        #expect(GrokBotFile.roleProblem(" ") == "a bot's role cannot be blank")
    }

    @Test func keepingABotAppendsItOrReplacesItInPlace() throws {
        let support = try GrokTestBots.folder().appending(path: "pli", directoryHint: .isDirectory)
        #expect((try? GrokBotFile.keep(GrokBotFile.Entry(name: "Fern", role: "Plants", mark: "tab"), in: support).get())?.count == 1)
        _ = GrokBotFile.keep(GrokBotFile.Entry(name: "Dory", role: "Recipes"), in: support)
        let kept = try GrokBotFile.keep(GrokBotFile.Entry(name: "FERN", role: "Reading"), in: support).get()
        #expect(kept == [
            GrokBotFile.Entry(name: "FERN", role: "Reading", mark: "tab"), GrokBotFile.Entry(name: "Dory", role: "Recipes"),
        ], "a name in any case replaces its bot where it stood, and keeps its mark unless a new one comes")
        #expect(GrokBotFile.entries(in: support) == kept)
        let mode = try FileManager.default.attributesOfItem(atPath: GrokBotFile.url(in: support).path)[.posixPermissions]
        #expect(mode as? Int == 0o600, "the owner's alone, as state.json is")
        _ = GrokBotFile.keep(GrokBotFile.Entry(name: "Fern", role: "Reading", mark: "mast"), in: support)
        #expect(GrokBotFile.bots(in: support).first?.mark == .mast)
    }

    @Test func aMalformedFileIsNeverWrittenOver() throws {
        let support = try write("not a list")
        #expect(GrokBotFile.keep(GrokBotFile.Entry(name: "Fern", role: "Plants"), in: support) == .failure(.unread))
        #expect(try String(contentsOf: support.appending(path: "grok-bots.json"), encoding: .utf8) == "not a list")
    }

    @Test func aFileOverItsCapReadsAsMalformed() throws {
        let entry = #"[{"name": "Fern", "role": "Plants"}"#
        let padding = String(repeating: " ", count: GrokBotFile.maxBytes - entry.utf8.count - 1)
        let support = try write(entry + padding + "]")
        #expect(GrokBotFile.bots(in: support).map(\.name) == ["Fern"], "64 KiB reads")
        try Data((entry + padding + " ]").utf8).write(to: GrokBotFile.url(in: support))
        #expect(GrokBotFile.entries(in: support) == nil && GrokBotFile.bots(in: support).isEmpty, "a byte more does not")
        #expect(GrokBotFile.keep(GrokBotFile.Entry(name: "Dory", role: "Recipes"), in: support) == .failure(.unread))
    }

    @Test func theRoomTakesThirtyTwoBots() throws {
        let entries = (1...40).map { GrokBotFile.Entry(name: "Bot \($0)", role: "Role") }
        #expect(GrokBotFile.bots(from: entries).map(\.name) == (1...32).map { "Bot \($0)" }, "the first 32")
        let support = try GrokTestBots.folder()
        for entry in entries.prefix(32) { _ = GrokBotFile.keep(entry, in: support) }
        #expect(GrokBotFile.keep(GrokBotFile.Entry(name: "Fern", role: "Plants"), in: support) == .failure(.full))
        #expect(GrokBotFile.entries(in: support)?.count == 32)
        let replaced = try GrokBotFile.keep(GrokBotFile.Entry(name: "bot 7", role: "Plants"), in: support).get()
        #expect(replaced.count == 32 && replaced[6] == GrokBotFile.Entry(name: "bot 7", role: "Plants"), "a full list still replaces")
    }
}

/// Whether a Keychain item is there, asked of `security` without `-w`, so the key itself is never read.
@Suite struct KeychainItemTests {
    @Test func existenceAsksWithoutReadingTheKey() throws {
        let bin = try GrokTestBots.folder()
        let security = bin.appending(path: "security")
        func script(_ body: String) throws {
            try Data("#!/bin/sh\n\(body)".utf8).write(to: security)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: security.path)
        }
        try script("[ \"$*\" = \"find-generic-password -a pli -s pli-grok-build-api-key\" ] || exit 2\necho 'keychain: attributes'\n")
        #expect(KeychainItem.exists(service: GrokClient.service, account: GrokClient.account, executable: security))
        try script("exit 44\n")
        #expect(!KeychainItem.exists(service: GrokClient.service, account: GrokClient.account, executable: security))
        try script("sleep 5\n")
        #expect(!KeychainItem.exists(service: "s", account: "a", executable: security, timeout: 0.2), "a locked keychain's prompt is no")
    }
}
