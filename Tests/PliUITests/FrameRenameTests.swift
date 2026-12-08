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

@MainActor private func editor(_ stage: SidebarStage) -> NSTextField? {
    stage.view.list.subviews.compactMap { $0 as? NSTextField }.first
}

@MainActor private func commit(_ stage: SidebarStage, _ text: String) {
    guard let field = editor(stage) else { return }
    let view = NSTextView()
    view.string = text
    _ = stage.view.list.control(field, textView: view, doCommandBy: #selector(NSResponder.insertNewline(_:)))
}

@MainActor private func escape(_ stage: SidebarStage) {
    guard let field = editor(stage) else { return }
    _ = stage.view.list.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
}

/// SPEC 11.1 and 11.3: a frame renames in place from the Frames view.
@MainActor @Suite struct FrameRenameStartTests {
    @Test func aDoubleClickOnAFrameRowActivatesItAndOpensTheEditorOnIt() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.click(.frame(ids[2]), count: 1)
        #expect(stage.controller.renaming == nil, "a single click only activates")
        #expect(stage.fake.activated == [ids[2]])
        stage.click(.frame(ids[2]), count: 2)
        #expect(stage.fake.activated.first == ids[2] && stage.fake.activated.allSatisfy { $0 == ids[2] }, "the first click of the pair activates")
        #expect(stage.controller.renaming == .frame(ids[2]))
        #expect(stage.view.list.isEditing)
        #expect(editor(stage)?.stringValue == "cache-eviction")
    }

    @Test func aModifiedDoubleClickStartsNothing() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.click(.frame(ids[2]), modifiers: .command, count: 2)
        stage.click(.frame(ids[2]), modifiers: .shift, count: 2)
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
    }

    @Test func aDoubleClickOnAFolderRowDoesNotRenameTheFolderOrAFrame() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id]))
        stage.click(.folder(folder), count: 2)
        #expect(stage.controller.renaming == nil)
    }

    @Test func theRowMenuOffersRenameFrameOnFrameRowsOnly() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = stage.fake.summaries[2].id
        let menu = stage.controller.menu(for: .frame(id))
        #expect(menu.map(\.title) == ["Rename Frame"])
        menu.first?.action()
        #expect(stage.controller.renaming == .frame(id))
        #expect(editor(stage)?.stringValue == "cache-eviction")
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id]))
        #expect(!stage.controller.menu(for: .folder(folder)).map(\.title).contains("Rename Frame"))
    }

    @Test func theMenuItemReachesTheListAsAnItem() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = stage.fake.summaries[1].id
        let event = stage.mouse(.rightMouseDown, at: stage.center(.frame(id)))
        let menu = try #require(stage.view.list.menu(for: event))
        #expect(menu.items.map(\.title).contains("Rename Frame"))
    }

    @Test func theCommandIsInThePaletteWithNoKey() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let command = try #require(stage.registry.command(.renameFrame))
        #expect(command.title == "Rename Frame" && command.shortcut == nil && command.group == .paletteOnly)
        #expect(CommandCatalog.spec(.renameFrame)?.title == "Rename Frame")
        #expect(CommandCatalog.all.filter { $0.id == .renameFrame }.count == 1)
    }

    @Test func theCommandActsOnTheActiveFrame() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        #expect(stage.registry.perform(.renameFrame))
        #expect(stage.controller.renaming == .frame(ids[0]))
        #expect(editor(stage)?.stringValue == "fix-ledger")
    }

    @Test func theCommandActsOnTheFocusedRowWhileTheListHoldsTheKeys() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.hasKeyboardFocus = true
        stage.controller.focus(.frame(ids[2]))
        stage.registry.perform(.renameFrame)
        #expect(stage.controller.renaming == .frame(ids[2]))
    }

    @Test func aFocusedRowThatIsNotAFrameLeavesTheCommandOnTheActiveFrame() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id]))
        stage.controller.hasKeyboardFocus = true
        stage.controller.focus(.folder(folder))
        stage.registry.perform(.renameFrame)
        #expect(stage.controller.renaming == .frame(stage.fake.summaries[0].id))
    }

    @Test func aFocusedRowIsIgnoredOnceTheListLetsGoOfTheKeys() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.focus(.frame(ids[2]))
        stage.registry.perform(.renameFrame)
        #expect(stage.controller.renaming == .frame(ids[0]), "focus without the keys is a leftover, so the active frame is meant")
    }

    @Test func theCommandIsDisabledWithoutAFrameAndWhileTheSidebarIsHidden() {
        let empty = SidebarStage([])
        defer { empty.close() }
        #expect(!empty.registry.isEnabled(.renameFrame) && !empty.registry.perform(.renameFrame))
        let stage = SidebarStage(frames())
        defer { stage.close() }
        #expect(stage.registry.isEnabled(.renameFrame))
        stage.fake.sidebarHidden = true
        #expect(!stage.registry.isEnabled(.renameFrame))
        stage.controller.beginRename(frame: stage.fake.summaries[0].id)
        #expect(stage.controller.renaming == nil, "a hidden list starts nothing")
    }

    @Test func nothingHoldsAKeyForIt() {
        for spec in CommandCatalog.all where spec.id == .renameFrame { #expect(spec.shortcut == nil && spec.aliases.isEmpty) }
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.hasKeyboardFocus = true
        stage.controller.focus(.frame(ids[1]))
        stage.press(.return)
        #expect(stage.controller.renaming == nil, "Return still opens a row, and opening a frame renames nothing")
        #expect(stage.fake.activated.last == ids[1])
        for key in ["r", "f2"] { stage.view.list.keyDown(with: stage.key(key, code: key == "r" ? 15 : 120)) }
        #expect(stage.controller.renaming == nil)
    }
}

/// SPEC 11.1: the editor, and what Return, Escape and a click away do.
@MainActor @Suite struct FrameRenameEditorTests {
    private func begin(_ stage: SidebarStage, row: Int = 2) -> SessionID {
        let id = stage.fake.summaries[row].id
        stage.controller.beginRename(frame: id)
        return id
    }

    @Test func theEditorSitsOverLineOnesNameAndLeavesTheMarkTheNumberAndLineTwo() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = begin(stage)
        let field = try #require(editor(stage))
        let row = try #require(stage.controller.rect(of: .frame(id)))
        let sidebar = Metrics.Sidebar.self
        let top = row.minY - stage.controller.scroll - stage.controller.clip.minY
        let inset = sidebar.padding - sidebar.rowInset
        let nameX = row.minX + inset + Metrics.Mark.diameter + sidebar.markGap
        #expect(abs(field.frame.midY - (top + sidebar.firstLine)) < 0.5, "centered on line one")
        #expect(field.frame.height == sidebar.editorHeight)
        #expect(abs((field.frame.minX + sidebar.editorTextInset) - nameX) < 0.5, "its text starts where the name did")
        let number = SidebarText.width("3", font: Fonts.data)
        #expect(field.frame.maxX <= row.maxX - inset - number, "it stops short of the number")
        #expect(field.frame.minX > row.minX + inset + Metrics.Mark.diameter, "it starts after the mark")
        #expect(field.frame.maxY <= top + sidebar.secondLine, "it ends above line two's center")
    }

    @Test func theEditorHoldsTheNameInPlisFaceAndColorsInBothPalettes() throws {
        for palette in Appearance.allCases {
            let stage = SidebarStage(frames())
            defer { stage.close() }
            stage.view.palette = palette
            _ = begin(stage)
            let field = try #require(editor(stage))
            #expect(field.font == Fonts.name)
            #expect(field.textColor == palette.tokens.nsColor(.text))
            #expect(field.layer?.backgroundColor == palette.tokens[.surfaceRaised] && field.layer?.cornerRadius == Metrics.Sidebar.editorRadius)
            #expect(field.focusRingType == .none)
            #expect(field.stringValue == "cache-eviction")
            #expect(field.currentEditor()?.selectedRange == NSRange(location: 0, length: "cache-eviction".count), "the whole name is selected")
        }
    }

    @Test func theRowDoesNotMoveAndKeepsItsMarkNumberAndSecondLine() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = stage.fake.summaries[2].id
        let rect = stage.controller.rect(of: .frame(id))
        let order = stage.controller.layout.order
        let layer = try #require(stage.rowLayer(.frame(id)))
        #expect(shownTexts(layer).contains("cache-eviction"))
        stage.controller.beginRename(frame: id)
        #expect(stage.controller.rect(of: .frame(id)) == rect)
        #expect(stage.controller.layout.order == order)
        let shown = shownTexts(try #require(stage.rowLayer(.frame(id))))
        #expect(!shown.contains("cache-eviction"), "the editor stands where the name was drawn")
        #expect(shown.contains("3") && shown.contains("harbor \u{B7} idle"), "the number and line two stay")
        #expect((layer.sublayers ?? []).contains { $0 is MarkLayer && !$0.isHidden }, "the mark stays")
    }

    @Test func returnCommitsAndTheNameShowsInTheRowAndTheLabels() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = begin(stage)
        commit(stage, "  pricing work \n")
        #expect(stage.fake.renames.map(\.name) == ["pricing work"])
        #expect(stage.fake.renames.first?.id == id)
        #expect(stage.controller.renaming == nil && editor(stage) == nil && !stage.view.list.isEditing)
        let layer = try #require(stage.rowLayer(.frame(id)))
        #expect(shownTexts(layer).contains("pricing work"))
        let spoken = try #require(stage.fake.sessionsModel[id]).spokenName
        #expect(spoken == "Frame 3, pricing work, harbor, idle")
        #expect(stage.view.list.rowView(.frame(id))?.accessibilityLabel() == spoken)
    }

    @Test func aNewlineInsideTheNameIsOneLine() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = begin(stage)
        commit(stage, "pricing\nwork")
        #expect(stage.fake.renames.map(\.name) == ["pricing work"])
    }

    @Test func anEmptyNameAsksTheHostToRestoreTheWorktreesName() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = begin(stage)
        commit(stage, " \n ")
        #expect(stage.fake.renames.map(\.name) == [""])
        #expect(stage.fake.renames.first?.id == id)
    }

    @Test func anUnchangedNameWritesNothing() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = begin(stage)
        commit(stage, " cache-eviction ")
        #expect(stage.fake.renames.isEmpty)
        #expect(stage.controller.renaming == nil)
    }

    @Test func escapeCancelsAndKeepsTheName() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = begin(stage)
        escape(stage)
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
        #expect(stage.fake.renames.isEmpty)
        #expect(stage.fake.summaries[2].worktree == "cache-eviction")
    }

    @Test func clickingAnotherRowCommitsWhatWasTypedAndStillActivatesThatRow() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = begin(stage)
        let field = try #require(editor(stage))
        field.stringValue = "pricing work"
        let other = stage.fake.summaries[1].id
        stage.click(.frame(other))
        #expect(stage.fake.renames.map(\.name) == ["pricing work"])
        #expect(stage.fake.renames.first?.id == id)
        #expect(stage.fake.activated.last == other)
        #expect(stage.controller.renaming == nil && editor(stage) == nil)
    }

    @Test func theFieldEndingByClickingAwayCommitsAsTheFolderEditorDoes() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = begin(stage)
        let field = try #require(editor(stage))
        field.stringValue = "pricing work"
        stage.view.list.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        #expect(stage.fake.renames.map(\.name) == ["pricing work"] && stage.fake.renames.first?.id == id)
    }

    @Test func nothingIsLeftRunningAfterTheEdit() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = begin(stage)
        commit(stage, "pricing work")
        #expect(editor(stage) == nil)
        #expect(!(stage.window.firstResponder is NSTextView), "no field editor holds the window")
        func animations(_ layer: CALayer) -> Int {
            (layer.animationKeys()?.count ?? 0) + (layer.sublayers ?? []).reduce(0) { $0 + animations($1) }
        }
        #expect(animations(stage.view.listLayer) == 0)
    }
}

/// SPEC 11.1: what ends an edit without a commit.
@MainActor @Suite struct FrameRenameCancelTests {
    private func editing(_ stage: SidebarStage) -> SessionID {
        let id = stage.fake.summaries[2].id
        stage.controller.beginRename(frame: id)
        #expect(stage.view.list.isEditing)
        return id
    }

    @Test func closingThatFrameCancelsTheEdit() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = editing(stage)
        stage.fake.set(stage.fake.summaries.filter { $0.id != id })
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
        #expect(stage.fake.renames.isEmpty)
    }

    @Test func closingAnotherFrameLeavesTheEditOpen() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = editing(stage)
        let other = stage.fake.summaries[4].id
        stage.fake.set(stage.fake.summaries.filter { $0.id != other })
        #expect(stage.controller.renaming == .frame(id) && stage.view.list.isEditing)
    }

    @Test func switchingRoomsCancelsTheEdit() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = editing(stage)
        stage.controller.setChoice(.work)
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
        #expect(stage.fake.renames.isEmpty)
    }

    @Test func hidingTheSidebarCancelsTheEdit() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = editing(stage)
        stage.view.dismiss()
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
        #expect(stage.fake.renames.isEmpty)
    }

    @Test(arguments: [CommandID.toggleSidebar, .settings, .commandPalette, .quit, .quitAndEndSessions, .switchSidebarView, .selectRoom(2)])
    func aCommandThatPutsSomethingOverTheSidebarCancelsTheEdit(_ command: CommandID) {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.registry.register(Command(command, title: command.rawValue, group: .paletteOnly) {})
        _ = editing(stage)
        #expect(stage.registry.perform(command))
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing, "\(command.rawValue)")
        #expect(stage.fake.renames.isEmpty, "a cancel keeps what was typed out of the name")
    }

    @Test func aCancelledEditNeverCommitsWhenTheFieldEnds() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = editing(stage)
        let field = try #require(editor(stage))
        field.stringValue = "typed but cancelled"
        stage.controller.cancelRename()
        stage.view.list.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        #expect(stage.fake.renames.isEmpty)
    }

    @Test func anotherRenameReplacesTheEditorWithoutWritingTheFirst() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        _ = editing(stage)
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id]))
        stage.controller.beginRename(folder)
        #expect(stage.controller.renaming == .folder(folder))
        #expect(editor(stage)?.stringValue == "Pricing launch")
        #expect(stage.fake.renames.isEmpty)
    }
}

/// SPEC 11.1: while the field is up, keys go to it and nowhere else.
@MainActor @Suite struct FrameRenameKeysTests {
    private func typed(_ stage: CanvasStage, _ text: String) throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: stage.window.windowNumber, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 38))
        stage.window.firstResponder?.keyDown(with: event)
    }

    @Test func theFieldHoldsTheKeysThroughARelayoutAndTypingNeverReachesTheFrame() async throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: nil)
        let controller = try #require(stage.canvas.sidebar.controller)
        let id = stage.fakes[0].session
        controller.beginRename(frame: id)
        let list = stage.canvas.sidebar.list
        let field = try #require(list.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(stage.window.firstResponder === field.currentEditor())
        stage.canvas.relayout()
        stage.canvas.focusActiveLeaf()
        #expect(stage.window.firstResponder === field.currentEditor(), "a relayout leaves the field its keys")
        try typed(stage, "j")
        try typed(stage, "k")
        #expect(field.currentEditor()?.string.contains("jk") == true, "the field took what was typed")
        for fake in stage.fakes {
            #expect(!fake.log.contains { if case .key = $0 { true } else { false } }, "no key reached a frame")
            #expect(!fake.log.contains { if case .input = $0 { true } else { false } })
        }
        #expect(controller.focused == .frame(id), "the list's own keys did not move focus")
    }

    @Test func anActivationThatDoesNotComeThroughACommandLeavesTheFieldOnItsRow() throws {
        let stage = try CanvasStage(leaves: 3)
        defer { stage.close() }
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: nil)
        let controller = try #require(stage.canvas.sidebar.controller)
        let id = stage.fakes[2].session
        controller.beginRename(frame: id)
        let field = try #require(stage.canvas.sidebar.list.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(stage.manager.activate(number: 2))
        #expect(controller.renaming == .frame(id) && stage.window.firstResponder === field.currentEditor())
        #expect(field.frame == SidebarListView.editorFrame(.frame(id), in: controller), "the field follows its row")
    }

    @Test func theListsOwnKeysDoNothingWhileTheFieldIsUp() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.beginRename(frame: ids[2])
        let focused = stage.controller.focused
        for key in [SidebarKeyCode.down, .up, .return, .delete, .character("j"), .character("p")] { stage.press(key) }
        #expect(stage.controller.focused == focused)
        #expect(stage.fake.activated.isEmpty && stage.fake.folderInputs.isEmpty && stage.controller.renaming == .frame(ids[2]))
        #expect(stage.controller.handle(.escape) && stage.controller.renaming == nil, "Escape is the one key the list answers, and it cancels")
    }

    @Test func aFrameWithAnEditorOpenStaysWhereItIsWhileOutputKeepsFlowing() throws {
        let stage = try CanvasStage(leaves: 2)
        defer { stage.close() }
        stage.canvas.sidebar.connect(host: stage.manager, lifts: stage.canvas, commands: nil)
        let controller = try #require(stage.canvas.sidebar.controller)
        let id = stage.fakes[1].session
        controller.beginRename(frame: id)
        let frames = stage.canvas.leafViews.mapValues(\.frame)
        stage.canvas.sessionDidChange(id)
        stage.canvas.mirrorDidUpdate(id)
        #expect(stage.canvas.leafViews.mapValues(\.frame) == frames)
        #expect(controller.renaming == .frame(id))
    }
}

/// The review's four findings, each with a test that failed on the first build of the branch.
@MainActor @Suite struct FrameRenameReviewTests {
    private func many(_ count: Int = 30) -> [SessionSummary] {
        (1...count).map { summary($0, repository: "atlas", worktree: "frame-\($0)", mark: .ring) }
    }

    private func typing(_ text: String, in stage: SidebarStage) throws {
        let field = try #require(editor(stage))
        field.currentEditor()?.string = text
    }

    @Test(arguments: [CGFloat(175), CGFloat(400)])
    func aScrollKeepsTheEditOpenMovesTheFieldWithItsRowAndClipsItToTheList(_ offset: CGFloat) throws {
        let stage = SidebarStage(many())
        defer { stage.close() }
        let id = stage.fake.summaries[1].id
        stage.controller.beginRename(frame: id)
        let field = try #require(editor(stage))
        let before = field.frame
        stage.controller.scroll(by: offset)
        #expect(abs(stage.controller.scroll - offset) < 0.001)
        #expect(stage.controller.renaming == .frame(id) && stage.view.list.isEditing, "the edit stays open")
        #expect(editor(stage) === field)
        #expect(field.frame == SidebarListView.editorFrame(.frame(id), in: stage.controller), "the field follows its row")
        #expect(abs((before.minY - field.frame.minY) - offset) < 0.5, "it moved by what the list moved")
        if offset == 175 { #expect(field.frame.minY < 0, "it lies above the list's own top, where the clip is what keeps it from painting") }
        #expect(stage.view.list.clipsToBounds, "what lies outside the list's visible area does not paint")
        #expect(stage.window.firstResponder === field.currentEditor(), "it keeps the keys")
    }

    @Test func aFolderFieldMovesAndClipsTheSame() throws {
        let stage = SidebarStage(many())
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id]))
        stage.controller.beginRename(folder)
        let field = try #require(editor(stage))
        let before = field.frame
        stage.controller.scroll(by: 175)
        #expect(stage.controller.renaming == .folder(folder) && editor(stage) === field)
        #expect(field.frame == SidebarListView.editorFrame(.folder(folder), in: stage.controller))
        #expect(abs((before.minY - field.frame.minY) - 175) < 0.5)
        #expect(stage.view.list.clipsToBounds)
    }

    @Test func startingAnotherRenameCommitsWhatWasTypedInTheOpenOne() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.beginRename(frame: ids[2])
        try typing("typed in A", in: stage)
        stage.controller.menu(for: .frame(ids[1])).first?.action()
        #expect(stage.fake.renames.map(\.name) == ["typed in A"] && stage.fake.renames.first?.id == ids[2])
        #expect(stage.controller.renaming == .frame(ids[1]))
        #expect(editor(stage)?.stringValue == "pricing-v2", "the new field opens on its own row's name")
    }

    @Test func startingAFolderRenameCommitsAFrameEditAndTheOtherWayRound() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [ids[1]]))
        stage.controller.beginRename(frame: ids[2])
        try typing("typed in A", in: stage)
        stage.controller.beginRename(folder)
        #expect(stage.fake.renames.map(\.name) == ["typed in A"])
        try typing("Launch", in: stage)
        stage.controller.beginRename(frame: ids[3])
        #expect(stage.fake.folders[id: folder]?.name == "Launch")
        #expect(stage.controller.renaming == .frame(ids[3]))
    }

    @Test func aThirdClickDoesNotReopenTheFieldAfterTheCommit() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = stage.fake.summaries[2].id
        stage.click(.frame(id), count: 2)
        #expect(stage.controller.renaming == .frame(id))
        commit(stage, "pricing work")
        stage.click(.frame(id), count: 3)
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
        stage.click(.frame(id), count: 4)
        #expect(stage.controller.renaming == nil)
    }

    @Test(arguments: [CommandID.selectFrame(1), .selectFrame(9), .nextWaitingFrame, .previousFrame])
    func aCommandThatChangesTheActiveFrameCommitsTheEditThenActs(_ command: CommandID) throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        var writtenWhenItRan: [String]?
        stage.registry.register(Command(command, title: command.rawValue, group: .paletteOnly) {
            writtenWhenItRan = stage.fake.renames.map(\.name)
        })
        let id = stage.fake.summaries[2].id
        stage.controller.beginRename(frame: id)
        try typing("pricing work", in: stage)
        #expect(stage.registry.perform(command))
        #expect(stage.fake.renames.map(\.name) == ["pricing work"] && stage.fake.renames.first?.id == id, "\(command.rawValue)")
        #expect(writtenWhenItRan == ["pricing work"], "the name is written before the frame changes")
        #expect(stage.controller.renaming == nil && !stage.view.list.isEditing)
    }

    @Test func aCommandThatCannotRunLeavesTheEditOpen() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.registry.register(Command(.selectFrame(9), title: "Frame 9", group: .paletteOnly, isEnabled: { false }) {})
        stage.controller.beginRename(frame: stage.fake.summaries[2].id)
        try typing("pricing work", in: stage)
        #expect(!stage.registry.perform(.selectFrame(9)))
        #expect(stage.controller.renaming != nil && stage.fake.renames.isEmpty)
    }
}

@MainActor @Suite struct FrameRenameHostTests {
    @Test func theSessionManagerIsTheHostAndHonorsTheCall() throws {
        let harness = try Harness()
        let id = SessionID()
        try harness.store.save(AppState(canvas: [id], sessions: [
            SessionRecord(id: id, kind: .shell, worktree: "/work/atlas/fix", repository: "/work/atlas", name: "fix", created: Timestamp(milliseconds: 1))
        ]))
        harness.manager.start()
        let host: any SidebarHost = harness.manager
        host.renameFrame(id, to: "pricing work")
        #expect(harness.manager.record(for: id)?.name == "pricing work")
    }
}
