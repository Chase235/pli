/// How a query treats letter case. Smart is fzy's rule: an uppercase character matches only its own case, and every
/// other character matches either case.
public enum CaseMode: Sendable {
    case smart
    case insensitive
    case sensitive
}

/// What the person typed, prepared once per keystroke.
///
/// A query matches character by character. Characters match when they are canonically equivalent, so a composed
/// é matches a decomposed one. A character compared without case also matches across case, beyond ASCII. Accents count.
public struct Query: Sendable {
    public let text: String
    let terms: [Term]
    let clusters: [String]

    /// One character's key, and whether it compares with the candidate's exact keys or its folded ones.
    struct Term: Sendable {
        let key: UInt32
        let isExact: Bool
    }

    public init(_ text: String, case mode: CaseMode = .smart) {
        self.text = text
        if Key.isPlainASCII(text) {
            terms = text.utf8.map { b in
                let isExact = mode == .sensitive || (mode == .smart && b &- 0x41 < 26)
                return Term(key: UInt32(isExact ? b : Fzy.lower(b)), isExact: isExact)
            }
            clusters = []
            return
        }
        var terms: [Term] = [], clusters: [String] = []
        for c in text {
            let isExact = mode == .sensitive || (mode == .smart && c.isUppercase)
            let forms = Unit.forms(of: c)
            switch isExact ? forms.exact : forms.folded {
            case let .scalar(value):
                terms.append(Term(key: value, isExact: isExact))
            case let .cluster(cluster):
                guard clusters.count < Key.clusterLimit else {
                    terms.append(Term(key: Key.absent, isExact: isExact))
                    continue
                }
                terms.append(Term(key: Key.queryCluster + UInt32(truncatingIfNeeded: clusters.count), isExact: isExact))
                clusters.append(cluster)
            }
        }
        self.terms = terms
        self.clusters = clusters
    }

    /// Whether the character at `offset` matches only its own case. An offset outside the query is not case-sensitive.
    public func isCaseSensitive(at offset: Int) -> Bool {
        terms.indices.contains(offset) && terms[offset].isExact
    }
}
