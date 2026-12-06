import Foundation
import CoreGraphics
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// A session summary the sidebar can list, numbered in the order given.
func summary(
    _ number: Int, id: SessionID = SessionID(), repository: String = "atlas", worktree: String = "main", onCanvas: Bool = true,
    mark: Mark = .smallDimDot, folder: FolderID? = nil, creationOrder: Int? = nil
) -> SessionSummary {
    SessionSummary(
        id: id, number: number, repository: repository, worktree: worktree, isOnCanvas: onCanvas, isActive: number == 1 && onCanvas,
        mark: mark, folder: folder, creationOrder: creationOrder)
}

@MainActor @Suite struct SidebarListTests {
    private func folders(_ made: [(String, [SessionSummary], Bool)]) -> Folders {
        var folders = Folders()
        for (name, members, isOpen) in made {
            let id = FolderID()
            folders.apply(.create(id, name: name, holding: members.map(\.id)))
            if !isOpen { folders.apply(.collapse(id)) }
        }
        return folders
    }

    private func ids(_ rows: [SidebarRow]) -> [SidebarRowID] { rows.map(\.id) }

    @Test func foldersComeFirstInTheOrderMadeThenLooseFramesInTheOrderTheyWereMade() {
        let a = summary(1), b = summary(2), c = summary(3), d = summary(4), e = summary(5)
        // The second folder was made after the first, and holds a lower number.
        let held = folders([("Late work", [d, e], true), ("Early work", [b], true)])
        let rows = FramesList.rows(sessions: [a, b, c, d, e], folders: held)
        #expect(ids(rows) == [
            .folder(held[0].id), .frame(d.id), .frame(e.id), .folder(held[1].id), .frame(b.id), .frame(a.id), .frame(c.id),
        ])
    }

    @Test func membersKeepTheOrderTheyJoinedInAndNotTheirNumbers() {
        let a = summary(1), b = summary(2), c = summary(3)
        var held = Folders()
        let id = FolderID()
        held.apply(.create(id, name: "Work", holding: [c.id]))
        held.apply(.move(a.id, to: id))
        held.apply(.move(b.id, to: id))
        let rows = FramesList.rows(sessions: [a, b, c], folders: held)
        #expect(ids(rows) == [.folder(id), .frame(c.id), .frame(a.id), .frame(b.id)])
    }

    @Test func looseFramesFollowTheOrderTheyWereMadeWhateverTheirNumbers() {
        // The third frame made is active, so it is numbered 1 and the first made is numbered 3.
        let first = summary(3, creationOrder: 1), second = summary(2, creationOrder: 2), third = summary(1, creationOrder: 3)
        let rows = FramesList.rows(sessions: [third, second, first], folders: Folders())
        #expect(ids(rows) == [.frame(first.id), .frame(second.id), .frame(third.id)])
    }

    @Test func aFramesNumberStillShowsOnItsRowWhereverTheRowSits() {
        let first = summary(3, creationOrder: 1), second = summary(2, creationOrder: 2), third = summary(1, creationOrder: 3)
        let rows = FramesList.rows(sessions: [third, second, first], folders: Folders())
        let numbers = rows.compactMap { row -> Int? in
            if case .frame(let item, _) = row.content { item.number } else { nil }
        }
        #expect(numbers == [3, 2, 1])
    }

    @Test func aSummaryWithNoCreationOrderReadsItsNumber() {
        #expect(summary(4).creationOrder == 4)
        #expect(summary(4, creationOrder: 9).creationOrder == 9)
    }

    @Test func aMemberIsIndentedAndALooseFrameIsNot() {
        let a = summary(1), b = summary(2)
        let held = folders([("Work", [a], true)])
        let rows = FramesList.rows(sessions: [a, b], folders: held)
        guard case .frame(_, let member) = rows[1].content, case .frame(_, let loose) = rows[2].content else {
            Issue.record(("expected two frame rows")); return
        }
        #expect(member && !loose)
    }

    @Test func aCollapsedFolderHidesItsFramesAndShowsItsMostUrgentMark() {
        let a = summary(1, mark: .smallDimDot), b = summary(2, mark: .ring), c = summary(3, mark: .filledDot)
        let held = folders([("Work", [a, b, c], false)])
        let rows = FramesList.rows(sessions: [a, b, c], folders: held)
        #expect(ids(rows) == [.folder(held[0].id)])
        guard case .folder(let name, let count, let isOpen, let mark) = rows[0].content else { Issue.record(("not a folder")); return }
        #expect(name == "Work" && count == 3 && !isOpen)
        #expect(mark == .ring)
    }

    @Test func anOpenFolderShowsNoMarkOfItsOwn() {
        let a = summary(1, mark: .ring)
        let held = folders([("Work", [a], true)])
        guard case .folder(_, let count, let isOpen, let mark) = FramesList.rows(sessions: [a], folders: held)[0].content else {
            Issue.record(("not a folder")); return
        }
        #expect(count == 1 && isOpen && mark == nil)
    }

    @Test(arguments: [
        ([Mark.dash, .smallDimDot], Mark.smallDimDot), ([.smallDimDot, .filledDot, .dash], .filledDot),
        ([.filledDot, .ring, .smallDimDot], .ring), ([.dash], .dash), ([.dash, .ring, .filledDot, .smallDimDot], .ring),
    ])
    func theRollUpFollowsNeedsYouThenWorkingThenIdleThenExited(marks: [Mark], expected: Mark) {
        #expect(FramesList.rollUp(marks) == expected)
    }

    @Test func aFolderWithNoFramesRollsUpNothing() {
        #expect(FramesList.rollUp([]) == nil)
        let held = folders([("Empty", [], false)])
        guard case .folder(_, let count, _, let mark) = FramesList.rows(sessions: [], folders: held)[0].content else {
            Issue.record(("not a folder")); return
        }
        #expect(count == 0 && mark == nil)
    }

    @Test func aMemberNoSessionKnowsIsLeftOutOfTheCount() {
        let a = summary(1)
        var held = Folders()
        let id = FolderID()
        held.apply(.create(id, name: "Work", holding: [a.id, SessionID()]))
        let rows = FramesList.rows(sessions: [a], folders: held)
        guard case .folder(_, let count, _, _) = rows[0].content else { Issue.record(("not a folder")); return }
        #expect(count == 1)
        #expect(rows.count == 2)
    }

    @Test(arguments: [
        (Mark.filledDot, "working"), (.ring, "needs you"), (.smallDimDot, "idle"), (.dash, "exited"),
    ])
    func eachMarkHasItsStateWord(mark: Mark, word: String) {
        #expect(mark.stateWord == word)
    }
}

@MainActor @Suite struct SidebarLayoutTests {
    private let width: CGFloat = 260

    private func layout(_ favorites: Int, _ list: [SidebarRow]) -> SidebarLayout {
        let favs = (0..<favorites).map { SidebarRow(id: .favorite("/f/\($0)"), content: .favorite(label: "atlas / \($0)")) }
        return SidebarLayout(width: width, favorites: favs, list: list)
    }

    @Test func theHeaderStacksTheLabelTheFavoritesAndTheSwitch() {
        let l = layout(2, [])
        let sidebar = Metrics.Sidebar.self
        #expect(l.label == CGRect(x: 16, y: 16, width: width - 32, height: sidebar.labelRow))
        let first = l.frames[.favorite("/f/0")]
        #expect(first == CGRect(x: 8, y: 40, width: width - 16, height: sidebar.favoritePitch))
        #expect(l.frames[.favorite("/f/1")]?.minY == 40 + sidebar.favoritePitch)
        #expect(l.switchFrame == CGRect(x: 16, y: 110, width: width - 32, height: Metrics.ViewSwitch.height))
        #expect(l.listTop == 156)
    }

    @Test func noFavoritesLeavesOneDimLineNamingTheKey() {
        let l = layout(0, [])
        #expect(l.frames[.favoritesEmpty]?.height == Metrics.Sidebar.favoritePitch)
        #expect(l.switchFrame.minY == 40 + Metrics.Sidebar.favoritePitch + Metrics.Sidebar.sectionGap)
    }

    @Test func framesFollowTheReferenceRenderRowForRow() {
        let a = summary(2, mark: .ring), b = summary(3), c = summary(4), d = summary(5), e = summary(1)
        var held = Folders()
        let work = FolderID(), tooling = FolderID()
        held.apply(.create(work, name: "Pricing launch", holding: [a.id, b.id, c.id]))
        held.apply(.create(tooling, name: "Tooling", holding: [d.id]))
        held.apply(.collapse(tooling))
        let rows = FramesList.rows(sessions: [e, a, b, c, d], folders: held)
        let l = layout(2, rows)
        // From the round 5 render: the folder band at 156, members on a 48 pitch from 194, Tooling 8 below the last
        // member's pitch, and the loose frame 14 below Tooling's tail.
        #expect(l.frames[.folder(work)]?.minY == 156)
        #expect(l.frames[.folder(work)]?.height == Metrics.Sidebar.folderRow)
        #expect(l.frames[.frame(a.id)]?.minY == 194)
        #expect(l.frames[.frame(b.id)]?.minY == 242)
        #expect(l.frames[.frame(c.id)]?.minY == 290)
        #expect(l.frames[.frame(a.id)]?.height == Metrics.Sidebar.leafRow)
        #expect(l.frames[.folder(tooling)]?.minY == 346)
        #expect(l.frames[.frame(e.id)]?.minY == CGFloat(346 + 34 + 4 + 14))
        #expect(l.contentBottom == (l.frames[.frame(e.id)]?.maxY ?? 0))
    }

    @Test func rowsFillTheCardLessTheInsetOnEachSide() {
        let a = summary(1)
        let l = layout(0, FramesList.rows(sessions: [a], folders: Folders()))
        let rect = l.frames[.frame(a.id)]
        #expect(rect?.minX == Metrics.Sidebar.rowInset)
        #expect(rect?.maxX == width - Metrics.Sidebar.rowInset)
    }

    @Test func theScrollRangeIsWhatOverflowsTheClip() {
        let rows = (1...12).map { summary($0) }.map { SidebarRow(id: .frame($0.id), content: .frame($0, indented: false)) }
        let l = layout(0, rows)
        let clipHeight: CGFloat = 400
        #expect(l.maxScroll(clipBottom: l.clipTop + clipHeight) == l.contentBottom - (l.clipTop + clipHeight))
        #expect(l.maxScroll(clipBottom: 5000) == 0)
    }
}
