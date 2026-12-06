import AppKit
@testable import PliUI
import Testing

private func code(_ text: String) -> OSType {
    text.utf8.reduce(0) { ($0 << 8) | OSType($1) }
}

/// A quit Apple event, with the reason `kAEQuitReason` carries when the system sent it.
private func quitEvent(reason: String? = nil) -> NSAppleEventDescriptor {
    let event = NSAppleEventDescriptor(
        eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication), targetDescriptor: nil,
        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    if let reason {
        event.setParam(NSAppleEventDescriptor(enumCode: code(reason)), forKeyword: AEKeyword(kAEQuitReason))
    }
    return event
}

@MainActor @Suite struct QuitReasonTests {
    @Test func aQuitWithNoReasonIsTheOwners() {
        #expect(QuitReason.of(quitEvent()) == .owner)
        #expect(QuitReason.of(nil) == .owner, "a menu key and a command run no Apple event at all")
    }

    @Test(arguments: [("rlgo", QuitReason.logOut), ("logo", .logOut), ("rest", .restart), ("rrst", .restart), ("shut", .shutDown), ("rsdn", .shutDown)])
    func theSystemsOwnReasonsAreRead(_ pair: (String, QuitReason)) {
        #expect(QuitReason.of(quitEvent(reason: pair.0)) == pair.1)
        #expect(pair.1.isTheSystems)
    }

    @Test func anyOtherReasonIsStillTheSystemsAndNeverHeldUp() {
        #expect(QuitReason.of(quitEvent(reason: "quia")) == .system(code("quia")))
        #expect(QuitReason.of(quitEvent(reason: "zzzz")) == .system(code("zzzz")))
        #expect(QuitReason.of(quitEvent(reason: "quia")).isTheSystems)
    }

    @Test func aReasonThatIsNotACodeIsStillAReason() {
        let event = quitEvent()
        event.setParam(NSAppleEventDescriptor(string: "now"), forKeyword: AEKeyword(kAEQuitReason))
        #expect(QuitReason.of(event).isTheSystems)
    }

    @Test func theOwnersQuitIsNotTheSystems() {
        #expect(!QuitReason.owner.isTheSystems)
    }

    @Test func theKeywordIsTheOneAppleDefines() {
        #expect(AEKeyword(kAEQuitReason) == code("why?"))
    }
}

/// The decision, with the AppKit calls stood in for, so no test ever ends the test process.
@MainActor private final class Rig {
    var reason = QuitReason.owner
    var canAsk = true
    private(set) var shown = 0
    private(set) var hidden = 0
    private(set) var replies: [Bool] = []
    private(set) var terminates = 0
    private(set) var answers: [NSApplication.TerminateReply] = []
    private(set) var gate: QuitConfirmation!

    init() {
        gate = QuitConfirmation(
            QuitEnvironment(
                reason: { [unowned self] in reason }, reply: { [unowned self] in replies.append($0) },
                terminate: { [unowned self] in
                    terminates += 1
                    answers.append(gate.shouldTerminate())
                }),
            canAsk: { [unowned self] in canAsk }, show: { [unowned self] in shown += 1 }, hide: { [unowned self] in hidden += 1 })
    }
}

@MainActor @Suite struct QuitConfirmationTests {
    @Test func theOwnersQuitShowsTheCardAndWaitsInsteadOfQuitting() {
        let rig = Rig()
        rig.gate.quit()
        #expect(rig.answers == [.terminateLater])
        #expect(rig.shown == 1)
        #expect(rig.gate.isAsking)
        #expect(rig.replies.isEmpty, "nothing is answered until the owner chooses")
    }

    @Test func quitAnswersYesAndLeavesTheCardUpUntilTheAppEnds() {
        let rig = Rig()
        rig.gate.quit()
        rig.gate.confirm()
        #expect(rig.replies == [true])
        #expect(!rig.gate.isAsking)
        #expect(rig.hidden == 0, "the canvas does not flash back in as pli goes")
    }

    @Test func cancelAnswersNoAndTakesTheCardDown() {
        let rig = Rig()
        rig.gate.quit()
        rig.gate.cancel()
        #expect(rig.replies == [false])
        #expect(rig.hidden == 1)
        #expect(!rig.gate.isAsking)
    }

    @Test func aSecondQuitWhileTheCardShowsQuits() {
        let rig = Rig()
        rig.gate.quit()
        rig.gate.quit()
        #expect(rig.replies == [true])
        #expect(rig.shown == 1, "no second card")
        #expect(rig.terminates == 1, "the second asks the card, not the system again")
    }

    @Test func aQuitTheSystemAsksForAgainWhileTheCardShowsQuitsAtOnce() {
        let rig = Rig()
        rig.gate.quit()
        #expect(rig.gate.shouldTerminate() == .terminateNow)
    }

    @Test(arguments: [QuitReason.logOut, .restart, .shutDown, .system(1)])
    func theSystemsQuitsPassStraightThrough(_ reason: QuitReason) {
        let rig = Rig()
        rig.reason = reason
        rig.gate.quit()
        #expect(rig.answers == [.terminateNow])
        #expect(rig.shown == 0 && rig.replies.isEmpty && !rig.gate.isAsking)
    }

    @Test func aQuitBeforeTheWindowShowsQuitsAtOnce() {
        let rig = Rig()
        rig.canAsk = false
        rig.gate.quit()
        #expect(rig.answers == [.terminateNow])
        #expect(rig.shown == 0)
    }

    @Test func quittingWithoutAskingGoesStraightThroughOnceAndOnlyOnce() {
        let rig = Rig()
        rig.gate.quitWithoutAsking()
        #expect(rig.answers == [.terminateNow])
        #expect(rig.shown == 0)
        rig.gate.quit()
        #expect(rig.answers.last == .terminateLater, "the skip does not outlast the quit it was for")
        #expect(rig.shown == 1)
    }

    @Test func chooseWithNoCardChangesNothing() {
        let rig = Rig()
        rig.gate.confirm()
        rig.gate.cancel()
        #expect(rig.replies.isEmpty && rig.hidden == 0, "a stray Escape answers a question nobody asked")
    }

    @Test func afterCancelTheNextQuitAsksAgain() {
        let rig = Rig()
        rig.gate.quit()
        rig.gate.cancel()
        rig.gate.quit()
        #expect(rig.shown == 2)
        #expect(rig.gate.isAsking)
        #expect(rig.answers == [.terminateLater, .terminateLater])
    }

    @Test func eachAnswerIsGivenOnce() {
        let rig = Rig()
        rig.gate.quit()
        rig.gate.confirm()
        rig.gate.confirm()
        rig.gate.cancel()
        #expect(rig.replies == [true])
    }
}

/// The reading the app does, through the manager that holds the event while a handler runs.
@MainActor @Suite(.serialized) struct LiveQuitReasonTests {
    private final class Handler: NSObject {
        var seen: QuitReason?
        @objc func quit(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
            seen = MainActor.assumeIsolated { QuitEnvironment.live.reason() }
        }
    }

    private func dispatch(_ event: NSAppleEventDescriptor) -> QuitReason? {
        let manager = NSAppleEventManager.shared()
        let handler = Handler()
        let (suite, id) = (AEEventClass(kCoreEventClass), AEEventID(kAEQuitApplication))
        manager.setEventHandler(handler, andSelector: #selector(Handler.quit(_:withReplyEvent:)), forEventClass: suite, andEventID: id)
        defer { manager.removeEventHandler(forEventClass: suite, andEventID: id) }
        guard let desc = event.aeDesc else { return nil }
        var reply = AppleEvent()
        defer { AEDisposeDesc(&reply) }
        var refCon = 0
        manager.dispatchRawAppleEvent(desc, withRawReply: &reply, handlerRefCon: &refCon)
        return handler.seen
    }

    @Test func aLogOutEventHandedToTheAppReadsAsALogOut() {
        #expect(dispatch(quitEvent(reason: "rlgo")) == .logOut)
        #expect(dispatch(quitEvent(reason: "shut")) == .shutDown)
        #expect(dispatch(quitEvent(reason: "rest")) == .restart)
    }

    @Test func aQuitEventWithNoReasonReadsAsTheOwners() {
        #expect(dispatch(quitEvent()) == .owner)
    }

    @Test func outsideAnyEventTheReasonIsTheOwners() {
        #expect(QuitEnvironment.live.reason() == .owner)
    }
}
