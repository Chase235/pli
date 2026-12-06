import Testing
@testable import PliGit

@Suite struct CountLabelTests {
    @Test func aheadUsesPlusSign() {
        #expect(CountLabel.ahead(3) == "+3")
        #expect(CountLabel.ahead(1_204) == "+1204")
    }

    @Test func behindUsesTheMinusSignCodePoint() {
        let label = CountLabel.behind(2)
        #expect(label == "\u{2212}2")
        #expect(label.unicodeScalars.first?.value == 0x2212)
        #expect(!label.contains("-"))
    }

    @Test func zeroIsEmpty() {
        #expect(CountLabel.ahead(0) == "")
        #expect(CountLabel.behind(0) == "")
        #expect(CountLabel.pair(ahead: 0, behind: 0) == "")
    }

    @Test func negativeInputIsTreatedAsZero() {
        #expect(CountLabel.ahead(-4) == "")
        #expect(CountLabel.behind(-1) == "")
        #expect(CountLabel.pair(ahead: -1, behind: 2) == "\u{2212}2")
    }

    @Test func pairJoinsWithOneSpaceAndDropsZeros() {
        #expect(CountLabel.pair(ahead: 3, behind: 2) == "+3 \u{2212}2")
        #expect(CountLabel.pair(ahead: 3, behind: 0) == "+3")
        #expect(CountLabel.pair(ahead: 0, behind: 7) == "\u{2212}7")
    }

    @Test func aheadBehindLabel() {
        #expect(AheadBehind(ahead: 5, behind: 1).label == "+5 \u{2212}1")
        #expect(AheadBehind.zero.label == "")
    }
}
