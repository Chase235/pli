import os

/// The signpost SPEC 16.3 counts to prove draw on damage, one per presented frame. A process
/// cannot read its own signposts back, so the count kept beside it is what tests check.
struct FrameSignpost {
    private static let signposter = OSSignposter(subsystem: "com.chasegobble.pli", category: "render")
    private(set) var count = 0

    mutating func presented() {
        count &+= 1
        Self.signposter.emitEvent("frame")
    }
}
