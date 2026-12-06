/// A query matched in a candidate.
public struct Match: Sendable, Equatable {
    /// fzy's score, higher is better. An exact match scores `.infinity`. An empty query, or a candidate longer than fzy scores, scores `-.infinity`.
    public let score: Double
    /// The offset of each matched character in the candidate, one per query character, ascending.
    public let positions: [Int]

    public init(score: Double, positions: [Int]) {
        self.score = score
        self.positions = positions
    }
}

/// fzy's scorer. It keeps its working rows between calls, so once they fit the longest candidate, scoring allocates nothing.
public struct Scorer: Sendable {
    private var matchRow: [Double] = []
    private var bestRow: [Double] = []
    private var lows: [Int] = []
    private var highs: [Int] = []
    private var trace: [UInt8] = []

    public init() {}

    /// The candidate's score, or nil when the query is not a subsequence of it.
    public mutating func score(_ query: Query, _ candidate: Candidate) -> Double? {
        evaluate(query, candidate, tracing: false)?.score
    }

    /// The score and the matched positions, or nil when the query is not a subsequence of the candidate.
    public mutating func match(_ query: Query, _ candidate: Candidate) -> Match? {
        evaluate(query, candidate, tracing: true).map { Match(score: $0.score, positions: $0.positions) }
    }

    struct Outcome {
        var score: Double
        var isPrefix: Bool
        var positions: [Int]
    }

    mutating func evaluate(_ query: Query, _ candidate: Candidate, tracing: Bool) -> Outcome? {
        if candidate.isPlainASCII {
            return evaluate(query, candidate.narrow, candidate.bonus, tracing: tracing)
        }
        return evaluate(query, candidate.wide, candidate.bonus, tracing: tracing)
    }

    private mutating func evaluate<K>(_ query: Query, _ keys: Keys<K>, _ bonus: [Fzy.Bonus], tracing: Bool) -> Outcome? {
        let n = query.terms.count, m = keys.exact.count
        if n == 0 { return Outcome(score: -.infinity, isPrefix: true, positions: []) }
        guard n <= m else { return nil }
        if m > Fzy.maxLength {
            var positions: [Int] = []
            guard let isPrefix = Self.scan(query, keys, { _, j in if tracing { positions.append(j) } }) else { return nil }
            return Outcome(score: -.infinity, isPrefix: isPrefix, positions: positions)
        }
        reserve(m)
        guard let isPrefix = Self.scan(query, keys, { i, j in lows[i] = j }) else { return nil }
        if n == m { return Outcome(score: .infinity, isPrefix: true, positions: tracing ? Array(0..<n) : []) }
        markEnds(query, keys)
        let score = align(query, keys, bonus, tracing: tracing)
        return Outcome(score: score, isPrefix: isPrefix, positions: tracing ? backtrack(n, m) : [])
    }

    private mutating func reserve(_ m: Int) {
        guard matchRow.count < m else { return }
        var size = max(matchRow.count, 32)
        while size < m { size *= 2 }
        matchRow = [Double](repeating: -.infinity, count: size)
        bestRow = [Double](repeating: -.infinity, count: size)
        lows = [Int](repeating: 0, count: size)
        highs = [Int](repeating: 0, count: size)
    }

    /// Ends row i just before the latest offset character i + 1 can take, found by the rightmost alignment.
    private mutating func markEnds<K>(_ query: Query, _ keys: Keys<K>) {
        let n = query.terms.count, m = keys.exact.count
        highs[n - 1] = m - 1
        var j = m - 1
        for i in stride(from: n - 1, to: 0, by: -1) {
            let (haystack, wanted) = Self.row(query, i, keys)
            while j > i && UInt32(truncatingIfNeeded: haystack[j]) != wanted { j -= 1 }
            highs[i - 1] = j - 1
            j -= 1
        }
    }

    /// The candidate's keys in the case query character i compares in, and that character's key among them.
    /// A cluster the candidate lacks matches nothing.
    @inline(__always) private static func row<K>(_ query: Query, _ i: Int, _ keys: Keys<K>) -> (haystack: [K], key: UInt32) {
        let term = query.terms[i]
        let haystack = term.isExact ? keys.exact : keys.folded
        guard term.key >= Key.queryCluster else { return (haystack, term.key) }
        let slot = Int(term.key - Key.queryCluster)
        let clusters = term.isExact ? keys.exactClusters : keys.foldedClusters
        guard slot < query.clusters.count, let found = clusters.firstIndex(of: query.clusters[slot]) else { return (haystack, Key.absent) }
        return (haystack, Key.cluster + UInt32(truncatingIfNeeded: found))
    }

    /// Walks the leftmost alignment, handing `take` each query character's offset. Nil when the query is not a
    /// subsequence, otherwise whether it is a prefix, which holds exactly when character i lands at offset i.
    @inline(__always) private static func scan<K>(_ query: Query, _ keys: Keys<K>, _ take: (Int, Int) -> Void) -> Bool? {
        let m = keys.exact.count
        var j = 0, isPrefix = true
        for i in query.terms.indices {
            let (haystack, wanted) = row(query, i, keys)
            while j < m && UInt32(truncatingIfNeeded: haystack[j]) != wanted { j += 1 }
            guard j < m else { return nil }
            take(i, j)
            isPrefix = isPrefix && j == i
            j += 1
        }
        return isPrefix
    }

    /// fzy's match_row over every row, src/match.c:70-146, keeping one row of each matrix in place. Row i runs from
    /// where character i first fits to its end mark. Outside that band the full matrices hold minus infinity or
    /// values no later row reads. With tracing on, each cell records what fzy's backtrack reads.
    private mutating func align<K>(_ query: Query, _ keys: Keys<K>, _ bonus: [Fzy.Bonus], tracing: Bool) -> Double {
        let n = query.terms.count, m = keys.exact.count
        if tracing && trace.count < n * m { trace = [UInt8](repeating: 0, count: n * m) }
        for i in 0..<n {
            let (haystack, key) = Self.row(query, i, keys)
            let gap = i == n - 1 ? Fzy.gapTrailing : Fzy.gapInner
            var score = -Double.infinity
            var diagonalMatch = -Double.infinity, diagonalBest = -Double.infinity
            let first = lows[i]
            if i > 0 && first > 0 {
                diagonalMatch = matchRow[first - 1]
                diagonalBest = bestRow[first - 1]
            }
            for j in stride(from: first, through: highs[i], by: 1) {
                let aboveMatch = matchRow[j], aboveBest = bestRow[j]
                var flags: UInt8 = 0
                if UInt32(truncatingIfNeeded: haystack[j]) == key {
                    var here = -Double.infinity
                    if i == 0 {
                        here = Double(j) * Fzy.gapLeading + bonus[j].value
                    } else if j > 0 {
                        here = max(diagonalBest + bonus[j].value, diagonalMatch + Fzy.consecutive)
                    }
                    score = max(here, score + gap)
                    matchRow[j] = here
                    if tracing {
                        if here > -.infinity { flags |= Trace.matched }
                        if here == score { flags |= Trace.best }
                        if i > 0 && j > 0 && score == diagonalMatch + Fzy.consecutive { flags |= Trace.consecutive }
                    }
                } else {
                    score += gap
                    matchRow[j] = -.infinity
                }
                bestRow[j] = score
                if tracing { trace[i * m + j] = flags }
                diagonalMatch = aboveMatch
                diagonalBest = aboveBest
            }
        }
        return bestRow[m - 1]
    }

    /// fzy's backtrack, src/match.c:189-216: the latest optimal alignment.
    private mutating func backtrack(_ n: Int, _ m: Int) -> [Int] {
        var positions = [Int](repeating: 0, count: n)
        var required = false
        var j = m - 1
        for i in stride(from: n - 1, through: 0, by: -1) {
            while j >= 0 {
                let flags = trace[i * m + j]
                j -= 1
                if flags & Trace.matched != 0 && (required || flags & Trace.best != 0) {
                    required = flags & Trace.consecutive != 0
                    positions[i] = j + 1
                    break
                }
            }
        }
        if trace.count > Trace.keptBytes { trace = [] }
        return positions
    }
}

private enum Trace {
    static let matched: UInt8 = 1
    static let best: UInt8 = 2
    static let consecutive: UInt8 = 4
    /// A long query against a long candidate needs up to a megabyte; keep only a small trace between calls.
    static let keptBytes = 1 << 16
}
