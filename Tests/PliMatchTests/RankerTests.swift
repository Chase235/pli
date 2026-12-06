import Foundation
import Testing
import PliMatch

let actions = [
    "New leaf", "New shell leaf", "New worktree", "Close leaf", "Jump to the next session that needs you",
    "Swap back to the previous leaf", "Pin worktree", "Toggle Worktrees and Leaves", "Focus sidebar",
    "Find in leaf", "Clear scrollback", "Copy", "Paste", "Increase font size", "Decrease font size",
    "Reset font size", "Settings", "Quit", "Quit and end every session", "Connect leaf to Remote Control",
]
let leaves = ["leaf 1", "leaf 2", "leaf 3", "leaf 4"]
let worktrees = ["core-app/fin-1234", "core-app/fin-12345", "core-app/fin-1240", "core-app/main", "pli/m2-match", "pli/pin", "pli/main"]
let palette = actions + leaves + worktrees

func used(_ ages: Double...) -> Recency {
    var recency = Recency()
    for age in ages.sorted(by: >) { recency.recordUse(at: start - age * day) }
    return recency
}

func ranked(_ needle: String, _ texts: [String], _ recency: [String: Recency] = [:]) -> [String] {
    var ranker = Ranker(texts.map { Ranker.Entry($0, recency: recency[$0] ?? Recency()) })
    return ranker.rank(Query(needle), at: start).map { texts[$0.index] }
}

@Suite struct RankerTests {
    @Test func exactPrefixOutranksAHigherScore() throws {
        #expect(try scored("pin", "pli/pin") > scored("pin", "Pin worktree"))
        #expect(ranked("pin", ["pli/pin", "Pin worktree"]) == ["Pin worktree", "pli/pin"])
        #expect(ranked("pin", palette).prefix(2) == ["Pin worktree", "pli/pin"])
    }

    @Test func scoreOrdersEachTier() {
        #expect(ranked("new", ["New shell leaf", "New worktree", "New leaf"]) == ["New leaf", "New worktree", "New shell leaf"])
        #expect(ranked("nl", ["New shell leaf", "New leaf"]) == ["New leaf", "New shell leaf"])
    }

    @Test func recencyBreaksScoreTies() {
        #expect(ranked("leaf", leaves, ["leaf 3": used(1), "leaf 1": used(3)]) == ["leaf 3", "leaf 1", "leaf 2", "leaf 4"])
    }

    @Test func recencyNeverOutranksScoreOrPrefix() {
        let heavy = used(0, 0, 0, 0, 0, 0, 0, 0)
        #expect(ranked("nl", ["New shell leaf", "New leaf"], ["New shell leaf": heavy]) == ["New leaf", "New shell leaf"])
        #expect(ranked("pin", ["pli/pin", "Pin worktree"], ["pli/pin": heavy]) == ["Pin worktree", "pli/pin"])
    }

    @Test func recencyHalvesEveryTenDays() {
        let order = ranked("leaf", ["leaf 1", "leaf 2", "leaf 3"], ["leaf 1": used(10), "leaf 2": used(10, 10), "leaf 3": used(0)])
        #expect(order == ["leaf 2", "leaf 3", "leaf 1"])
    }

    @Test func repeatedUseOutweighsOneRecentUse() {
        #expect(ranked("leaf", ["leaf 1", "leaf 2"], ["leaf 1": used(1), "leaf 2": used(15, 15, 15)]) == ["leaf 2", "leaf 1"])
    }

    @Test func tiesKeepTheirOrder() {
        var ranker = Ranker(["Copy", "Copy", "Copy"].map { Ranker.Entry($0) })
        #expect(ranker.rank(Query("cp"), at: start).map(\.index) == [0, 1, 2])
        #expect(ranked("", palette) == palette)
    }

    @Test func emptyNeedleListsEverythingByRecency() {
        let order = ranked("", ["Quit", "New leaf", "leaf 2", "pli/main"], ["leaf 2": used(2), "pli/main": used(1)])
        #expect(order == ["pli/main", "leaf 2", "Quit", "New leaf"])
    }

    @Test func leafNames() {
        #expect(ranked("l3", palette).first == "leaf 3")
        #expect(ranked("3", palette).first == "leaf 3")
        #expect(ranked("leaf 2", palette) == ["leaf 2"])
        #expect(ranked("close", palette).first == "Close leaf")
    }

    @Test func worktreeNames() throws {
        #expect(ranked("1234", palette) == ["core-app/fin-1234", "core-app/fin-12345"])
        #expect(ranked("fin1240", palette) == ["core-app/fin-1240"])
        #expect(ranked("core/main", palette) == ["core-app/main"])
        #expect(ranked("m2", palette).first == "pli/m2-match")

        var ranker = Ranker(palette.map { Ranker.Entry($0) })
        let query = Query("fin1234")
        let top = try #require(ranker.rank(query, at: start).first)
        let match = ranker.match(query, entry: top.index)
        #expect(match?.positions == [9, 10, 11, 13, 14, 15, 16])
        #expect(ranker.candidates[top.index].text == "core-app/fin-1234")
    }

    @Test func smartCaseApplies() {
        let texts = ["new notes", "New leaf", "Renew"]
        #expect(ranked("New", texts) == ["New leaf"])
        #expect(ranked("new", texts) == ["New leaf", "new notes", "Renew"])
    }

    @Test func sentenceCaseFindsTitleCaseActions() {
        #expect(ranked("Remote control", palette) == ["Connect leaf to Remote Control"])
        #expect(ranked("Toggle worktrees", palette) == ["Toggle Worktrees and Leaves"])
        #expect(ranked("New Leaf", palette).isEmpty)
        #expect(ranked("Quit and End", palette).isEmpty)
        #expect(ranked("Quit and end", palette) == ["Quit and end every session"])
    }

    @Test func unicodeEntries() {
        #expect(ranked("café", ["Le café", "Café notes", "Cafe"]) == ["Café notes", "Le café"])
        #expect(ranked("🚀", ["deploy", "🚀 deploy", "x 🚀"]) == ["🚀 deploy", "x 🚀"])
    }

    @Test func rankedRowsCarryTheirTerms() throws {
        var ranker = Ranker([Ranker.Entry("pli/pin"), Ranker.Entry("Pin worktree", recency: used(0))])
        let rows = ranker.rank(Query("pin"), at: start)
        let first = try #require(rows.first)
        #expect(first.index == 1)
        #expect(first.isPrefix)
        #expect(first.recency == 1)
        #expect(abs(first.score - 2.855) < 1e-9)
        #expect(rows.last?.isPrefix == false)
        #expect(rows.last?.recency == 0)
    }

    @Test func matchOutsideTheEntriesIsNil() {
        var ranker = Ranker([Ranker.Entry("leaf 1")])
        #expect(ranker.match(Query("l"), entry: 1) == nil)
        #expect(ranker.match(Query("l"), entry: -1) == nil)
        #expect(ranker.match(Query("l"), entry: 0)?.positions == [0])
        var empty = Ranker([])
        #expect(empty.rank(Query("a"), at: start).isEmpty)
        #expect(empty.rank(Query(""), at: start).isEmpty)
    }

    @Test func longEntriesRankLastInTheirTier() {
        let long = "leaf " + String(repeating: "x", count: 2_000)
        var ranker = Ranker([Ranker.Entry(long), Ranker.Entry("a leaf")])
        let rows = ranker.rank(Query("leaf"), at: start)
        #expect(rows.map(\.index) == [0, 1])
        #expect(rows.first?.isPrefix == true)
        #expect(rows.first?.score == -.infinity)
        #expect(ranker.rank(Query("af"), at: start).map(\.index) == [1, 0])
    }
}

// Ported from fzy test/test_choices.c:65-109 and 137-159 at 34b8886.
@Suite struct FzyChoicesTests {
    @Test func choicesTwo() {
        #expect(ranked("", ["tags", "test"]) == ["tags", "test"])
        #expect(ranked("te", ["tags", "test"]) == ["test"])
        #expect(ranked("foobar", ["tags", "test"]) == [])
        #expect(ranked("ts", ["tags", "test"]) == ["test", "tags"])
    }

    @Test func choicesLargeInput() {
        let numbers = (0..<100_000).map(String.init)
        var ranker = Ranker(numbers.map { Ranker.Entry($0) })
        let rows = ranker.rank(Query("12"), at: start)
        #expect(rows.count == 8_146)
        #expect(rows.first.map { numbers[$0.index] } == "12")
    }
}
