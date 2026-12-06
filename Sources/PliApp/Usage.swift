import AppKit
import PliUsage

/// The usage counts, started only in a build that carries PostHog's token (docs/analytics-design.md). It checks at
/// launch, when pli becomes the active app and when the Mac wakes, and never on a timer.
@MainActor
enum Usage {
    private static var counter: UsageCounter?
    private static var observers: [NSObjectProtocol] = []

    static func start(info: [String: Any]? = Bundle.main.infoDictionary, defaults: UserDefaults = .standard) {
        guard counter == nil, let token = UsageCounter.token(in: info) else { return }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let made = UsageCounter(
            token: token, version: info?["CFBundleShortVersionString"] as? String ?? "unknown",
            macos: "\(system.majorVersion).\(system.minorVersion)", defaults: defaults)
        counter = made
        let check = { Task { @MainActor in await made.check() } }
        observers = [
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in _ = check() },
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in _ = check() },
        ]
        _ = check()
    }
}
