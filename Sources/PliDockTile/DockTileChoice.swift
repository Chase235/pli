import Foundation

/// Which app icon the Dock tile plug-in draws while pli is closed (SPEC 11.5). The user defaults key and the names
/// are pli's own, spelled again here because the Dock loads this library without the rest of pli.
public enum DockTileChoice {
    public static let defaultsKey = "appIcon"
    public static let notification = Notification.Name("com.chasegobble.pli.appIconChanged")
    public static let names = ["field", "petals", "moon"]

    /// The image to draw for a stored value, or nil to leave the bundle's own icon showing: Field, a value pli never
    /// writes, and a bundle without the image.
    public static func imageURL(stored: String?, bundle app: URL) -> URL? {
        guard let stored, stored != names[0], names.contains(stored) else { return nil }
        let url = app.appending(path: "Contents/Resources/AppIcons/\(stored).png")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The app bundle that holds a plug-in at `Contents/PlugIns/<name>.docktileplugin`.
    public static func hostApp(ofPlugIn plugIn: URL) -> URL {
        plugIn.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    public static func stored(hostIdentifier: String) -> String? {
        CFPreferencesAppSynchronize(hostIdentifier as CFString)
        return CFPreferencesCopyAppValue(defaultsKey as CFString, hostIdentifier as CFString) as? String
    }
}
