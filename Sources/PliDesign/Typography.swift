import CoreGraphics

/// SPEC 15.2's sizes, in points. Brightness carries hierarchy, never weight, so a role names a size and a face and
/// leaves its color to the tokens.
public enum Typography {
    /// SF Mono for the terminal grid. The font size commands move it inside `gridSizes`.
    public static let grid: CGFloat = 13
    public static let gridSizes: ClosedRange<CGFloat> = 9...24
    /// SF Mono for data: the label strip, frame numbers, a row's second line, branches, paths and counts.
    public static let data: CGFloat = 11
    /// SF Pro for names: sidebar rows, favorites, the view switch, menus and settings.
    public static let name: CGFloat = 13
    /// SF Pro for small labels, such as "Favorites", and secondary settings text.
    public static let label: CGFloat = 11
    /// A fraction of the size, as Figma and CSS write tracking.
    public static let labelTracking: CGFloat = 0.02
    /// New York for empty states, settings titles and the palette header.
    public static let display: CGFloat = 20
}
