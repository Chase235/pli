import Testing
import PliMatch

@Suite struct SmartCaseTests {
    @Test func lowercaseNeedleMatchesEitherCase() {
        #expect(!Query("new leaf").isCaseSensitive(at: 0))
        #expect(matches("new", "NEW LEAF"))
        #expect(matches("nl", "New Leaf"))
        #expect(matches("fin-1234", "core-app/FIN-1234"))
    }

    @Test func uppercaseNeedleMatchesCaseExactly() {
        #expect(Query("NL").isCaseSensitive(at: 0))
        #expect(Query("NL").isCaseSensitive(at: 1))
        #expect(!matches("NL", "New leaf"))
        #expect(matches("NL", "New Leaf"))
        #expect(!matches("New", "new leaf"))
        #expect(matches("New", "New leaf"))
    }

    // fzy's has_match, src/match.c:14-29, makes only the uppercase query characters case-sensitive.
    @Test func caseIsDecidedPerCharacter() {
        let query = Query("leaf 3 L")
        #expect((0..<8).map(query.isCaseSensitive(at:)) == [false, false, false, false, false, false, false, true])
        #expect(matches("Remote control", "Connect leaf to Remote Control"))
        #expect(matches("Toggle worktrees", "Toggle Worktrees and Leaves"))
        #expect(!matches("Remote control", "connect leaf to remote control"))
        #expect(matches("aB", "ABab"))
        #expect(!matches("aB", "abab"))
    }

    @Test func digitsAndSeparatorsAreNotUppercase() {
        let query = Query("fin-1234/x_y .z")
        #expect(!(0..<15).contains { query.isCaseSensitive(at: $0) })
        #expect(!Query("").isCaseSensitive(at: 0))
    }

    @Test func offsetsOutsideTheQueryAreNotCaseSensitive() {
        #expect(!Query("AB").isCaseSensitive(at: -1))
        #expect(!Query("AB").isCaseSensitive(at: 2))
        #expect(!Query("AB").isCaseSensitive(at: .max))
        #expect(!Query("ÉB").isCaseSensitive(at: .min))
    }

    @Test func positionsFollowEachCharactersCase() {
        #expect(positions("Ab", "abAb") == [2, 3])
        #expect(positions("aB", "abB") == [0, 2])
        #expect(positions("ab", "abAb") == [0, 1])
        #expect(positions("aB", "ABab") == [0, 1])
        // fzy scores without case and would pick the lowercase pair. Here the uppercase character keeps its own letter.
        #expect(positions("Ab", "ab Ab") == [3, 4])
        #expect(positions("Remote control", "Connect leaf to Remote Control") == Array(16..<30))
    }

    @Test func caseSensitiveScoresCountOnlyExactLetters() {
        expectScore(score("Ab", "abAb"), gapLeading * 2 + matchCapital + matchConsecutive)
        expectScore(score("aB", "abB"), matchSlash + gapInner + matchCapital)
        expectScore(score("aB", "ABab"), matchSlash + matchConsecutive + gapTrailing * 2)
    }

    @Test func capitalBonusReadsTheCandidateInBothModes() {
        expectScore(score("a", "bA"), gapLeading + matchCapital)
        expectScore(score("A", "bA"), gapLeading + matchCapital)
    }

    @Test func caseCanBeForced() {
        #expect(!Query("NL", case: .insensitive).isCaseSensitive(at: 0))
        #expect(Query("nl", case: .sensitive).isCaseSensitive(at: 0))
        #expect(Query("n-", case: .sensitive).isCaseSensitive(at: 1))
        #expect(matches("NL", "new leaf", case: .insensitive))
        #expect(!matches("nl", "New Leaf", case: .sensitive))
        #expect(matches("nl", "new leaf", case: .sensitive))
        #expect(matches("NL", "New Leaf", case: .sensitive))
        #expect(!matches("Remote control", "Connect leaf to Remote Control", case: .sensitive))
    }
}
