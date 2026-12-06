import Foundation

/// Orders the palette's entries for a query: exact prefix first, then fzy's score, then recency, then the entries' own order.
public struct Ranker: Sendable {
    public struct Entry: Sendable {
        public var text: String
        public var recency: Recency

        public init(_ text: String, recency: Recency = Recency()) {
            self.text = text
            self.recency = recency
        }
    }

    public struct Ranked: Sendable, Equatable {
        /// The entry's index in the list the ranker was built from.
        public let index: Int
        public let score: Double
        public let isPrefix: Bool
        /// The entry's recency weight at the time of ranking.
        public let recency: Double
    }

    public let candidates: [Candidate]
    private let recencies: [Recency]
    private var scorer = Scorer()
    private var rows: [Ranked] = []

    public init(_ entries: [Entry]) {
        candidates = entries.map { Candidate($0.text) }
        recencies = entries.map(\.recency)
    }

    public mutating func rank(_ query: Query, at now: Date) -> [Ranked] {
        rows.removeAll(keepingCapacity: true)
        for index in candidates.indices {
            guard let outcome = scorer.evaluate(query, candidates[index], tracing: false) else { continue }
            let weight = recencies[index].weight(at: now)
            rows.append(Ranked(index: index, score: outcome.score, isPrefix: outcome.isPrefix, recency: weight))
        }
        rows.sort { Self.precedes($0, $1) }
        return rows
    }

    /// The score and positions of one entry, for highlighting a row the palette shows.
    public mutating func match(_ query: Query, entry index: Int) -> Match? {
        guard candidates.indices.contains(index) else { return nil }
        return scorer.match(query, candidates[index])
    }

    private static func precedes(_ a: Ranked, _ b: Ranked) -> Bool {
        if a.isPrefix != b.isPrefix { return a.isPrefix }
        if a.score != b.score { return a.score > b.score }
        if a.recency != b.recency { return a.recency > b.recency }
        return a.index < b.index
    }
}
