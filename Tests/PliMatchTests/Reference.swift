/// fzy's src/match.c and src/bonus.h transcribed with full matrices, as an oracle for the in-place scorer.
enum Reference {
    static let bonusStates: [[Double]] = {
        var states = [[Double]](repeating: [Double](repeating: 0, count: 256), count: 3)
        for state in 1...2 {
            states[state][Int(UInt8(ascii: "/"))] = matchSlash
            states[state][Int(UInt8(ascii: "-"))] = matchWord
            states[state][Int(UInt8(ascii: "_"))] = matchWord
            states[state][Int(UInt8(ascii: " "))] = matchWord
            states[state][Int(UInt8(ascii: "."))] = matchDot
        }
        for c in UInt8(ascii: "a")...UInt8(ascii: "z") {
            states[2][Int(c)] = matchCapital
        }
        return states
    }()

    static let bonusIndex: [Int] = {
        var index = [Int](repeating: 0, count: 256)
        for c in UInt8(ascii: "A")...UInt8(ascii: "Z") { index[Int(c)] = 2 }
        for c in UInt8(ascii: "a")...UInt8(ascii: "z") { index[Int(c)] = 1 }
        for c in UInt8(ascii: "0")...UInt8(ascii: "9") { index[Int(c)] = 1 }
        return index
    }()

    static func lower(_ c: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(c) ? c + 32 : c
    }

    static func upper(_ c: UInt8) -> UInt8 {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(c) ? c - 32 : c
    }

    /// strcasechr's test, src/match.c:14-17: a needle byte accepts itself and its uppercase form.
    static func accepts(_ n: UInt8, _ h: UInt8) -> Bool {
        h == n || h == upper(n)
    }

    static func hasMatch(_ needle: [UInt8], _ haystack: [UInt8]) -> Bool {
        var j = 0
        for c in needle {
            while j < haystack.count && !accepts(c, haystack[j]) { j += 1 }
            if j == haystack.count { return false }
            j += 1
        }
        return true
    }

    /// Scores as fzy does, or nil when the needle is not a subsequence. Cells compare as fzy's filter does. fzy's own
    /// matrix folds case, which agrees on lowercase needles, while here an uppercase character aligns only with itself.
    static func match(_ needle: [UInt8], _ haystack: [UInt8]) -> (score: Double, positions: [Int])? {
        guard hasMatch(needle, haystack) else { return nil }
        let n = needle.count, m = haystack.count
        if n == 0 || m > 1024 { return (-.infinity, []) }
        if n == m { return (.infinity, Array(0..<n)) }

        var bonus = [Double](repeating: 0, count: m)
        var last = UInt8(ascii: "/")
        for j in 0..<m {
            bonus[j] = bonusStates[bonusIndex[Int(haystack[j])]][Int(last)]
            last = haystack[j]
        }
        let row = [Double](repeating: -.infinity, count: m)
        var d = [[Double]](repeating: row, count: n)
        var best = [[Double]](repeating: row, count: n)
        for i in 0..<n {
            var prevScore = -Double.infinity
            let gap = i == n - 1 ? gapTrailing : gapInner
            for j in 0..<m {
                if accepts(needle[i], haystack[j]) {
                    var score = -Double.infinity
                    if i == 0 {
                        score = Double(j) * gapLeading + bonus[j]
                    } else if j > 0 {
                        score = max(best[i - 1][j - 1] + bonus[j], d[i - 1][j - 1] + matchConsecutive)
                    }
                    d[i][j] = score
                    prevScore = max(score, prevScore + gap)
                    best[i][j] = prevScore
                } else {
                    d[i][j] = -.infinity
                    prevScore = prevScore + gap
                    best[i][j] = prevScore
                }
            }
        }

        var positions = [Int](repeating: 0, count: n)
        var required = false
        var j = m - 1
        for i in stride(from: n - 1, through: 0, by: -1) {
            while j >= 0 {
                if d[i][j] != -.infinity && (required || d[i][j] == best[i][j]) {
                    required = i > 0 && j > 0 && best[i][j] == d[i - 1][j - 1] + matchConsecutive
                    positions[i] = j
                    j -= 1
                    break
                }
                j -= 1
            }
        }
        return (best[n - 1][m - 1], positions)
    }
}
