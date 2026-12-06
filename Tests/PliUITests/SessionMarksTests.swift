import AppKit
import PliDesign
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

@MainActor @Suite struct SessionMarksTests {
    @Test func aLayerStartsInItsSessionsStateAndFollowsEveryChange() {
        let model = SessionsModel(), appearance = AppearanceModel.still()
        let id = SessionID()
        model.publish([summary(id, 1, .filledDot)], folders: Folders())
        let marks = SessionMarks(model: model, appearance: appearance, animates: { false })
        let layer = marks.layer(for: id)
        #expect(layer.mark == .filledDot)
        model.publish([summary(id, 1, .ring)], folders: Folders())
        #expect(layer.mark == .ring)
        model.publish([summary(id, 1, .dash)], folders: Folders())
        #expect(layer.mark == .dash)
    }

    @Test func theStripAndTheRowOfOneSessionShowOneState() {
        let model = SessionsModel(), appearance = AppearanceModel.still()
        let id = SessionID(), other = SessionID()
        model.publish([summary(id, 1, .smallDimDot), summary(other, 2, .smallDimDot)], folders: Folders())
        let marks = SessionMarks(model: model, appearance: appearance, animates: { false })
        let strip = marks.layer(for: id), row = marks.layer(for: id), unrelated = marks.layer(for: other)
        model.publish([summary(id, 1, .ring), summary(other, 2, .smallDimDot)], folders: Folders())
        #expect(strip.mark == .ring && row.mark == .ring)
        #expect(unrelated.mark == .smallDimDot)
    }

    @Test func aChangeRunsTheMarkTransitionOnlyWhenMotionIsAllowed() throws {
        let id = SessionID()
        for allowed in [true, false] {
            let model = SessionsModel()
            model.publish([summary(id, 1, .smallDimDot)], folders: Folders())
            let marks = SessionMarks(model: model, appearance: .still(), animates: { allowed })
            let layer = marks.layer(for: id)
            model.publish([summary(id, 1, .filledDot)], folders: Folders())
            #expect((layer.shape.animationKeys() ?? []).isEmpty == !allowed)
            if allowed {
                let animation = try #require(layer.shape.animation(forKey: "pli.mark.path") as? CABasicAnimation)
                #expect(animation.duration == Motion.markDuration)
            }
        }
    }

    @Test func aPaletteChangeRecolorsEveryLayerAtOnce() {
        let model = SessionsModel(), system = StubSystemAppearance(.graphite)
        let appearance = AppearanceModel(system: system)
        let id = SessionID()
        model.publish([summary(id, 1, .filledDot)], folders: Folders())
        let marks = SessionMarks(model: model, appearance: appearance, animates: { false })
        let layer = marks.layer(for: id)
        #expect(layer.shape.fillColor == Appearance.graphite.tokens[.text])
        appearance.show(.day)
        #expect(layer.shape.fillColor == Appearance.day.tokens[.text])
        #expect(layer.shape.animationKeys() == nil)
    }

    @Test func aLayerThatGoesAwayLeavesNothingBehind() {
        let model = SessionsModel()
        let id = SessionID()
        model.publish([summary(id, 1, .filledDot)], folders: Folders())
        let marks = SessionMarks(model: model, appearance: .still(), animates: { false })
        weak var weakLayer: MarkLayer?
        autoreleasepool { weakLayer = marks.layer(for: id) }
        CATransaction.flush()
        #expect(weakLayer == nil, "the binder never owns a layer")
        model.publish([summary(id, 1, .ring)], folders: Folders())
        #expect(marks.count == 0)
    }

    @Test func aSessionThatLeavesTheModelKeepsItsLastMark() {
        let model = SessionsModel()
        let id = SessionID()
        model.publish([summary(id, 1, .ring)], folders: Folders())
        let marks = SessionMarks(model: model, appearance: .still(), animates: { false })
        let layer = marks.layer(for: id)
        model.publish([], folders: Folders())
        #expect(layer.mark == .ring)
    }

    /// The whole path: a helper's report reaches the manager, which publishes through the model to the layer.
    @Test func aHelpersAgentStateReachesTheLayer() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, kind: .claude(session: UUID()), worktree: "/tmp")
        let record = SessionRecord(
            id: fake.session, kind: .claude(session: UUID()), worktree: "/tmp", repository: "/tmp", name: "w", created: .now())
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record]))
        harness.manager.start()
        let marks = SessionMarks(model: harness.manager.sessionsModel, appearance: .still(), animates: { false })
        let layer = marks.layer(for: fake.session)
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        fake.push(agent: .working)
        #expect(await eventually { layer.mark == .filledDot })
        fake.push(agent: .blocked(.unspecified))
        #expect(await eventually { layer.mark == .ring })
        fake.push(agent: .idle)
        #expect(await eventually { layer.mark == .smallDimDot })
    }
}
