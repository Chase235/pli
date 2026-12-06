import Foundation
import PliProtocol

/// One palette entry's recent use, which SPEC 13 ranks on last: PliMatch's `Recency` as the two numbers it
/// restores from, its weight as of `lastUse`.
public struct PaletteUse: Codable, Hashable, Sendable {
    /// `Recency.halfLife`, kept here because PliState stays free of PliMatch. SPEC 13 pins both.
    public static let halfLife: TimeInterval = 10 * 86_400
    public static let floor = 1.0 / 1_024
    public static let limit = 512

    public var weight: Double
    public var lastUse: Timestamp

    public init(weight: Double, lastUse: Timestamp) {
        self.weight = weight
        self.lastUse = lastUse
    }

    public func weight(at time: Timestamp) -> Double {
        let age = (Double(time.milliseconds) - Double(lastUse.milliseconds)) / 1000
        guard age > 0 else { return weight }
        return weight * exp2(-age / Self.halfLife)
    }

    /// What a save keeps (SPEC 17). A weight halves toward zero and never reaches it, so without the floor every
    /// target ever used would stay in the file. The limit holds the file's size however many targets are in use.
    static func kept(_ palette: [String: PaletteUse], at time: Timestamp) -> [String: PaletteUse] {
        var live: [(key: String, use: PaletteUse, weight: Double)] = []
        for (key, use) in palette {
            let weight = use.weight(at: time)
            if weight.isFinite, weight >= floor { live.append((key, use, weight)) }
        }
        if live.count > limit {
            live.sort { $0.weight != $1.weight ? $0.weight > $1.weight : $0.key < $1.key }
            live.removeLast(live.count - limit)
        }
        return Dictionary(uniqueKeysWithValues: live.map { ($0.key, $0.use) })
    }
}
