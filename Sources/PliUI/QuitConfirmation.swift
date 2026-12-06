import AppKit

/// What the quit decision asks of the system, apart from the cards: the Apple event's reason, ending pli, and
/// answering the question `applicationShouldTerminate` left open. The app uses ``live``, and a test stands in its own,
/// so no test ever ends the test process.
struct QuitEnvironment {
    var reason: @MainActor () -> QuitReason
    var reply: @MainActor (Bool) -> Void
    var terminate: @MainActor () -> Void

    static let live = QuitEnvironment(
        reason: { QuitReason.of(NSAppleEventManager.shared().currentAppleEvent) },
        reply: { NSApp.reply(toApplicationShouldTerminate: $0) },
        terminate: { NSApp.terminate(nil) })
}

/// Decides whether a quit stops at the confirmation (SPEC 11.10). `applicationShouldTerminate` asks it, and it answers
/// `terminateLater` while the card shows, then Quit or Cancel gives the answer.
@MainActor
final class QuitConfirmation {
    private let environment: QuitEnvironment
    private let canAsk: () -> Bool
    private let show: () -> Void
    private let hide: () -> Void
    private var skipsNext = false
    /// Whether the card is up and the system is waiting on its answer.
    private(set) var isAsking = false

    /// `canAsk` says whether there is a window to ask in. `show` and `hide` put the card up and take it down.
    init(_ environment: QuitEnvironment, canAsk: @escaping () -> Bool, show: @escaping () -> Void, hide: @escaping () -> Void) {
        self.environment = environment
        self.canAsk = canAsk
        self.show = show
        self.hide = hide
    }

    /// The app delegate's answer. The system's own quits, a quit with no window to ask in, a quit marked to skip and a
    /// quit while the card already shows all go through.
    func shouldTerminate() -> NSApplication.TerminateReply {
        if skipsNext || isAsking { return .terminateNow }
        guard !environment.reason().isTheSystems, canAsk() else { return .terminateNow }
        isAsking = true
        show()
        return .terminateLater
    }

    /// Cmd-Q and the commands that mean it: asks, or with the card up, answers it.
    func quit() {
        if isAsking { confirm() } else { environment.terminate() }
    }

    /// Quits with no question, for a quit that has asked already or that nobody can answer, such as a `SIGTERM`.
    func quitWithoutAsking() {
        skipsNext = true
        environment.terminate()
        skipsNext = false
    }

    /// Lets the next quit through with no card, for a quit the owner has chosen elsewhere, such as an update's
    /// install and relaunch.
    func skipNextAsk() { skipsNext = true }

    /// Quit, from the card. The card stays up as pli ends, so the canvas does not flash back in.
    func confirm() {
        guard isAsking else { return }
        isAsking = false
        environment.reply(true)
    }

    /// Cancel, from the card.
    func cancel() {
        guard isAsking else { return }
        isAsking = false
        hide()
        environment.reply(false)
    }
}
