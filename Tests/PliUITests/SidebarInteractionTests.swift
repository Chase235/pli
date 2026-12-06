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

@MainActor private func place(_ name: String, repository: String = "atlas") -> SessionPlace {
    SessionPlace(worktree: "/src/\(repository)/.claude/worktrees/\(name)", repository: "/src/\(repository)")
}

/// A stage with a folder holding frames 2 and 3, made after the stage opens.
@MainActor private func foldered() -> (SidebarStage, FolderID) {
    let stage = SidebarStage(frames())
    let folder = FolderID()
    stage.fake.changeFolders(.create(folder, name: "Pricing launch", holding: [stage.fake.summaries[1].id, stage.fake.summaries[2].id]))
    return (stage, folder)
}

@MainActor @Suite struct SidebarClickTests {
    @Test func aClickOnAFrameRowMakesItActive() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let target = stage.fake.summaries[2].id
        stage.click(.frame(target))
        #expect(stage.fake.activated == [target])
    }

    @Test func aClickOnAFolderRowCollapsesItAndAnotherExpandsIt() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.click(.folder(folder))
        #expect(stage.fake.folderInputs.last == .collapse(folder))
        #expect(stage.controller.listRows.count == 1 + 3, "a collapsed folder hides its two frames")
        stage.click(.folder(folder))
        #expect(stage.fake.folderInputs.last == .expand(folder))
        #expect(stage.controller.listRows.count == 1 + 2 + 3)
    }

    @Test func commandClickSelectsFramesAndShiftClickExtends() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.click(.frame(ids[1]), modifiers: .command)
        stage.click(.frame(ids[3]), modifiers: .command)
        #expect(stage.controller.selection == [.frame(ids[1]), .frame(ids[3])])
        #expect(stage.fake.activated.isEmpty, "selecting activates nothing")
        stage.click(.frame(ids[3]), modifiers: .command)
        #expect(stage.controller.selection == [.frame(ids[1])])
        stage.click(.frame(ids[0]), modifiers: .command)
        stage.click(.frame(ids[3]), modifiers: .shift)
        #expect(stage.controller.selection == Set(ids[0...3].map { SidebarRowID.frame($0) }))
        stage.click(.frame(ids[4]))
        #expect(stage.controller.selection.isEmpty, "a plain click clears it")
        #expect(stage.fake.activated == [ids[4]])
    }

    @Test func aClickAwayFromARowDoesNothing() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let point = CGPoint(x: 120, y: stage.controller.layout.contentBottom + 40)
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: point))
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: point))
        #expect(stage.fake.activated.isEmpty && stage.fake.folderInputs.isEmpty)
    }

    @Test func theRoomSwitchTakesAClickOnEitherSegment() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let switchFrame = stage.controller.layout.switchFrame
        let left = CGPoint(x: switchFrame.minX + 20, y: switchFrame.midY)
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: left))
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: left))
        #expect(stage.fake.room == .work, "Work holds the left segment")
        let right = CGPoint(x: switchFrame.maxX - 20, y: switchFrame.midY)
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: right))
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: right))
        #expect(stage.fake.room == .personal)
    }
}

@MainActor @Suite struct SidebarFavoritesTests {
    @Test func favoritesListAboveTheSwitchAsRepositoryAndWorktree() {
        let stage = SidebarStage(frames(), favorites: [
            Favorite(worktree: "/src/atlas", repository: "/src/atlas"),
            Favorite(worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas"),
        ])
        defer { stage.close() }
        let rows = stage.controller.favoriteRows
        #expect(rows.map(\.content) == [.favorite(label: "atlas / main"), .favorite(label: "atlas / fix")])
        let first = stage.controller.rect(of: rows[0].id)
        let second = stage.controller.rect(of: rows[1].id)
        #expect(second?.minY == (first?.minY ?? 0) + Metrics.Sidebar.favoritePitch)
        #expect((second?.maxY ?? 0) < stage.controller.layout.switchFrame.minY)
    }

    @Test func noFavoritesShowsOneDimLineNamingTheKey() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        #expect(stage.controller.favoriteRows.isEmpty)
        #expect(stage.controller.layout.frames[.favoritesEmpty] != nil)
        let layers = stage.view.listLayer.body.sublayers?.compactMap { $0 as? TextLayer } ?? []
        #expect(layers.contains { $0.text == "Cmd-D pins a worktree" && !$0.isHidden })
    }

    @Test func aFavoriteWithALiveFrameActivatesTheLowestNumberedOne() {
        let stage = SidebarStage(frames(), favorites: [Favorite(worktree: place("fix").worktree, repository: place("fix").repository)])
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.fake.places[ids[2]] = place("fix")
        stage.fake.places[ids[1]] = place("fix")
        stage.click(.favorite(place("fix").worktree))
        #expect(stage.fake.activated == [ids[1]])
        #expect(stage.fake.opened.isEmpty)
    }

    @Test func aFavoriteWithNoLiveFrameStartsOne() {
        let stage = SidebarStage(frames(), favorites: [Favorite(worktree: place("fresh").worktree, repository: place("fresh").repository)])
        defer { stage.close() }
        stage.click(.favorite(place("fresh").worktree))
        #expect(stage.fake.opened == [place("fresh")])
        #expect(stage.fake.activated.isEmpty)
    }

    @Test func pinningAddsAFavoriteAndPinningAgainRemovesIt() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = stage.fake.summaries[1].id
        stage.fake.places[id] = place("pricing")
        stage.controller.togglePin(of: .frame(id))
        #expect(stage.fake.favorites == [Favorite(worktree: place("pricing").worktree, repository: place("pricing").repository)])
        #expect(stage.controller.favoriteRows.count == 1)
        stage.controller.togglePin(of: .frame(id))
        #expect(stage.fake.favorites.isEmpty)
    }

    @Test func aTrailingSlashIsTheSameWorktreeWhenUnpinning() {
        let stage = SidebarStage(frames(), favorites: [Favorite(worktree: "/src/atlas/", repository: "/src/atlas")])
        defer { stage.close() }
        stage.controller.togglePin(SessionPlace(worktree: "/src/atlas", repository: "/src/atlas"))
        #expect(stage.fake.favorites.isEmpty)
    }

    @Test func favoritesAndTheRoomComeBackAfterARelaunch() throws {
        let harness = try Harness()
        let id = SessionID()
        let record = SessionRecord(
            id: id, kind: .shell, worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas", name: "fix",
            created: Timestamp(milliseconds: 1))
        try harness.store.save(AppState(sessions: [record]))
        harness.manager.start()
        let stage = SidebarStage(host: harness.manager)
        defer { stage.close() }
        stage.controller.togglePin(of: .frame(id))
        stage.controller.setChoice(.work)
        harness.manager.flushSave()
        let saved = try harness.store.load().state
        #expect(saved.favorites == [Favorite(worktree: "/src/atlas/.claude/worktrees/fix", repository: "/src/atlas")])
        #expect(saved.room == .work)

        let relaunched = try Harness(test: harness.test)
        relaunched.manager.start()
        let again = SidebarStage(host: relaunched.manager)
        defer { again.close() }
        #expect(again.controller.choice == .work)
        #expect(again.controller.favoriteRows.map(\.content) == [.favorite(label: "atlas / fix")])
    }
}

@MainActor @Suite struct SidebarKeyboardTests {
    @Test func downAndUpWalkTheFavoritesThenTheList() {
        let stage = SidebarStage(
            frames(), favorites: [Favorite(worktree: "/src/atlas", repository: "/src/atlas")])
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.controller.moveFocus(by: 1)
        #expect(stage.controller.focused == .favorite("/src/atlas"))
        stage.controller.moveFocus(by: 1)
        #expect(stage.controller.focused == .frame(ids[0]))
        stage.controller.moveFocus(by: -1)
        #expect(stage.controller.focused == .favorite("/src/atlas"))
        stage.controller.moveFocus(by: -1)
        #expect(stage.controller.focused == .favorite("/src/atlas"), "the first row stops")
        for _ in 0..<20 { stage.controller.moveFocus(by: 1) }
        #expect(stage.controller.focused == .frame(ids[4]), "the last row stops")
    }

    @Test func upWithNothingFocusedStartsAtTheLastRow() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.controller.moveFocus(by: -1)
        #expect(stage.controller.focused == .frame(stage.fake.summaries[4].id))
    }

    @Test func jAndKMoveLikeDownAndUpAndReturnOpens() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let ids = stage.fake.summaries.map(\.id)
        stage.view.focusList()
        #expect(stage.view.list.allowsFocus)
        stage.press(.character("j"))
        #expect(stage.controller.focused == .frame(ids[1]), "Cmd-L starts on the first row, and J moves below it")
        stage.press(.down)
        stage.press(.character("k"))
        #expect(stage.controller.focused == .frame(ids[1]))
        stage.press(.return)
        #expect(stage.fake.activated == [ids[1]])
    }

    @Test func commandKeysAreLeftToTheMenu() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.view.focusList()
        let before = stage.controller.focused
        stage.view.list.keyDown(with: stage.key("j", code: 38, modifiers: .command))
        #expect(stage.controller.focused == before)
    }

    @Test func leftAndRightCollapseAndExpandAFocusedFolder() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.folder(folder))
        stage.controller.hasKeyboardFocus = true
        stage.controller.handle(.left)
        #expect(stage.fake.folders[id: folder]?.isOpen == false)
        stage.controller.handle(.right)
        #expect(stage.fake.folders[id: folder]?.isOpen == true)
        stage.controller.focus(.frame(stage.fake.summaries[0].id))
        #expect(!stage.controller.handle(.left), "Left means nothing on a frame")
    }

    @Test func returnOnAFolderTogglesIt() {
        let (stage, folder) = foldered()
        defer { stage.close() }
        stage.controller.focus(.folder(folder))
        stage.controller.handle(.open)
        #expect(stage.fake.folders[id: folder]?.isOpen == false)
    }

    @Test func pPinsTheFocusedRowsWorktree() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = stage.fake.summaries[0].id
        stage.fake.places[id] = place("fix")
        stage.controller.focus(.frame(id))
        stage.controller.handle(.pin)
        #expect(stage.fake.favorites.count == 1)
    }

    @Test func deleteAsksTheAppToRemoveTheFocusedRow() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        var asked: [SidebarRowID] = []
        stage.controller.onRemove = { asked.append($0) }
        let id = SidebarRowID.frame(stage.fake.summaries[1].id)
        stage.controller.focus(id)
        stage.controller.handle(.remove)
        #expect(asked == [id])
    }

    @Test func escapeReturnsFocusToTheActiveFrame() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        var returned = 0
        stage.controller.returnFocus = { returned += 1 }
        stage.controller.handle(.escape)
        #expect(returned == 1)
    }

    @Test func aClickNeverTakesKeyboardFocus() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        #expect(!stage.view.list.acceptsFirstResponder)
        stage.window.makeFirstResponder(stage.view.list)
        #expect(stage.window.firstResponder !== stage.view.list, "typing after a click still reaches the frame")
        stage.click(.frame(stage.fake.summaries[1].id))
        #expect(!stage.controller.hasKeyboardFocus)
    }

    @Test func theFocusRingShowsOnlyWhileTheListHoldsKeys() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let id = SidebarRowID.frame(stage.fake.summaries[1].id)
        stage.controller.focus(id)
        func ring() -> CALayer? {
            stage.view.listLayer.body.sublayers?.first { $0.borderWidth == Metrics.Sidebar.focusRing }
        }
        let hidden = try #require(ring())
        #expect(hidden.isHidden, "a mouse click shows no ring")
        stage.view.focusList()
        let shown = try #require(ring())
        #expect(!shown.isHidden)
        #expect(shown.frame == stage.controller.rect(of: id))
        #expect(shown.borderColor == AppearanceTokens.graphite[.text], "the ring is pli's, in text, never the system accent")
        #expect(shown.cornerRadius == Metrics.Sidebar.rowRadius)
        stage.view.list.allowsFocus = false
        _ = stage.view.list.resignFirstResponder()
        #expect(try #require(ring()).isHidden)
    }

    @Test func focusMovesTheListToKeepTheRowInView() {
        let many = (1...30).map { summary($0) }
        let stage = SidebarStage(many, size: CGSize(width: 260, height: 500))
        defer { stage.close() }
        #expect(stage.controller.maxScroll > 0)
        let last = many.last!.id
        stage.controller.focus(.frame(last))
        let rect = stage.controller.rect(of: .frame(last))!
        #expect(rect.maxY - stage.controller.scroll <= stage.controller.clip.maxY + 0.001)
        #expect(stage.controller.scroll == stage.controller.maxScroll)
        stage.controller.focus(.frame(many[0].id))
        #expect(stage.controller.scroll == 0)
    }
}
