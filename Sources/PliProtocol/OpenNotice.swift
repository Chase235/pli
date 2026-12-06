import Foundation

/// The distributed notification `pli open` posts and the app answers: its object is an absolute folder (SPEC 7).
public enum OpenNotice {
    public static let name = Notification.Name("com.chasegobble.pli.open")
}
