import Foundation

/// A character's key is its byte or its scalar after NFC. A character of several scalars keys by an index into a table of them.
enum Key {
    static let cluster: UInt32 = 0x11_0000
    static let queryCluster: UInt32 = 0x8000_0000
    static let clusterLimit = Int(queryCluster - cluster) - 2
    static let overflow: UInt32 = queryCluster - 2
    static let absent: UInt32 = .max

    static func isPlainASCII(_ text: String) -> Bool {
        text.utf8.allSatisfy { $0 < 0x80 && $0 != 0x0D }
    }

    /// Lowercase of uppercase, so final sigma folds with sigma, kept only where each step is one scalar.
    static func fold(_ s: Unicode.Scalar) -> Unicode.Scalar {
        simpleFold(s) ?? single(s.properties.lowercaseMapping) ?? s
    }

    /// Lowercase of uppercase, or nil when either mapping takes more than one scalar.
    static func simpleFold(_ s: Unicode.Scalar) -> Unicode.Scalar? {
        guard let upper = single(s.properties.uppercaseMapping) else { return nil }
        return single(upper.properties.lowercaseMapping)
    }

    static func single(_ text: String) -> Unicode.Scalar? {
        let scalars = text.unicodeScalars
        guard let first = scalars.first, scalars.index(after: scalars.startIndex) == scalars.endIndex else { return nil }
        return first
    }
}

/// One character in one case: a scalar, or a cluster of several.
enum Unit {
    case scalar(UInt32)
    case cluster(String)

    /// The character after NFC, and the same with its case folded.
    ///
    /// Folding runs on the decomposed character and composes the result, because some letters are precomposed in
    /// one case only: J with a caron folds to U+01F0, and U+0130 folds to i with a combining dot above.
    static func forms(of c: Character) -> (exact: Unit, folded: Unit) {
        if let b = c.plainASCII {
            return (.scalar(UInt32(b)), .scalar(UInt32(Fzy.lower(b))))
        }
        let normal = String(c).precomposedStringWithCanonicalMapping
        if let s = Key.single(normal), let folded = Key.simpleFold(s) {
            return (.scalar(s.value), .scalar(folded.value))
        }
        let exact = Unit(normal)
        var folded = String.UnicodeScalarView(), changed = false
        for s in String(c).decomposedStringWithCanonicalMapping.unicodeScalars {
            let f = Key.fold(s)
            changed = changed || f != s
            folded.append(f)
        }
        return (exact, changed ? Unit(String(folded).precomposedStringWithCanonicalMapping) : exact)
    }

    private init(_ normal: String) {
        if let s = Key.single(normal) {
            self = .scalar(s.value)
        } else {
            self = .cluster(normal)
        }
    }
}

/// A candidate's keys in both cases: bytes for plain ASCII, scalars and cluster tables otherwise.
/// When folding changes nothing, the two arrays share one buffer.
struct Keys<Element: FixedWidthInteger & UnsignedInteger & Sendable>: Sendable {
    private(set) var exact: [Element] = []
    private(set) var folded: [Element] = []
    private(set) var exactClusters: [String] = []
    private(set) var foldedClusters: [String] = []

    init() {}
}

extension Keys where Element == UInt8 {
    init(ascii text: String, bonus: inout [Fzy.Bonus]) {
        exact = Array(text.utf8)
        folded = exact.contains { $0 &- 0x41 < 26 } ? exact.map(Fzy.lower) : exact
        bonus.reserveCapacity(exact.count)
        var last = UInt8(ascii: "/")
        for b in exact {
            bonus.append(Fzy.bonus(Fzy.before(last), Fzy.kind(b)))
            last = b
        }
    }
}

extension Keys where Element == UInt32 {
    init(unicode text: String, bonus: inout [Fzy.Bonus]) {
        var exactIDs: [String: UInt32] = [:], foldedIDs: [String: UInt32] = [:]
        var before = Fzy.Before.slash
        for c in text {
            bonus.append(Fzy.bonus(before, Fzy.kind(c)))
            before = Fzy.before(c)
            let forms = Unit.forms(of: c)
            exact.append(Self.key(forms.exact, &exactClusters, &exactIDs))
            folded.append(Self.key(forms.folded, &foldedClusters, &foldedIDs))
        }
        if folded == exact { folded = exact }
    }

    private static func key(_ unit: Unit, _ table: inout [String], _ ids: inout [String: UInt32]) -> UInt32 {
        switch unit {
        case let .scalar(value):
            return value
        case let .cluster(cluster):
            if let id = ids[cluster] { return id }
            guard table.count < Key.clusterLimit else { return Key.overflow }
            let id = Key.cluster + UInt32(truncatingIfNeeded: table.count)
            table.append(cluster)
            ids[cluster] = id
            return id
        }
    }
}
