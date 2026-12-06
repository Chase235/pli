/// Text the palette can match, prepared once and scored on every keystroke.
///
/// Preparing keeps each character's key in both cases and its bonus, so a keystroke reads arrays and copies nothing.
/// Plain ASCII prepares from its bytes. Other text prepares by character.
public struct Candidate: Sendable {
    public let text: String
    let narrow: Keys<UInt8>
    let wide: Keys<UInt32>
    let bonus: [Fzy.Bonus]

    public init(_ text: String) {
        self.text = text
        var bonus: [Fzy.Bonus] = []
        if Key.isPlainASCII(text) {
            narrow = Keys(ascii: text, bonus: &bonus)
            wide = Keys()
        } else {
            narrow = Keys()
            wide = Keys(unicode: text, bonus: &bonus)
        }
        self.bonus = bonus
    }

    var isPlainASCII: Bool { wide.exact.isEmpty }

    /// The ranges of `text` the positions cover, with adjacent characters joined, for highlighting.
    /// Positions out of range or out of ascending order are skipped.
    public func ranges(of positions: [Int]) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var k = 0, offset = 0
        var index = text.startIndex
        while index < text.endIndex && k < positions.count {
            let next = text.index(after: index)
            while k < positions.count && positions[k] < offset { k += 1 }
            if k < positions.count && positions[k] == offset {
                if let last = ranges.last, last.upperBound == index {
                    ranges[ranges.count - 1] = last.lowerBound..<next
                } else {
                    ranges.append(index..<next)
                }
                k += 1
            }
            index = next
            offset += 1
        }
        return ranges
    }
}
