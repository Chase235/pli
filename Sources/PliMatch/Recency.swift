import Foundation

/// How often and how lately an entry was used. Each use adds one, and the sum halves every ten days.
public struct Recency: Sendable, Equatable {
    public static let halfLife: TimeInterval = 10 * 86_400

    /// The weight as of `lastUse`.
    public private(set) var weight: Double = 0
    public private(set) var lastUse: Date?

    public init() {}

    public init(weight: Double, lastUse: Date) throws(RecencyError) {
        guard weight.isFinite, weight >= 0 else { throw .invalidWeight }
        guard lastUse.timeIntervalSinceReferenceDate.isFinite else { throw .invalidDate }
        self.weight = weight
        self.lastUse = lastUse
    }

    /// A time that is not finite is ignored. A time before the last use counts as the last use.
    public mutating func recordUse(at date: Date) {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return }
        weight = weight(at: date) + 1
        if let lastUse, lastUse > date { return }
        lastUse = date
    }

    public func weight(at date: Date) -> Double {
        guard let lastUse else { return 0 }
        let age = date.timeIntervalSince(lastUse)
        guard age.isFinite, age > 0 else { return weight }
        return weight * exp2(-age / Self.halfLife)
    }
}

public enum RecencyError: Error, Equatable, Sendable {
    case invalidWeight
    case invalidDate
}
