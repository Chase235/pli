import AppKit
import PliUI
import Sparkle

/// Sparkle, in release builds only (SPEC 18). It checks once a day, shows its own window, and installs only when the
/// owner says so. Its relaunch skips the quit card, since Install and Relaunch already answered it.
@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
    private var controller: SPUStandardUpdaterController?
    private let quit: @MainActor () -> Void

    init(quit: @escaping @MainActor () -> Void) {
        self.quit = quit
        super.init()
    }

    func start(info: [String: Any]? = Bundle.main.infoDictionary) {
        guard controller == nil, UpdateFeed.isOn(info) else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    func menuItem() -> NSMenuItem? {
        guard let controller else { return nil }
        let item = NSMenuItem(
            title: UpdateFeed.menuTitle, action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        item.target = controller
        return item
    }

    nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        MainActor.assumeIsolated { quit() }
    }
}
