import Testing
import PliMatch

@Suite struct UnicodeTests {
    @Test func composedAndDecomposedAccentsMatch() {
        let decomposed = "cafe\u{301}"
        #expect(Candidate(decomposed).text == decomposed)
        expectScore(score("café", decomposed), .infinity)
        expectScore(score(decomposed, "café"), .infinity)
        #expect(positions("é", "cafe\u{301} au lait") == [3])
        #expect(positions("e\u{301}", "café") == [3])
        #expect(matches("\u{212B}", "\u{C5}ngstr\u{F6}m"))
    }

    @Test func accentsCount() {
        #expect(!matches("cafe", "café"))
        #expect(!matches("é", "cafe"))
        #expect(!matches("e", "\u{E9}"))
    }

    @Test func caseFoldsBeyondASCII() {
        #expect(matches("école", "École normale"))
        #expect(matches("σ", "ΟΔΟΣ"))
        #expect(matches("σ", "λόγος"))
        #expect(matches("ς", "ΟΔΟΣ"))
        #expect(matches("straße", "STRAẞE"))
        #expect(matches("ǆ", "ǅ"))
        #expect(matches("k", "\u{212A}elvin"))
    }

    @Test func smartCaseSeesUppercaseBeyondASCII() {
        #expect(Query("École").isCaseSensitive(at: 0))
        #expect(!Query("École").isCaseSensitive(at: 1))
        #expect(!Query("école").isCaseSensitive(at: 0))
        #expect(!Query("🚀 ok").isCaseSensitive(at: 0))
        #expect(Query("Q\u{303}").isCaseSensitive(at: 0))
        #expect(!matches("É", "école"))
        #expect(matches("É", "École"))
        #expect(matches("École", "École normale"))
        #expect(matches("École", "ÉCOLE"))
        #expect(!matches("École", "écOLE"))
    }

    @Test func caseFoldsLettersPrecomposedInOneCaseOnly() {
        #expect(matches("\u{1F0}", "J\u{30C}"))
        #expect(matches("\u{1E96}", "H\u{331}"))
        #expect(matches("\u{390}", "\u{399}\u{308}\u{301}"))
        #expect(matches("\u{1F0}", "J\u{30C}", case: .insensitive))
        #expect(matches("J\u{30C}", "\u{1F0}", case: .insensitive))
        #expect(matches("i\u{307}", "\u{130}"))
        #expect(matches("\u{130}", "i\u{307}", case: .insensitive))
        #expect(positions("x\u{1F0}", "aXJ\u{30C}") == [1, 2])
        #expect(!matches("J\u{30C}", "\u{1F0}"))
        #expect(!matches("j", "J\u{30C}"))
        #expect(!matches("\u{1F0}", "J"))
    }

    @Test func positionsCountCharactersNotBytes() {
        #expect(positions("dep", "🚀 deploy") == [2, 3, 4])
        #expect(positions("ok", "👍🏽 ok") == [2, 3])
        #expect(positions("b", "🇺🇸🇫🇷b") == [2])
        #expect(positions("ab", "a\r\nb") == [0, 2])
        #expect(positions("nf", "日本 notes/file") == [3, 9])
    }

    @Test func clustersMatchOnlyWhole() {
        #expect(positions("👍🏽", "👍🏽 ok") == [0])
        #expect(positions("ok👍🏽", "ok 👍🏽") == [0, 1, 3])
        #expect(!matches("👍🏽", "👍🏿 ok"))
        #expect(!matches("👍", "👍🏽 ok"))
        #expect(!matches("👍🏽", "👍 ok"))
        #expect(!matches("🇺🇸", "plain ascii"))
        #expect(positions("\r\n", "a\r\nb") == [1])
        #expect(!matches("\r", "a\r\nb"))
    }

    @Test func clustersFoldCase() {
        #expect(matches("q\u{303}", "Q\u{303}uestion"))
        #expect(!matches("Q\u{303}", "q\u{303}uestion"))
        #expect(positions("q\u{303}u", "xQ\u{303}uq\u{303}") == [1, 2])
        #expect(positions("q\u{303}q\u{303}", "Q\u{303}-q\u{303}") == [0, 2])
    }

    @Test func bonusesApplyToLettersBeyondASCII() throws {
        #expect(try scored("ün", "überNacht") > scored("ün", "übernacht"))
        expectScore(score("àé", "àbcÉ"), matchSlash + gapInner * 2 + matchCapital)
        expectScore(score("é", "x-é"), gapLeading * 2 + matchWord)
        expectScore(score("\u{661}", "x_\u{661}"), gapLeading * 2 + matchWord)
        expectScore(score("x", "🚀x"), gapLeading)
        expectScore(score("a", "日a"), gapLeading)
    }

    // fzy test/test_choices.c:130-135, a regression test for a crash on accented text.
    @Test func accentedFileNameMatches() {
        let name = "Edmund Husserl - Méditations cartésiennes - Introduction a la phénoménologie.pdf"
        #expect(positions("e", name) == [0])
        #expect(positions("méd", name) == [17, 18, 19])
    }

    @Test func asciiAndUnicodePathsAgree() {
        var rng = SplitMix64(state: 4)
        var scorer = Scorer()
        var compared = 0
        for _ in 0..<3_000 {
            let needle = randomString(from: FzyPropertyTests.alphabet, maxLength: 6, using: &rng)
            let haystack = randomString(from: FzyPropertyTests.alphabet, maxLength: 60, using: &rng)
            guard !needle.isEmpty, needle.count < haystack.count,
                  let plain = scorer.match(Query(needle), Candidate(haystack)) else { continue }
            let wide = scorer.match(Query(needle), Candidate(haystack + "é"))
            #expect(wide == Match(score: plain.score + gapTrailing, positions: plain.positions), "\(needle) in \(haystack)")
            compared += 1
        }
        #expect(compared > 500)
    }

    @Test func filterAgreesWithCharacterComparison() throws {
        let alphabet = [
            "a", "A", "é", "É", "e\u{301}", "ß", "ς", "σ", "Σ", "👍🏽", "👍", "🇺🇸", "\r\n", "-", "/", " ", "x",
            "\u{1F0}", "J\u{30C}", "\u{1E96}", "H\u{331}", "\u{390}", "\u{399}\u{308}\u{301}", "\u{130}", "i\u{307}",
        ]
        var rng = SplitMix64(state: 5)
        var scorer = Scorer()
        var matched = 0
        for _ in 0..<3_000 {
            let needle = Array(randomString(from: alphabet, maxLength: 4, using: &rng))
            let haystack = Array(randomString(from: alphabet, maxLength: 40, using: &rng))
            let same: (Character, Character) -> Bool = { $0.isUppercase ? $0 == $1 : folded($0) == folded($1) }
            let found = scorer.match(Query(String(needle)), Candidate(String(haystack)))
            let label = "\(String(needle).debugDescription) in \(String(haystack).debugDescription)"
            #expect((found != nil) == isSubsequence(needle, haystack, same), "\(label)")
            guard let found else { continue }
            matched += 1
            try #require(found.positions.count == needle.count, "\(label)")
            for i in found.positions.indices.dropFirst() {
                #expect(found.positions[i] > found.positions[i - 1], "\(label)")
            }
            for (i, p) in found.positions.enumerated() {
                #expect(same(needle[i], haystack[p]), "\(label)")
            }
        }
        #expect(matched > 500)
    }
}

private func folded(_ c: Character) -> String {
    String(c).uppercased().lowercased()
}

private func isSubsequence(_ needle: [Character], _ haystack: [Character], _ same: (Character, Character) -> Bool) -> Bool {
    var i = 0
    for c in haystack where i < needle.count && same(needle[i], c) {
        i += 1
    }
    return i == needle.count
}

@Suite struct HighlightTests {
    @Test func rangesJoinAdjacentCharacters() {
        let candidate = Candidate("app/models/order")
        let ranges = candidate.ranges(of: [0, 4, 11, 12])
        #expect(ranges.map { String(candidate.text[$0]) } == ["a", "m", "or"])
    }

    @Test func rangesCoverWholeClusters() {
        let candidate = Candidate("cafe\u{301} 👍🏽 ok")
        let ranges = candidate.ranges(of: [3, 5, 7])
        #expect(ranges.map { String(candidate.text[$0]) } == ["e\u{301}", "👍🏽", "o"])
        #expect(ranges.map { String(candidate.text[$0]).unicodeScalars.count } == [2, 2, 1])
    }

    @Test func rangesSkipPositionsOutOfOrderOrRange() {
        let candidate = Candidate("leaf 3")
        #expect(candidate.ranges(of: []) == [])
        #expect(candidate.ranges(of: [-1, 0, 0, 9]).map { String(candidate.text[$0]) } == ["l"])
        #expect(candidate.ranges(of: [5, 2]).map { String(candidate.text[$0]) } == ["3"])
        #expect(Candidate("").ranges(of: [0]) == [])
    }

    @Test func rangesFromAMatch() throws {
        var scorer = Scorer()
        let candidate = Candidate("core-app/fin-1234")
        let match = scorer.match(Query("fin1234"), candidate)
        let found = try #require(match)
        #expect(candidate.ranges(of: found.positions).map { String(candidate.text[$0]) } == ["fin", "1234"])
    }
}
