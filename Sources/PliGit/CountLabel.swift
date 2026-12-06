/// Formats commit counts for a sidebar row: `+N` ahead, `−M` behind, nothing at zero.
public enum CountLabel {
    /// U+2212, so a count never reads as a hyphen.
    public static let minusSign = "\u{2212}"

    public static func ahead(_ count: Int) -> String {
        count > 0 ? "+\(count)" : ""
    }

    public static func behind(_ count: Int) -> String {
        count > 0 ? minusSign + String(count) : ""
    }

    public static func pair(ahead aheadCount: Int, behind behindCount: Int) -> String {
        let leading = ahead(aheadCount)
        let trailing = behind(behindCount)
        if leading.isEmpty { return trailing }
        if trailing.isEmpty { return leading }
        return leading + " " + trailing
    }
}
