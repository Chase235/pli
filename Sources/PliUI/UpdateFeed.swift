import Foundation

/// Whether a build updates itself (SPEC 18). Only a release build carries Sparkle's feed and key in its Info.plist,
/// so a build made on this Mac never checks and is never replaced by a released one.
public enum UpdateFeed {
    public static let menuTitle = "Check for Updates…"

    public static func isOn(_ info: [String: Any]?) -> Bool {
        guard let feed = info?["SUFeedURL"] as? String, !feed.isEmpty,
              let key = info?["SUPublicEDKey"] as? String, !key.isEmpty
        else { return false }
        return true
    }
}
