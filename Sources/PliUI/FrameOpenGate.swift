import Foundation
import PliState

/// A frame about to open: the room, the kind, where, and whether the owner is there to answer (`pli open` is not).
struct FrameRequest {
    let room: Room
    let kind: NewLeaf
    let place: SessionPlace?
    let interactive: Bool
}

/// A step a room runs before a frame opens in it (SPEC 6.2). `done` carries the fields the frame's record keeps, or nil
/// to open nothing.
@MainActor
protocol FrameOpenGate: AnyObject {
    func prepare(_ request: FrameRequest, done: @escaping @MainActor ([String: JSONValue]?) -> Void)
}
