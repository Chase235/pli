import Testing
import PliMatch

// fzy's scoring constants, from src/config.def.h:7-14 at 34b8886.
let gapLeading = -0.005
let gapTrailing = -0.005
let gapInner = -0.01
let matchConsecutive = 1.0
let matchSlash = 0.9
let matchWord = 0.8
let matchCapital = 0.7
let matchDot = 0.6

func score(_ needle: String, _ haystack: String, case mode: CaseMode = .smart) -> Double? {
    var scorer = Scorer()
    return scorer.score(Query(needle, case: mode), Candidate(haystack))
}

func positions(_ needle: String, _ haystack: String, case mode: CaseMode = .smart) -> [Int]? {
    var scorer = Scorer()
    return scorer.match(Query(needle, case: mode), Candidate(haystack))?.positions
}

func matches(_ needle: String, _ haystack: String, case mode: CaseMode = .smart) -> Bool {
    score(needle, haystack, case: mode) != nil
}

func scored(_ needle: String, _ haystack: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Double {
    try #require(score(needle, haystack), sourceLocation: sourceLocation)
}

/// Compares within fzy's own tolerance, test/test_match.c:8.
func expectScore(_ actual: Double?, _ expected: Double, sourceLocation: SourceLocation = #_sourceLocation) {
    guard let actual else {
        Issue.record("no match", sourceLocation: sourceLocation)
        return
    }
    if expected.isInfinite {
        #expect(actual == expected, sourceLocation: sourceLocation)
    } else {
        #expect(abs(actual - expected) < 0.000001, "\(actual) is not \(expected)", sourceLocation: sourceLocation)
    }
}

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func randomString(from alphabet: [String], maxLength: Int, using rng: inout SplitMix64) -> String {
    let count = Int.random(in: 0...maxLength, using: &rng)
    var out = ""
    for _ in 0..<count {
        out += alphabet[Int.random(in: 0..<alphabet.count, using: &rng)]
    }
    return out
}
