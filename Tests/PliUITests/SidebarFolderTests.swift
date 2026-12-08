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

@MainActor private func foldered() -> (SidebarStage, FolderID) {
    let stage = SidebarStage(frames())
    let folder = FolderID()
    stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id, stage.fake.summaries[2].id]))
    return (stage, folder)
}

@MainActor @Suite struct SidebarFolderCommandTests {
    @Test func newFolderHoldsTheActiveFrameAndOpensForRenaming() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        #expect(stage.registry.isEnabled(.newFolder))
        #expect(stage.registry.perform(.newFolder))
        let folder = stage.fake.folders[0]
        #expect(folder.name == "New Folder")
        #expect(folder.members == [stage.fake.summaries[0].id], "with nothing selected it holds the active frame")
        #expect(stage.controller.renaming == .folder(folder.id))
        #expect(stage.controller.focused == .folder(folder.id))
        #expect(stage.view.list.isEditing, "the name is an editor over the row")
    }

    @Test func newFolderHoldsTheSelectedRowsInsteadAndNamesItselfFree() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.commitRename("")
        stage.registry.perform(.newFolder)
        stage.controller.cancelRename()
        stage.click(.frame(ids[2]), modifiers: .command)
        stage.click(.frame(ids[3]), modifiers: .command)
        stage.registry.perform(.newFolder)
        #expect(stage.fake.folders.map(\.name) == ["New Folder", "New Folder 2"])
        #expect(Set(stage.fake.folders[1].members) == [ids[2], ids[3]])
        #expect(stage.controller.selection.isEmpty)
    }

    @Test func newFolderIsDisabledWithNoFrame() {
        let stage = SidebarStage([])
        defer { stage.close() }
        #expect(!stage.registry.isEnabled(.newFolder))
        #expect(!stage.registry.perform(.newFolder))
        #expect(stage.fake.folders.isEmpty)
    }

    @Test func newFolderIsOnCommandShiftN() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let command = stage.registry.command(.newFolder)
        #expect(command?.shortcut == KeyEquivalent("N", [.command, .shift]))
        #expect(command?.group == .folders)
    }

    @Test func renamingKeepsATrimmedNameAndAnEmptyNameKeepsTheOld() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.folder(folder))
        #expect(stage.registry.perform(.renameFolder))
        #expect(stage.controller.renaming == .folder(folder))
        stage.controller.commitRename("  Pricing push  ")
        #expect(stage.fake.folders[id: folder]?.name == "Pricing push")
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
        stage.controller.beginRename(folder)
        stage.controller.commitRename("   ")
        #expect(stage.fake.folders[id: folder]?.name == "Pricing push")
        stage.controller.beginRename(folder)
        stage.controller.cancelRename()
        #expect(stage.fake.folders[id: folder]?.name == "Pricing push")
        #expect(stage.controller.renaming == nil)
    }

    @Test func theEditorSitsOverTheNameInPlisFaceAndColors() throws {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.beginRename(folder)
        let editor = try #require(stage.view.list.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(editor.stringValue == "Pricing launch")
        #expect(editor.font == Fonts.name)
        #expect(editor.focusRingType == .none)
        #expect(editor.textColor == AppearanceTokens.graphite.nsColor(.text))
        let row = stage.controller.rect(of: .folder(folder))!
        let local = stage.view.list.convert(editor.frame, to: stage.view)
        #expect(abs(local.midY - row.midY) < 1)
    }

    @Test func moveToFolderMovesTheFocusedFrameToTheChosenFolder() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let loose = stage.fake.summaries[0].id
        #expect(!stage.registry.isEnabled(.moveToFolder), "no frame is chosen yet")
        stage.controller.focus(.frame(loose))
        #expect(stage.registry.isEnabled(.moveToFolder))
        var offered: [String] = []
        stage.controller.chooseFolder = { choices, done in
            offered = choices.map(\.name)
            done(folder)
        }
        stage.registry.perform(.moveToFolder)
        #expect(offered == ["Pricing launch"])
        #expect(stage.fake.folders[id: folder]?.members.contains(loose) == true)
    }

    @Test func moveToFolderMovesEverySelectedFrame() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.click(.frame(ids[0]), modifiers: .command)
        stage.click(.frame(ids[3]), modifiers: .command)
        stage.controller.chooseFolder = { _, done in done(folder) }
        stage.registry.perform(.moveToFolder)
        #expect(Set(stage.fake.folders[id: folder]?.members ?? []) == [ids[0], ids[1], ids[2], ids[3]])
    }

    @Test func moveToFolderIsDisabledWithNoFolder() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.controller.focus(.frame(stage.fake.summaries[0].id))
        #expect(!stage.registry.isEnabled(.moveToFolder))
    }

    @Test func aCancelledChoiceMovesNothing() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.frame(stage.fake.summaries[0].id))
        let before = stage.fake.folders[id: folder]
        stage.controller.chooseFolder = { _, done in done(nil) }
        stage.registry.perform(.moveToFolder)
        #expect(stage.fake.folders[id: folder] == before)
    }

    @Test func ungroupKeepsTheFramesAndDropsTheFolder() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.folder(folder))
        #expect(stage.registry.perform(.ungroupFolder))
        #expect(stage.fake.folders.isEmpty)
        #expect(stage.controller.listRows.count == 5, "every frame stays, loose")
    }

    @Test func folderCommandsActOnTheFolderOfTheFocusedFrame() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.frame(stage.fake.summaries[1].id))
        #expect(stage.controller.subjectFolder == folder)
        stage.controller.focus(.frame(stage.fake.summaries[0].id))
        #expect(stage.controller.subjectFolder == nil)
        #expect(!stage.registry.isEnabled(.ungroupFolder))
    }

    @Test func theMenuForAFolderRowRenamesAndUngroups() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let titles = stage.controller.menu(for: .folder(folder)).map(\.title)
        #expect(titles == ["Rename Folder", "Ungroup"])
        let frame = stage.controller.menu(for: .frame(stage.fake.summaries[1].id)).map(\.title)
        #expect(frame == ["Rename Frame", "Move to Folder", "Remove from Folder"])
    }

    @Test func theSidebarsOwnCommandsTakeTheirPlaceInTheMenu() {
        let registry = CommandRegistry()
        for (id, title) in [(CommandID.newFolder, "New Folder"), (.pinWorktree, "Pin Worktree"), (.switchSidebarView, "Switch Sidebar View"), (.focusSidebar, "Focus Sidebar")] {
            registry.register(Command(id, title: title, group: .paletteOnly, isEnabled: { false }, action: {}))
        }
        registry.register(Command(.newFrame, title: "New Frame", group: .newFrames, action: {}))
        let order = registry.commands.map(\.id)
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.view.connect(host: stage.host, lifts: stage.lifts, commands: registry)
        #expect(Array(registry.commands.map(\.id).prefix(order.count)) == order, "a command keeps its place when its owner arrives")
        #expect(registry.isEnabled(.newFolder) && registry.isEnabled(.focusSidebar) && registry.isEnabled(.switchSidebarView))
        #expect(registry.command(.moveToFolder) != nil && registry.command(.renameFolder) != nil && registry.command(.ungroupFolder) != nil)
    }

    @Test func switchRoomFlipsBetweenWorkAndPersonal() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let command = stage.registry.command(.switchSidebarView)
        #expect(command?.shortcut == KeyEquivalent("L", [.command, .shift]))
        #expect(command?.title == "Switch Room")
        stage.registry.perform(.switchSidebarView)
        #expect(stage.fake.room == .work)
        stage.registry.perform(.switchSidebarView)
        #expect(stage.fake.room == .personal)
    }

    @Test func focusSidebarGivesTheListKeys() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        #expect(stage.registry.command(.focusSidebar)?.shortcut == KeyEquivalent("l"))
        stage.registry.perform(.focusSidebar)
        #expect(stage.window.firstResponder === stage.view.list)
        #expect(stage.controller.hasKeyboardFocus && stage.controller.focused != nil)
    }

    @Test func pinWorktreePinsTheActiveFramesWorktreeAndUnpinsIt() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let active = stage.fake.summaries[0].id
        #expect(!stage.registry.isEnabled(.pinWorktree), "a frame that reports no worktree pins nothing")
        stage.fake.places[active] = SessionPlace(worktree: "/src/atlas", repository: "/src/atlas")
        #expect(stage.registry.isEnabled(.pinWorktree))
        stage.registry.perform(.pinWorktree)
        #expect(stage.fake.favorites.count == 1)
        stage.registry.perform(.pinWorktree)
        #expect(stage.fake.favorites.isEmpty)
    }
}

@MainActor @Suite struct SidebarCollapseTests {
    @Test func aCollapsedFolderStaysCollapsedAfterARelaunch() throws {
        let harness = try Harness()
        let a = SessionID(), b = SessionID()
        let folder = FolderID()
        var folders = Folders()
        folders.apply(.create(folder, name: "Pricing launch", holding: [a, b]))
        func record(_ id: SessionID) -> SessionRecord {
            SessionRecord(
                id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "work", created: Timestamp(milliseconds: 1))
        }
        try harness.store.save(AppState(sessions: [record(a), record(b)], folders: folders))
        harness.manager.start()
        let stage = SidebarStage(host: harness.manager)
        defer { stage.close() }
        #expect(stage.controller.listRows.count == 3)
        stage.click(.folder(folder))
        #expect(stage.controller.listRows.count == 1)
        harness.manager.flushSave()
        #expect(try harness.store.load().state.folders[id: folder]?.isOpen == false)

        let relaunched = try Harness(test: harness.test)
        relaunched.manager.start()
        let again = SidebarStage(host: relaunched.manager)
        defer { again.close() }
        #expect(again.controller.listRows.map(\.id) == [.folder(folder)], "the folder is collapsed when pli comes back")
        again.click(.folder(folder))
        relaunched.manager.flushSave()
        #expect(try relaunched.store.load().state.folders[id: folder]?.isOpen == true)
    }
}

@MainActor @Suite struct SidebarLiftTests {
    private func members(_ stage: SidebarStage, _ folder: FolderID) -> Set<SessionID> {
        Set(stage.fake.folders[id: folder]?.members ?? [])
    }

    @Test func hoveringAFolderRowLiftsItsFramesFromThePointer() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.pointerEntered(folder)
        #expect(stage.lifts.calls == [.lift(members(stage, folder), .pointer)])
        #expect(stage.controller.hovered == folder)
    }

    @Test func leavingTheRowSettles() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.pointerEntered(folder)
        stage.controller.pointerExited(folder)
        #expect(stage.lifts.calls.last == .settle)
        #expect(stage.lifts.liftedSessions.isEmpty && stage.controller.hovered == nil)
    }

    @Test func anExitFromAFolderThatIsNotHoveredChangesNothing() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let other = FolderID()
        stage.fake.changeFolders(.create(other, name: "Other", holding: [stage.fake.summaries[3].id]))
        stage.controller.pointerEntered(folder)
        stage.controller.pointerEntered(other)
        stage.controller.pointerExited(folder)
        #expect(stage.controller.hovered == other)
        #expect(stage.lifts.liftedSessions == members(stage, other), "the late exit of the old row does not settle the new lift")
    }

    @Test func movingToTheNextFolderLiftsItAtOnce() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let other = FolderID()
        stage.fake.changeFolders(.create(other, name: "Other", holding: [stage.fake.summaries[3].id]))
        stage.controller.pointerEntered(folder)
        stage.controller.pointerEntered(other)
        #expect(stage.lifts.calls.suffix(2) == [.lift(members(stage, folder), .pointer), .lift(members(stage, other), .pointer)])
    }

    @Test func keyboardFocusOnAFolderLiftsWithNoWait() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.folder(folder))
        #expect(stage.lifts.calls.isEmpty, "focus the list does not hold keys yet, so nothing lifts")
        stage.view.focusList()
        stage.controller.focus(.folder(folder))
        #expect(stage.lifts.calls.last == .lift(members(stage, folder), .keyboard))
        stage.controller.focus(.frame(stage.fake.summaries[0].id))
        #expect(stage.lifts.calls.last == .settle, "moving focus off the folder settles it")
    }

    @Test func theListLosingKeysSettlesAKeyboardLift() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.view.focusList()
        stage.controller.focus(.folder(folder))
        #expect(!stage.lifts.liftedSessions.isEmpty)
        stage.view.list.allowsFocus = false
        _ = stage.view.list.resignFirstResponder()
        #expect(stage.lifts.liftedSessions.isEmpty)
    }

    @Test func aCollapsedFolderLiftsItsFramesToo() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.fake.changeFolders(.collapse(folder))
        stage.controller.pointerEntered(folder)
        #expect(stage.lifts.liftedSessions == members(stage, folder), "frames off canvas or hidden in the folder lift all the same")
    }

    @Test func aFolderThatChangesWhileLiftedLiftsWhatItHoldsNow() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.pointerEntered(folder)
        stage.fake.changeFolders(.move(stage.fake.summaries[3].id, to: folder))
        #expect(stage.lifts.liftedSessions == members(stage, folder))
        #expect(stage.lifts.liftedSessions.count == 3)
    }

    @Test func aFolderUngroupedWhileLiftedSettles() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.pointerEntered(folder)
        stage.fake.changeFolders(.ungroup(folder))
        #expect(stage.lifts.liftedSessions.isEmpty)
        #expect(stage.controller.hovered == nil)
    }

    @Test func theWindowResigningKeySettles() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.pointerEntered(folder)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: stage.window)
        #expect(stage.lifts.liftedSessions.isEmpty)
        #expect(stage.controller.hovered == nil)
    }

    @Test func switchingRoomsSettlesTheLift() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.pointerEntered(folder)
        stage.controller.setChoice(.work)
        #expect(stage.lifts.liftedSessions.isEmpty)
    }

    @Test func aFolderRowTracksEntersAndExitsOverItsVisibleRectOnly() throws {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let view = try #require(stage.view.list.rowView(.folder(folder)))
        view.updateTrackingAreas()
        let area = try #require(view.trackingAreas.first)
        #expect(view.trackingAreas.count == 1)
        #expect(area.options.contains(.mouseEnteredAndExited))
        #expect(area.options.contains(.activeInKeyWindow))
        #expect(area.options.contains(.inVisibleRect))
        #expect(!area.options.contains(.mouseMoved), "nothing runs while the pointer moves within a row")
        #expect(!area.options.contains(.activeAlways))
        let frame = try #require(stage.view.list.rowView(.frame(stage.fake.summaries[0].id)))
        frame.updateTrackingAreas()
        #expect(frame.trackingAreas.count == 1, "a frame row tracks the pointer for its hover band (SPEC 11)")
    }

    @Test func anEnterEventOnAFolderRowViewLiftsAndAnExitSettles() throws {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let view = try #require(stage.view.list.rowView(.folder(folder)))
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.enterExitEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil)!
        }
        view.mouseEntered(with: event(.mouseEntered))
        #expect(stage.lifts.liftedSessions == members(stage, folder))
        view.mouseExited(with: event(.mouseExited))
        #expect(stage.lifts.liftedSessions.isEmpty)
    }
}

@MainActor @Suite struct SidebarDragTests {
    private func drag(_ stage: SidebarStage, _ id: SidebarRowID, to point: CGPoint, release: Bool = true) {
        let start = stage.center(id)
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: start))
        stage.view.list.mouseDragged(with: stage.mouse(.leftMouseDragged, at: point))
        if release { stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: point)) }
    }

    @Test func draggingARowOntoAFolderRowMovesItIn() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let moving = stage.fake.summaries[0].id
        drag(stage, .frame(moving), to: stage.center(.folder(folder)))
        #expect(stage.fake.folders[id: folder]?.members.contains(moving) == true)
        #expect(stage.fake.activated.isEmpty, "a drag is not a click")
    }

    @Test func aRowFollowsThePointerAndTheFolderUnderItTakesABand() throws {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let moving = SidebarRowID.frame(stage.fake.summaries[0].id)
        let target = stage.center(.folder(folder))
        drag(stage, moving, to: target, release: false)
        #expect(stage.controller.dragged == [moving])
        #expect(stage.controller.dropTarget == .folder(folder))
        let layer = try #require(stage.rowLayer(moving))
        #expect(layer.transform.m42 == target.y - stage.center(moving).y, "the row rides the pointer")
        #expect(layer.zPosition > 0)
        let band = try #require(stage.rowLayer(.folder(folder)))
        #expect((band.sublayers ?? []).contains { $0.backgroundColor == AppearanceTokens.graphite[.surfaceRaised] && !$0.isHidden })
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: target))
        #expect(layer.transform.m42 == 0 && layer.zPosition == 0, "the row settles back")
        #expect(stage.controller.dragged.isEmpty && stage.controller.dropTarget == nil)
    }

    @Test func aPressThatTravelsLessThanTheThresholdIsAClick() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[2].id)
        let start = stage.center(id)
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: start))
        stage.view.list.mouseDragged(with: stage.mouse(.leftMouseDragged, at: CGPoint(x: start.x + 2, y: start.y + 2)))
        #expect(stage.controller.dragged.isEmpty)
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: start))
        #expect(stage.fake.activated == [stage.fake.summaries[2].id])
    }

    @Test func draggingAMemberOutToTheLooseFramesTakesItOutOfItsFolder() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let member = stage.fake.summaries[1].id
        let loose = stage.fake.summaries[4].id
        drag(stage, .frame(member), to: stage.center(.frame(loose)))
        #expect(stage.fake.folders[id: folder]?.members.contains(member) == false)
    }

    @Test func draggingOntoAMemberOfAnotherFolderJoinsThatFolder() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let other = FolderID()
        stage.fake.changeFolders(.create(other, name: "Other", holding: [stage.fake.summaries[3].id]))
        let member = stage.fake.summaries[1].id
        drag(stage, .frame(member), to: stage.center(.frame(stage.fake.summaries[3].id)))
        #expect(stage.fake.folders[id: other]?.members.contains(member) == true)
        #expect(stage.fake.folders[id: folder]?.members.contains(member) == false)
    }

    @Test func draggingASelectedRowMovesTheWholeSelection() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let a = stage.fake.summaries[0].id, d = stage.fake.summaries[3].id
        stage.click(.frame(a), modifiers: .command)
        stage.click(.frame(d), modifiers: .command)
        drag(stage, .frame(a), to: stage.center(.folder(folder)))
        let held = Set(stage.fake.folders[id: folder]?.members ?? [])
        #expect(held.isSuperset(of: [a, d]))
    }

    @Test func aDropAbovetheListMovesNothing() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let moving = stage.fake.summaries[0].id
        drag(stage, .frame(moving), to: CGPoint(x: 120, y: stage.controller.layout.headerFrame.minY + 2))
        #expect(stage.fake.folders[id: folder]?.members.contains(moving) == false)
    }

    @Test func aFolderRowIsNotDraggable() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        let start = stage.center(.folder(folder))
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: start))
        stage.view.list.mouseDragged(with: stage.mouse(.leftMouseDragged, at: CGPoint(x: start.x, y: start.y + 80)))
        #expect(stage.controller.dragged.isEmpty)
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: CGPoint(x: start.x, y: start.y + 80)))
    }
}
