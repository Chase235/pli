import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor
private func summary(_ id: SessionID, _ number: Int, _ mark: Mark) -> SessionSummary {
    SessionSummary(
        id: id, number: number, repository: "atlas", worktree: "w\(number)", isOnCanvas: true, isActive: number == 1, mark: mark,
        folder: nil)
}

@MainActor @Suite struct AttentionBellTests {
    private final class Dock {
        var active = false
        var bounces = 0
    }

    private func bell(_ model: SessionsModel, _ dock: Dock) -> AttentionBell {
        AttentionBell(model: model, isAppActive: { dock.active }, bounce: { dock.bounces += 1 })
    }

    @Test func aSessionThatStartsWaitingWhilePliIsInTheBackgroundBouncesTheDockOnce() {
        let model = SessionsModel(), dock = Dock()
        let one = SessionID(), two = SessionID()
        model.publish([summary(one, 1, .filledDot), summary(two, 2, .smallDimDot)], folders: Folders())
        let bell = bell(model, dock)
        model.publish([summary(one, 1, .ring), summary(two, 2, .smallDimDot)], folders: Folders())
        #expect(dock.bounces == 1)
        withExtendedLifetime(bell) {}
    }

    @Test func severalSessionsWaitingAtOnceStillBounceOnce() {
        let model = SessionsModel(), dock = Dock()
        let one = SessionID(), two = SessionID()
        model.publish([summary(one, 1, .filledDot), summary(two, 2, .filledDot)], folders: Folders())
        let bell = bell(model, dock)
        model.publish([summary(one, 1, .ring), summary(two, 2, .ring)], folders: Folders())
        #expect(dock.bounces == 1)
        withExtendedLifetime(bell) {}
    }

    @Test func nothingBouncesWhilePliIsActive() {
        let model = SessionsModel(), dock = Dock()
        let one = SessionID()
        dock.active = true
        model.publish([summary(one, 1, .filledDot)], folders: Folders())
        let bell = bell(model, dock)
        model.publish([summary(one, 1, .ring)], folders: Folders())
        #expect(dock.bounces == 0)
        withExtendedLifetime(bell) {}
    }

    @Test func aSessionAlreadyWaitingAtLaunchIsNotNews() {
        let model = SessionsModel(), dock = Dock()
        let one = SessionID()
        model.publish([summary(one, 1, .ring)], folders: Folders())
        let bell = bell(model, dock)
        model.publish([summary(one, 1, .ring), summary(SessionID(), 2, .smallDimDot)], folders: Folders())
        #expect(dock.bounces == 0)
        withExtendedLifetime(bell) {}
    }

    @Test func aWaitIsOneBounceNoMatterHowOftenTheSessionChangesAfterward() {
        let model = SessionsModel(), dock = Dock()
        let one = SessionID(), two = SessionID()
        model.publish([summary(one, 1, .filledDot), summary(two, 2, .smallDimDot)], folders: Folders())
        let bell = bell(model, dock)
        model.publish([summary(one, 1, .ring), summary(two, 2, .smallDimDot)], folders: Folders())
        model.publish([summary(two, 1, .smallDimDot), summary(one, 2, .ring)], folders: Folders())
        model.publish([summary(two, 1, .filledDot), summary(one, 2, .ring)], folders: Folders())
        #expect(dock.bounces == 1)
        withExtendedLifetime(bell) {}
    }

    @Test func aSessionThatStopsWaitingAndWaitsAgainBouncesAgain() {
        let model = SessionsModel(), dock = Dock()
        let one = SessionID()
        model.publish([summary(one, 1, .filledDot)], folders: Folders())
        let bell = bell(model, dock)
        for mark in [Mark.ring, .filledDot, .ring] { model.publish([summary(one, 1, mark)], folders: Folders()) }
        #expect(dock.bounces == 2)
        withExtendedLifetime(bell) {}
    }

    @Test func aSessionThatArrivesIsNeverAWait() {
        let model = SessionsModel(), dock = Dock()
        model.publish([summary(SessionID(), 1, .smallDimDot)], folders: Folders())
        let bell = bell(model, dock)
        model.publish([summary(SessionID(), 1, .ring)], folders: Folders())
        #expect(dock.bounces == 0)
        withExtendedLifetime(bell) {}
    }
}
