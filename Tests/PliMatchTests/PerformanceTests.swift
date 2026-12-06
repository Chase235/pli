import Foundation
import Testing
import PliMatch

#if DEBUG
private let optimized = false
#else
private let optimized = true
#endif

@Suite struct PerformanceTests {
    /// The spec's palette, padded to 500 entries with leaf names and worktree names.
    static let corpus: [String] = {
        var rng = SplitMix64(state: 42)
        let repos = ["core-app", "pli", "werkbund", "scraps", "portfolio"]
        let words = ["agent", "state", "swap", "resize", "palette", "sidebar", "leaves", "spiral", "motion", "label",
                     "strip", "idle", "budget", "atlas", "metal", "scrollback", "helper", "pty", "fsevents", "favorites"]
        var texts = palette
        var leaf = 5
        while texts.count < 500 {
            if texts.count % 5 == 0 {
                texts.append("leaf \(leaf)")
                leaf += 1
            } else {
                let repo = repos[Int.random(in: 0..<repos.count, using: &rng)]
                let first = words[Int.random(in: 0..<words.count, using: &rng)]
                let second = words[Int.random(in: 0..<words.count, using: &rng)]
                texts.append("\(repo)/fin-\(Int.random(in: 1000...1999, using: &rng))-\(first)-\(second)")
            }
        }
        return texts
    }()

    static let keystrokes: [String] = ["nl", "close", "fin12", "core-app/fin-1234", "leaf 3", "swap", "quit", "pin", "resize-palette", "e"]
        .flatMap { word in (1...word.count).map { String(word.prefix($0)) } }

    @Test func corpusHoldsFiveHundredEntries() {
        #expect(Self.corpus.count == 500)
        #expect(Set(Self.corpus).count > 450)
    }

    @Test("500 candidates rank in under 100 µs a keystroke", .enabled(if: optimized, "timing holds only in release builds"))
    func fiveHundredCandidatesPerKeystroke() throws {
        var ranker = Ranker(Self.corpus.map { Ranker.Entry($0) })
        let clock = ContinuousClock()
        var worst = (keystroke: "", time: Duration.zero)
        for keystroke in Self.keystrokes {
            var samples: [Duration] = []
            for _ in 0..<21 {
                samples.append(clock.measure {
                    let query = Query(keystroke)
                    let rows = ranker.rank(query, at: start)
                    for row in rows.prefix(12) { _ = ranker.match(query, entry: row.index) }
                })
            }
            samples.sort()
            let median = samples[samples.count / 2]
            if median > worst.time { worst = (keystroke, median) }
        }
        #expect(worst.time < .microseconds(100), "\(worst.keystroke) took \(worst.time)")
        let top = ranker.rank(Query("leaf 3"), at: start).first
        #expect(top.map { Self.corpus[$0.index] } == "leaf 3")
    }
}
