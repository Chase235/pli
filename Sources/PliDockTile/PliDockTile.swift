import AppKit

/// The Dock's tile for pli while pli is closed. The Dock loads this plug-in for the app in its own process, so the
/// choice made in settings shows without anything inside the signed bundle changing. It draws no icon for Field, which
/// leaves the bundle's own.
@objc(PliDockTile)
@MainActor
public final class PliDockTile: NSObject, @preconcurrency NSDockTilePlugIn {
    private var tile: NSDockTile?
    private var observer: (any NSObjectProtocol)?

    public func setDockTile(_ dockTile: NSDockTile?) {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
        observer = nil
        tile = dockTile
        guard dockTile != nil else { return }
        refresh()
        // The app posts this after it writes the choice, so a change made while pli runs shows once it quits.
        observer = DistributedNotificationCenter.default().addObserver(
            forName: DockTileChoice.notification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    private func refresh() {
        guard let tile else { return }
        let app = DockTileChoice.hostApp(ofPlugIn: Bundle(for: PliDockTile.self).bundleURL)
        let identifier = Bundle(url: app)?.bundleIdentifier ?? ""
        if let url = DockTileChoice.imageURL(stored: DockTileChoice.stored(hostIdentifier: identifier), bundle: app),
           let image = NSImage(contentsOf: url) {
            let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 128, height: 128))
            view.image = image
            view.imageScaling = .scaleProportionallyUpOrDown
            tile.contentView = view
        } else {
            tile.contentView = nil
        }
        tile.display()
    }
}
