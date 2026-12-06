import Testing
import PliMatch

// Ported from fzy test/test_match.c at 34b8886. Each test keeps its upstream name.
@Suite struct FzyMatchTests {
    @Test func exactMatchShouldReturnTrue() {
        #expect(matches("a", "a"))
    }

    @Test func partialMatchShouldReturnTrue() {
        #expect(matches("a", "ab"))
        #expect(matches("a", "ba"))
    }

    @Test func matchWithDelimitersInBetween() {
        #expect(matches("abc", "a|b|c"))
    }

    @Test func nonMatchShouldReturnFalse() {
        #expect(!matches("a", ""))
        #expect(!matches("a", "b"))
        #expect(!matches("ass", "tags"))
    }

    @Test func emptyQueryShouldAlwaysMatch() {
        #expect(matches("", ""))
        #expect(matches("", "a"))
    }

    @Test func shouldPreferStartsOfWords() throws {
        #expect(try scored("amor", "app/models/order") > scored("amor", "app/models/zrder"))
    }

    @Test func shouldPreferConsecutiveLetters() throws {
        #expect(try scored("amo", "app/m/foo") < scored("amo", "app/models/foo"))
    }

    @Test func shouldPreferContiguousOverLetterFollowingPeriod() throws {
        #expect(try scored("gemfil", "Gemfile.lock") < scored("gemfil", "Gemfile"))
    }

    @Test func shouldPreferShorterMatches() throws {
        #expect(try scored("abce", "abcdef") > scored("abce", "abc de"))
        #expect(try scored("abc", "    a b c ") > scored("abc", " a  b  c "))
        #expect(try scored("abc", " a b c    ") > scored("abc", " a  b  c "))
    }

    @Test func shouldPreferShorterCandidates() throws {
        #expect(try scored("test", "tests") > scored("test", "testing"))
    }

    @Test func shouldPreferStartOfCandidate() throws {
        #expect(try scored("test", "testing") > scored("test", "/testing"))
    }

    @Test func scoreExactMatch() {
        expectScore(score("abc", "abc"), .infinity)
        // Upstream calls the scorer without its filter, and the scorer ignores case.
        expectScore(score("aBc", "abC", case: .insensitive), .infinity)
    }

    @Test func scoreEmptyQuery() {
        expectScore(score("", ""), -.infinity)
        expectScore(score("", "a"), -.infinity)
        expectScore(score("", "bb"), -.infinity)
    }

    @Test func scoreGaps() {
        expectScore(score("a", "*a"), gapLeading)
        expectScore(score("a", "*ba"), gapLeading * 2)
        expectScore(score("a", "**a*"), gapLeading * 2 + gapTrailing)
        expectScore(score("a", "**a**"), gapLeading * 2 + gapTrailing * 2)
        expectScore(score("aa", "**aa**"), gapLeading * 2 + matchConsecutive + gapTrailing * 2)
        expectScore(score("aa", "**a*a**"), gapLeading + gapLeading + gapInner + gapTrailing + gapTrailing)
    }

    @Test func scoreConsecutive() {
        expectScore(score("aa", "*aa"), gapLeading + matchConsecutive)
        expectScore(score("aaa", "*aaa"), gapLeading + matchConsecutive * 2)
        expectScore(score("aaa", "*a*aa"), gapLeading + gapInner + matchConsecutive)
    }

    @Test func scoreSlash() {
        expectScore(score("a", "/a"), gapLeading + matchSlash)
        expectScore(score("a", "*/a"), gapLeading * 2 + matchSlash)
        expectScore(score("aa", "a/aa"), gapLeading * 2 + matchSlash + matchConsecutive)
    }

    @Test func scoreCapital() {
        expectScore(score("a", "bA"), gapLeading + matchCapital)
        expectScore(score("a", "baA"), gapLeading * 2 + matchCapital)
        expectScore(score("aa", "baAa"), gapLeading * 2 + matchCapital + matchConsecutive)
    }

    @Test func scoreDot() {
        expectScore(score("a", ".a"), gapLeading + matchDot)
        expectScore(score("a", "*a.a"), gapLeading * 3 + matchDot)
        expectScore(score("a", "*a.a"), gapLeading + gapInner + matchDot)
    }

    @Test func scoreLongString() {
        let string = String(repeating: "a", count: 4095)
        expectScore(score("aa", string), -.infinity)
        // Upstream scores this SCORE_MIN without filtering; here the filter drops it first.
        #expect(score(string, "aa") == nil)
        expectScore(score(string, string), -.infinity)
    }

    @Test func positionsConsecutive() {
        #expect(positions("amo", "app/models/foo") == [0, 4, 5])
    }

    @Test func positionsStartOfWord() {
        #expect(positions("amor", "app/models/order") == [0, 4, 11, 12])
    }

    @Test func positionsNoBonuses() {
        #expect(positions("as", "tags") == [1, 3])
        #expect(positions("as", "examples.txt") == [2, 7])
    }

    @Test func positionsMultipleCandidatesStartOfWords() {
        #expect(positions("abc", "a/a/b/c/c") == [2, 4, 6])
    }

    @Test func positionsExactMatch() {
        #expect(positions("foo", "foo") == [0, 1, 2])
    }
}

// Ported from fzy test/test_properties.c at 34b8886, with a seeded generator and fewer trials.
@Suite struct FzyPropertyTests {
    static let alphabet = ["a", "b", "c", "A", "B", "C", "1", "/", "-", "_", " ", ".", "x"]

    @Test func shouldReturnResultsIfThereIsAMatch() {
        var rng = SplitMix64(state: 1)
        var matched = 0
        for _ in 0..<4_000 {
            let needle = randomString(from: Self.alphabet, maxLength: 6, using: &rng)
            let haystack = randomString(from: Self.alphabet, maxLength: 128, using: &rng)
            guard !needle.isEmpty, let found = score(needle.lowercased(), haystack) else { continue }
            #expect(found > -.infinity, "\(needle) in \(haystack)")
            matched += 1
        }
        #expect(matched > 1_000)
    }

    @Test func positionsShouldMatchCharactersInString() throws {
        var rng = SplitMix64(state: 2)
        var matched = 0
        for _ in 0..<4_000 {
            let needle = randomString(from: Self.alphabet, maxLength: 6, using: &rng).lowercased()
            let haystack = randomString(from: Self.alphabet, maxLength: 128, using: &rng)
            guard let found = positions(needle, haystack) else { continue }
            matched += 1
            let n = Array(needle.utf8), h = Array(haystack.utf8)
            try #require(found.count == n.count, "\(needle) in \(haystack)")
            for i in found.indices.dropFirst() {
                #expect(found[i] > found[i - 1], "\(needle) in \(haystack)")
            }
            for (i, p) in found.enumerated() {
                #expect(Reference.lower(n[i]) == Reference.lower(h[p]), "\(needle) in \(haystack)")
            }
        }
        #expect(matched > 1_000)
    }
}

@Suite struct ScorerTests {
    @Test func agreesWithTheFullMatrixTranscription() {
        var rng = SplitMix64(state: 3)
        var scorer = Scorer()
        var matched = 0
        for _ in 0..<4_000 {
            let needle = randomString(from: FzyPropertyTests.alphabet, maxLength: 7, using: &rng).lowercased()
            let haystack = randomString(from: FzyPropertyTests.alphabet, maxLength: 64, using: &rng)
            let expected = Reference.match(Array(needle.utf8), Array(haystack.utf8))
            let query = Query(needle), candidate = Candidate(haystack)
            let found = scorer.match(query, candidate)
            #expect(found?.score == expected?.score, "\(needle) in \(haystack)")
            #expect(found?.positions == expected?.positions, "\(needle) in \(haystack)")
            #expect(scorer.score(query, candidate) == expected?.score, "\(needle) in \(haystack)")
            if expected != nil { matched += 1 }
        }
        #expect(matched > 1_000)
    }

    @Test func agreesWithTheFullMatrixTranscriptionInMixedCase() {
        var rng = SplitMix64(state: 7)
        var scorer = Scorer()
        var matched = 0
        for _ in 0..<4_000 {
            let needle = randomString(from: FzyPropertyTests.alphabet, maxLength: 7, using: &rng)
            let haystack = randomString(from: FzyPropertyTests.alphabet, maxLength: 64, using: &rng)
            let expected = Reference.match(Array(needle.utf8), Array(haystack.utf8))
            let found = scorer.match(Query(needle), Candidate(haystack))
            #expect(found?.score == expected?.score, "\(needle) in \(haystack)")
            #expect(found?.positions == expected?.positions, "\(needle) in \(haystack)")
            #expect(Reference.hasMatch(Array(needle.utf8), Array(haystack.utf8)) == (found != nil), "\(needle) in \(haystack)")
            if expected != nil { matched += 1 }
        }
        #expect(matched > 1_000)
    }

    // fzy's COMPUTE_BONUS, src/bonus.h:78-110, for each ASCII character after each other one.
    @Test func bonusFollowsComputeBonusForEveryASCIIPair() {
        var scorer = Scorer()
        for last in UInt8(0)...0x7F where last != 0x0D {
            for c in UInt8(0)...0x7F where c != last && c != 0x0D {
                let found = scorer.score(Query(String(UnicodeScalar(c)), case: .sensitive), Candidate(String(decoding: [last, c], as: UTF8.self)))
                expectScore(found, gapLeading + Reference.bonusStates[Reference.bonusIndex[Int(c)]][Int(last)])
            }
        }
    }

    @Test func agreesWithTheFullMatrixTranscriptionOnLongerText() {
        let alphabet = ["a", "b", "A", "/", " ", "a", "b"]
        var rng = SplitMix64(state: 6)
        var scorer = Scorer()
        var matched = 0
        for _ in 0..<1_000 {
            let needle = randomString(from: alphabet, maxLength: 12, using: &rng).lowercased()
            let haystack = randomString(from: alphabet, maxLength: 300, using: &rng)
            let expected = Reference.match(Array(needle.utf8), Array(haystack.utf8))
            let found = scorer.match(Query(needle), Candidate(haystack))
            #expect(found?.score == expected?.score, "\(needle) in \(haystack)")
            #expect(found?.positions == expected?.positions, "\(needle) in \(haystack)")
            if expected != nil { matched += 1 }
        }
        #expect(matched > 500)
    }

    @Test func emptyNeedleMatchesEverythingWithNoScore() {
        var scorer = Scorer()
        for text in ["", "a", "New leaf", "core-app/fin-1234"] {
            #expect(scorer.match(Query(""), Candidate(text)) == Match(score: -.infinity, positions: []))
        }
    }

    @Test func needleLongerThanHaystackDoesNotMatch() {
        #expect(score("leaf 12", "leaf 1") == nil)
        #expect(positions("abc", "ab") == nil)
        #expect(score(String(repeating: "a", count: 50_000), "aaaa") == nil)
    }

    @Test func candidateOverTheLengthCapMatchesWithNoScore() {
        let long = String(repeating: "x", count: 1_100) + "abc"
        var scorer = Scorer()
        #expect(scorer.match(Query("abc"), Candidate(long)) == Match(score: -.infinity, positions: [1_100, 1_101, 1_102]))
        #expect(scorer.score(Query("abd"), Candidate(long)) == nil)
        #expect(scorer.score(Query("abc"), Candidate(String(repeating: "x", count: 1_024) + "abc")) == -.infinity)
        expectScore(scorer.score(Query("abc"), Candidate(String(repeating: "x", count: 1_021) + "abc")), gapLeading * 1_021 + matchConsecutive * 2)
    }

    @Test func reusedScorerMatchesAFreshOne() {
        let texts = ["app/models/order", String(repeating: "ab/", count: 300), "a", "Gemfile.lock", String(repeating: "x", count: 900) + "amor", ""]
        var reused = Scorer()
        for _ in 0..<3 {
            for text in texts {
                for needle in ["amor", "ab", "a", "gl", ""] {
                    var fresh = Scorer()
                    #expect(reused.match(Query(needle), Candidate(text)) == fresh.match(Query(needle), Candidate(text)))
                }
            }
        }
    }

    @Test func scoreAndMatchAgree() {
        var scorer = Scorer()
        for (needle, text) in [("amor", "app/models/order"), ("as", "tags"), ("", "x"), ("abc", "abc"), ("zz", "abc")] {
            #expect(scorer.score(Query(needle), Candidate(text)) == scorer.match(Query(needle), Candidate(text))?.score)
        }
    }
}
