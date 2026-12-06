import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

@MainActor private func frames() -> [SessionSummary] {
    [
        summary(1, repository: "atlas", worktree: "fix-ledger", mark: .filledDot),
        summary(2, repository: "atlas", worktree: "pricing-v2", mark: .ring),
        summary(3, repository: "harbor", worktree: "cache-eviction", mark: .smallDimDot),
        summary(4, repository: "atlas", worktree: "onboarding", onCanvas: false, mark: .ring),
        summary(5, repository: "harbor", worktree: "lint-pass", onCanvas: false, mark: .dash),
    ]
}

@MainActor private func stage(_ summaries: [SessionSummary] = frames(), size: CGSize = CGSize(width: 260, height: 900)) -> SidebarStage {
    SidebarStage(summaries, favorites: [Favorite(worktree: "/src/atlas", repository: "/src/atlas")], size: size)
}

private func filled(_ layer: SidebarRowLayer?, _ token: ColorToken, in appearance: Appearance = .graphite) -> Bool {
    let tokens = appearance.tokens
    return (layer?.sublayers ?? []).contains { $0.backgroundColor == tokens[token] && !$0.isHidden }
}

/// A fake tracking event, as AppKit sends it to a view with a tracking area.
@MainActor private func event(_ type: NSEvent.EventType, in stage: SidebarStage) -> NSEvent {
    NSEvent.enterExitEvent(
        with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
        eventNumber: 0, trackingNumber: 0, userData: nil)!
}

@MainActor private func enter(_ id: SidebarRowID, _ stage: SidebarStage) {
    stage.view.list.rowView(id)?.mouseEntered(with: event(.mouseEntered, in: stage))
}

@MainActor private func leave(_ id: SidebarRowID, _ stage: SidebarStage) {
    stage.view.list.rowView(id)?.mouseExited(with: event(.mouseExited, in: stage))
}

/// SPEC 11: a hovered row that is not active takes a quieter band than the active row's, and the band cuts in and out.
@MainActor @Suite struct SidebarHoverTests {
    @Test func aHoveredFrameRowTakesTheRowHoverBandAndLeavesItOnExit() {
        let stage = stage()
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        #expect(!filled(stage.rowLayer(id), .rowHover))
        enter(id, stage)
        #expect(stage.controller.hoveredRow == id)
        #expect(filled(stage.rowLayer(id), .rowHover), "the band shows under the pointer")
        #expect(!filled(stage.rowLayer(id), .surfaceRaised), "and is not the active fill")
        leave(id, stage)
        #expect(stage.controller.hoveredRow == nil)
        #expect(!filled(stage.rowLayer(id), .rowHover), "the band goes with the pointer")
    }

    @Test func theBandBelongsToTheOneRowUnderThePointer() {
        let stage = stage()
        defer { stage.close() }
        let ids = stage.fake.summaries.map { SidebarRowID.frame($0.id) }
        enter(ids[1], stage)
        enter(ids[2], stage)
        leave(ids[1], stage)
        #expect(stage.controller.hoveredRow == ids[2], "a late exit from the row it left changes nothing")
        #expect(filled(stage.rowLayer(ids[2]), .rowHover))
        #expect(!filled(stage.rowLayer(ids[1]), .rowHover))
    }

    @Test func hoveringTheActiveRowChangesNothing() throws {
        let stage = stage()
        defer { stage.close() }
        let active = SidebarRowID.frame(stage.fake.summaries[0].id)
        let layer = try #require(stage.rowLayer(active))
        let tokens = stage.controller.palette.tokens
        let before = (layer.sublayers ?? []).map { [$0.isHidden ? 1 : 0] + ($0.backgroundColor.map { $0.components ?? [] } ?? []) }
        let numberBefore = color("1", in: layer)
        enter(active, stage)
        #expect(filled(layer, .surfaceRaised) && !filled(layer, .rowHover), "the active fill stays the active fill")
        let after = (layer.sublayers ?? []).map { [$0.isHidden ? 1 : 0] + ($0.backgroundColor.map { $0.components ?? [] } ?? []) }
        #expect(before == after)
        #expect(color("1", in: layer) == numberBefore && numberBefore == tokens[.accentText])
        #expect(color("atlas \u{B7} working", in: layer) == tokens[.textDim])
    }

    @Test func aHoveredRowsFaintTextStepsUpToTextDimBecauseFaintFailsOnTheBand() throws {
        let stage = stage()
        defer { stage.close() }
        let tokens = stage.controller.palette.tokens
        let offCanvas = SidebarRowID.frame(stage.fake.summaries[3].id)
        let layer = try #require(stage.rowLayer(offCanvas))
        #expect(color("4", in: layer) == tokens[.textFaint])
        #expect(color("onboarding", in: layer) == tokens[.textFaint])
        #expect(color("atlas \u{B7} needs you", in: layer) == tokens[.textFaint])
        enter(offCanvas, stage)
        #expect(color("4", in: layer) == tokens[.textDim])
        #expect(color("onboarding", in: layer) == tokens[.textDim])
        #expect(color("atlas \u{B7} needs you", in: layer) == tokens[.textDim])
        leave(offCanvas, stage)
        #expect(color("4", in: layer) == tokens[.textFaint])
    }

    @Test func aHoveredRowOnCanvasKeepsItsNameInText() throws {
        let stage = stage()
        defer { stage.close() }
        let tokens = stage.controller.palette.tokens
        let id = SidebarRowID.frame(stage.fake.summaries[1].id)
        enter(id, stage)
        #expect(color("pricing-v2", in: try #require(stage.rowLayer(id))) == tokens[.text])
    }

    @Test func theBandIsTheSameShapeAsTheActiveFill() throws {
        let stage = stage()
        defer { stage.close() }
        let active = try #require(stage.rowLayer(.frame(stage.fake.summaries[0].id)))
        let hovered = SidebarRowID.frame(stage.fake.summaries[1].id)
        enter(hovered, stage)
        let layer = try #require(stage.rowLayer(hovered))
        let tokens = stage.controller.palette.tokens
        let band = try #require((layer.sublayers ?? []).first { $0.backgroundColor == tokens[.rowHover] && !$0.isHidden })
        let fill = try #require((active.sublayers ?? []).first { $0.backgroundColor == tokens[.surfaceRaised] && !$0.isHidden })
        #expect(band.cornerRadius == fill.cornerRadius && band.cornerRadius == Metrics.Sidebar.rowRadius)
        #expect(band.frame == fill.frame || band.frame.size == layer.bounds.size)
        let rect = try #require(stage.controller.rect(of: hovered))
        #expect(rect.minX == Metrics.Sidebar.rowInset && rect.width == 260 - 2 * Metrics.Sidebar.rowInset, "8 pt in from the card's sides")
    }

    @Test(arguments: Appearance.allCases)
    func theBandTakesItsColorFromThePalette(appearance: Appearance) {
        let stage = stage()
        defer { stage.close() }
        stage.view.palette = appearance
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        enter(id, stage)
        #expect(filled(stage.rowLayer(id), .rowHover, in: appearance))
        #expect(appearance.tokens[.rowHover] != appearance.tokens[.surfaceRaised])
        #expect(appearance.tokens[.rowHover] != appearance.tokens[.surface])
    }

    @Test func theBandCutsInAndOutWithNoAnimation() throws {
        let stage = stage()
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        let layer = try #require(stage.rowLayer(id))
        func keys() -> [String] { ([layer] + (layer.sublayers ?? [])).flatMap { $0.animationKeys() ?? [] } }
        enter(id, stage)
        leave(id, stage)
        enter(id, stage)
        #expect(keys().isEmpty, "hover never animates")
        #expect(((layer.sublayers ?? []).first { $0.backgroundColor == stage.controller.palette.tokens[.rowHover] })?.actions == nil)
    }

    @Test func theFocusRingIsSeparateFromTheBand() throws {
        let stage = stage()
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        stage.controller.hasKeyboardFocus = true
        stage.controller.focus(id)
        enter(id, stage)
        #expect(filled(stage.rowLayer(id), .rowHover))
        #expect(stage.controller.drawing.showsFocus && stage.controller.drawing.focused == id)
        #expect(stage.controller.hoveredRow == id)
        stage.controller.focus(.frame(stage.fake.summaries[1].id))
        #expect(filled(stage.rowLayer(id), .rowHover), "moving the ring does not move the band")
    }

    // MARK: Every row that answers a click

    @Test func aFavoriteRowTakesTheBand() {
        let stage = stage()
        defer { stage.close() }
        let id = SidebarRowID.favorite("/src/atlas")
        enter(id, stage)
        #expect(filled(stage.rowLayer(id), .rowHover))
        leave(id, stage)
        #expect(!filled(stage.rowLayer(id), .rowHover))
    }

    @Test func aFolderRowKeepsItsOwnBandAndStillLiftsItsFrames() {
        let stage = stage()
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id, stage.fake.summaries[2].id]))
        enter(.folder(folder), stage)
        #expect(stage.controller.hovered == folder)
        #expect(stage.controller.hoveredRow == .folder(folder))
        #expect(filled(stage.rowLayer(.folder(folder)), .surfaceRaised), "a folder's band is the one SPEC 11.2 gives it")
        #expect(stage.lifts.liftedSessions.count == 2)
        leave(.folder(folder), stage)
        #expect(stage.lifts.liftedSessions.isEmpty)
        #expect(stage.controller.hoveredRow == nil && stage.controller.hovered == nil)
    }

    @Test func everyRowThatHoversTracksEntersAndExitsOverItsVisibleRectOnly() throws {
        let stage = stage()
        defer { stage.close() }
        let ids = stage.fake.summaries.map { SidebarRowID.frame($0.id) } + [.favorite("/src/atlas")]
        for id in ids {
            let view = try #require(stage.view.list.rowView(id))
            view.updateTrackingAreas()
            let area = try #require(view.trackingAreas.first)
            #expect(view.trackingAreas.count == 1)
            #expect(area.options.contains(.mouseEnteredAndExited) && area.options.contains(.activeInKeyWindow) && area.options.contains(.inVisibleRect))
            #expect(!area.options.contains(.mouseMoved) && !area.options.contains(.activeAlways), "\(id)")
        }
    }

    @Test func nothingRunsWhileThePointerRestsOrMovesWithinARow() {
        let stage = stage()
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        var changes = 0
        let handler = stage.controller.onChange
        stage.controller.onChange = {
            changes += 1
            handler?()
        }
        enter(id, stage)
        let afterEnter = changes
        enter(id, stage)
        #expect(changes == afterEnter, "an enter for the row already hovered redraws nothing")
        leave(.frame(stage.fake.summaries[1].id), stage)
        #expect(changes == afterEnter, "an exit from a row that is not hovered redraws nothing")
    }

    // MARK: When the hover must go

    @Test func theWindowResigningKeyClearsTheBand() {
        let stage = stage()
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        enter(id, stage)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: stage.window)
        #expect(stage.controller.hoveredRow == nil)
        #expect(!filled(stage.rowLayer(id), .rowHover))
    }

    @Test func aRowThatLeavesTakesItsHoverWithIt() {
        let stage = stage()
        defer { stage.close() }
        let gone = stage.fake.summaries[4]
        enter(.frame(gone.id), stage)
        stage.fake.set(Array(stage.fake.summaries.dropLast()))
        #expect(stage.controller.hoveredRow == nil)
    }

    @Test func switchingRoomsClearsTheBand() {
        let stage = stage()
        defer { stage.close() }
        enter(.frame(stage.fake.summaries[2].id), stage)
        stage.controller.setChoice(.work)
        #expect(stage.controller.hoveredRow == nil)
    }

    @Test func clearingTheHoverSettlesALift() {
        let stage = stage()
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id]))
        enter(.folder(folder), stage)
        #expect(!stage.lifts.liftedSessions.isEmpty)
        stage.controller.clearHover()
        #expect(stage.lifts.liftedSessions.isEmpty && stage.controller.hoveredRow == nil && stage.controller.hovered == nil)
    }

    @Test func aRowThatBecomesActiveUnderThePointerShowsTheActiveFillAtOnce() async throws {
        let rig = try Rig(frames: 3)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let target = SidebarRowID.frame(rig.ids[2])
        enter(target, rig.stage)
        #expect(filled(rig.stage.rowLayer(target), .rowHover))
        rig.stage.click(target)
        #expect(rig.manager.canvas.active == rig.ids[2])
        #expect(filled(rig.stage.rowLayer(target), .surfaceRaised) && !filled(rig.stage.rowLayer(target), .rowHover))
        leave(target, rig.stage)
        #expect(filled(rig.stage.rowLayer(target), .surfaceRaised), "leaving does not clear the active fill")
    }

    @MainActor private final class Rig {
        let harness: Harness
        let fakes: [FakeHelper]
        let stage: SidebarStage
        var ids: [SessionID] { fakes.map(\.session) }
        var manager: SessionManager { harness.manager }

        init(frames count: Int) throws {
            let harness = try Harness()
            let fakes = try (0..<count).map { _ in try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "frame$ ") }
            self.harness = harness
            self.fakes = fakes
            let records = fakes.enumerated().map { index, fake in
                SessionRecord(
                    id: fake.session, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "w\(index + 1)",
                    created: Timestamp(milliseconds: Int64(index + 1)))
            }
            try harness.store.save(AppState(canvas: fakes.map(\.session), sessions: records))
            harness.manager.start()
            stage = SidebarStage(host: harness.manager)
        }

        func settle() async -> Bool {
            await eventually { fakes.allSatisfy { manager.status(for: $0.session) == .live } }
        }
    }
}
