import Foundation
import PliDesign
import PliMatch
import PliProtocol
import PliState
@testable import PliUI
import Testing

private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400

@MainActor private func entry(
    _ id: String, _ title: String, detail: String? = nil, kind: PaletteEntry.Kind = .command, shortcut: KeyEquivalent? = nil,
    run: @escaping @MainActor () -> Void = {}
) -> PaletteEntry {
    PaletteEntry(id: id, kind: kind, title: title, detail: detail, shortcut: shortcut, run: run)
}

@MainActor private let actions: [PaletteEntry] = [
    entry("a", "New Frame"), entry("b", "New Shell Frame"), entry("c", "New Worktree"), entry("d", "Close Frame"),
    entry("e", "Pin Worktree"), entry("f", "Command Palette"), entry("g", "Next Waiting Frame"),
]

@MainActor private func model(
    _ entries: [PaletteEntry], recency: PaletteRecency = PaletteRecency(), visible: Int = Metrics.CommandPalette.maxRows
) -> PaletteModel {
    PaletteModel(entries: entries, recency: recency, visibleRows: visible, now: { epoch })
}

@MainActor @Suite struct PaletteModelTests {
    @Test func anEmptyQueryListsEveryEntryInTheOrderItCameIn() {
        let palette = model(actions)
        #expect(palette.rows.map(\.entry.title) == actions.map(\.title))
        #expect(palette.selection == 0)
    }

    @Test func anExactPrefixOutranksAHigherScore() {
        let palette = model([entry("x", "Close Worktree Pane"), entry("y", "Pin Worktree"), entry("z", "Worktree Notes")])
        palette.query = "work"
        #expect(palette.rows.map(\.entry.id) == ["z", "y", "x"], "the prefix first, then the tighter fit")
    }

    @Test func fzyOrdersWhatThePrefixLeavesOpen() {
        let palette = model(actions)
        palette.query = "nf"
        #expect(palette.rows.map(\.entry.title).first == "New Frame")
        #expect(palette.rows.map(\.entry.title).contains("Next Waiting Frame"))
        #expect(!palette.rows.map(\.entry.title).contains("Close Frame"), "a query must be a subsequence")
    }

    @Test func useInTheLastTenDaysBreaksATie() {
        var recency = PaletteRecency()
        recency.recordUse(of: "q", at: epoch - day)
        let palette = model([entry("p", "Copy"), entry("q", "Copy")], recency: recency)
        palette.query = "cp"
        #expect(palette.rows.map(\.entry.id) == ["q", "p"])
    }

    @Test func useNeverOutranksAnExactPrefix() {
        var recency = PaletteRecency()
        for _ in 0..<6 { recency.recordUse(of: "far", at: epoch) }
        let palette = model([entry("far", "Pin Worktree"), entry("near", "Pin")], recency: recency)
        palette.query = "pin"
        #expect(palette.rows.map(\.entry.id) == ["near", "far"])
    }

    @Test func useHalvesEveryTenDays() {
        var recency = PaletteRecency()
        for _ in 0..<3 { recency.recordUse(of: "old", at: epoch - 10 * day) }
        recency.recordUse(of: "new", at: epoch)
        let palette = model([entry("new", "Copy"), entry("old", "Copy")], recency: recency)
        palette.query = "copy"
        #expect(palette.rows.map(\.entry.id) == ["old", "new"], "three uses ten days ago weigh 1.5 today")
        recency.recordUse(of: "new", at: epoch)
        let other = model([entry("new", "Copy"), entry("old", "Copy")], recency: recency)
        other.query = "copy"
        #expect(other.rows.map(\.entry.id) == ["new", "old"], "two uses today weigh two")
    }

    @Test func aTargetMatchesOnItsActionAndItsDetail() {
        let palette = model([
            entry("c", "New Frame"),
            entry("f1", "Frame 1", detail: "atlas / main", kind: .frame),
            entry("f2", "Frame 2", detail: "pli / ui-commands", kind: .frame),
        ])
        palette.query = "atlas"
        #expect(palette.rows.map(\.entry.id) == ["f1"])
        #expect(palette.rows.first?.titleHits.isEmpty == true)
        #expect(palette.rows.first?.detailHits == [0, 1, 2, 3, 4])
        palette.query = "ui-co"
        #expect(palette.rows.map(\.entry.id) == ["f2"])
    }

    @Test func theTitleCarriesItsMatchedCharactersForTheView() {
        let palette = model(actions)
        palette.query = "wor"
        let row = palette.rows.first { $0.entry.title == "New Worktree" }
        #expect(row?.titleHits == [4, 5, 6])
    }

    @Test func theSelectionWrapsAndTheListScrollsToKeepItInView() {
        let palette = model(actions, visible: 3)
        #expect(palette.visible.map(\.entry.title) == ["New Frame", "New Shell Frame", "New Worktree"])
        palette.moveSelection(by: -1)
        #expect(palette.selection == 6)
        #expect(palette.visible.map(\.entry.title) == ["Pin Worktree", "Command Palette", "Next Waiting Frame"])
        palette.moveSelection(by: 1)
        #expect(palette.selection == 0 && palette.scrollOffset == 0)
        palette.moveSelection(by: 1)
        palette.moveSelection(by: 1)
        palette.moveSelection(by: 1)
        #expect(palette.selection == 3 && palette.scrollOffset == 1)
    }

    @Test func aNewQueryReturnsTheSelectionToTheTop() {
        let palette = model(actions)
        palette.moveSelection(by: 3)
        palette.query = "frame"
        #expect(palette.selection == 0 && palette.scrollOffset == 0)
    }

    @Test func noMatchesLeavesNothingToRun() {
        let palette = model(actions)
        palette.query = "zzzz"
        #expect(palette.rows.isEmpty)
        #expect(palette.selected == nil)
        #expect(palette.commitSelection() == nil)
        palette.moveSelection(by: 1)
        #expect(palette.selection == 0)
    }

    @Test func committingTakesTheSelectedEntryAsUsed() throws {
        let palette = model(actions)
        palette.query = "pin"
        let taken = try #require(palette.commitSelection())
        #expect(taken.id == "e")
        #expect(palette.recency.recency(of: "e").weight(at: epoch) == 1)
        #expect(palette.recency.recency(of: "a").weight(at: epoch) == 0)
    }

    @Test func useIsRememberedAcrossLaunchesThroughTheStateFilesRecord() throws {
        var recency = PaletteRecency([:])
        #expect(recency == PaletteRecency())
        recency.recordUse(of: "frame.new", at: epoch)
        recency.recordUse(of: "frame.new", at: epoch)
        let record = recency.stored
        #expect(record["frame.new"] == PaletteUse(weight: 2, lastUse: Timestamp(epoch)))
        let back = PaletteRecency(record)
        #expect(back == recency)
        #expect(back.recency(of: "frame.new").weight(at: epoch) == 2)
    }

    @Test func aRecordWithAnImpossibleWeightIsLeftOut() {
        let record = [
            "bad": PaletteUse(weight: -1, lastUse: Timestamp(epoch)),
            "nan": PaletteUse(weight: .nan, lastUse: Timestamp(epoch)),
            "good": PaletteUse(weight: 1, lastUse: Timestamp(epoch)),
        ]
        let recency = PaletteRecency(record)
        #expect(Set(recency.stored.keys) == ["good"])
    }
}
