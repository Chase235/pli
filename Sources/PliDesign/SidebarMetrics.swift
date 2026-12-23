import CoreGraphics

/// The spacing inside the sidebar card that SPEC 15.3 leaves open, measured from the round 5 renders of the Frames
/// view at 2x. SPEC 15.3 names the rest: the padding, the row heights and pitches, the radii and the indent.
extension Metrics.Sidebar {
    /// A label's line over the list, such as the Frames label's, from the card's padding down. Its text centers 9 pt
    /// below the padding.
    public static let labelRow: CGFloat = 18
    /// From a label's line to the first row under it.
    public static let labelGap: CGFloat = 6
    /// From the last folder to the loose frames.
    public static let sectionGap: CGFloat = 14
    /// From the view switch down to the list.
    public static let listGap: CGFloat = 16
    /// From a folder row's foot to its first member.
    public static let folderTail: CGFloat = 4
    /// From a folder's last row to the next folder.
    public static let groupGap: CGFloat = 8
    /// A frame row's two lines center this far down from the row's top.
    public static let firstLine: CGFloat = 15
    public static let secondLine: CGFloat = 32
    /// From a state mark to its row's name.
    public static let markGap: CGFloat = 7
    /// From a name to its pill: a folder's count or a frame's model.
    public static let pillGap: CGFloat = 9
    /// The least room between a name and what sits at its right.
    public static let nameGap: CGFloat = 8
    /// The keyboard focus ring pli draws, in `text`, so the system accent never shows.
    public static let focusRing: CGFloat = 1.5
    /// A scroll position mark, drawn only while the list overflows.
    public static let scrollMark: CGFloat = 3
    /// How far past the window's left edge a hidden sidebar's card rests, so its rest shadow is out of sight too.
    public static let slideClearance: CGFloat = 12
    /// The inline field that renames a frame or a folder: its height, and how far the field's own text sits inside its
    /// edge, so a frame's editor can start its edge that far before the name and leave the text where the name was.
    public static let editorHeight: CGFloat = 22
    public static let editorTextInset: CGFloat = 2
    /// Small enough to clear the name, which sits 2 pt inside the field.
    public static let editorRadius: CGFloat = 4
    /// How far the pointer travels with the button down before a row starts to drag.
    public static let dragThreshold: CGFloat = 4
}
