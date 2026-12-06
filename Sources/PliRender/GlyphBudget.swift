/// How many glyphs a display refresh may shape and rasterize for the first time. Core Text takes about 55
/// microseconds for each, so a screen that brings in hundreds of new glyphs spent several refreshes in one main
/// thread turn. A glyph past the allowance draws blank, nothing is cached for it, and the rows that held it build
/// again on the next refresh (SPEC 8.2).
///
/// `limit` is how many each refresh may make, and `begin()` starts a refresh's allowance. A renderer that never
/// calls `begin()` and never sets a limit is unlimited, as a capture is.
final class GlyphBudget {
    var limit = Int.max
    private var remaining = Int.max
    /// How many glyphs have drawn blank for want of allowance since launch. A row that finds this moved while it
    /// builds is not yet complete.
    private(set) var deferrals = 0

    func begin() {
        remaining = limit
    }

    /// Spends one glyph of the allowance, or counts a deferral and returns false when none is left.
    func take() -> Bool {
        guard remaining > 0 else {
            deferrals &+= 1
            return false
        }
        remaining -= 1
        return true
    }
}
