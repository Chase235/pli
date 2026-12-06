import CoreGraphics

/// Points. SPEC 5's `LayoutMetrics` defaults carry the same inset, gap, padding and strip, and the two must agree.
public enum Metrics {
    public static let inset: CGFloat = 10
    public static let gap: CGFloat = 10
    public static let padding: CGFloat = 20
    public static let strip: CGFloat = 48
    public static let cardRadius: CGFloat = 12
    public static let hairline: CGFloat = 1
    public static let activeEdge: CGFloat = 0.5
    public static let liftRise: CGFloat = 2

    /// A frame's corner radius: 12 pt, or half its shorter side when that is less, so the smallest frames round off
    /// cleanly (SPEC 8.5).
    public static func cardRadius(width: CGFloat, height: CGFloat) -> CGFloat {
        max(0, min(cardRadius, min(width, height) / 2))
    }

    /// A frame under the text floor (SPEC 5 and 8.5). `LayoutMetrics` carries the mark's width, the strip, the gap and the
    /// padding that decide which label a miniature shows, and the two must agree.
    public enum Miniature {
        /// A strip too narrow for this much name drops the name, so no card shows an ellipsis alone.
        public static let nameLeast: CGFloat = 24
    }

    public enum DotGrid {
        public static let pitch: CGFloat = 16
        public static let dot: CGFloat = 1.5
    }

    public enum Mark {
        public static let diameter: CGFloat = 7
        /// Smaller as well as dimmer, so idle never differs from working by brightness alone.
        public static let idleDiameter: CGFloat = 5
        public static let stroke: CGFloat = 1.5
        public static let dash = CGSize(width: 7, height: 1.5)
    }

    public enum Sidebar {
        public static let padding: CGFloat = 16
        public static let favoritePitch: CGFloat = 28
        public static let leafRow: CGFloat = 46
        public static let leafRowPitch: CGFloat = 48
        public static let folderRow: CGFloat = 34
        public static let memberIndent: CGFloat = 14
        public static let worktreeRow: CGFloat = 24
        public static let rowRadius: CGFloat = 8
        public static let rowInset: CGFloat = 8
    }

    public enum CountPill {
        public static let size = CGSize(width: 22, height: 18)
        public static let radius: CGFloat = 9
        /// The room a count's text leaves inside its pill, both sides together.
        public static let padding: CGFloat = 12
    }

    /// The owner's wordmark at the foot of the sidebar card (SPEC 11). It keeps its drawn size at every sidebar width.
    public enum Wordmark {
        /// The drawing's bounds, from its source paths.
        public static let size = CGSize(width: 47.05, height: 35.36)
        /// The rows above stop this far over the plate's top edge.
        public static let clearance: CGFloat = 24
    }

    public enum ViewSwitch {
        public static let height: CGFloat = 30
        public static let radius: CGFloat = 8
        public static let segmentHeight: CGFloat = 24
        public static let segmentRadius: CGFloat = 6
        /// The hidden room's mark sits this far from its segment's right edge, where a folder row's mark sits from its row's.
        public static let markInset: CGFloat = 8
        /// The least room between the hidden room's name and its mark.
        public static let markGap: CGFloat = 6
    }
}
