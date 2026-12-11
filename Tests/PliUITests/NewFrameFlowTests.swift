import AppKit
import PliState
@testable import PliUI
import Testing

/// Cmd-T and Cmd-Shift-T (SPEC 6.2): the list asks where, Other asks the folder panel, and a pick opens through the
/// room's step like any new frame.
@MainActor @Suite struct NewFrameFlowTests {
    @MainActor final class FakePicker: NewFramePicking {
        var opened: [(kind: NewLeaf, favorites: [Favorite], active: SessionPlace?)] = []
        var unpin: NewFramePicker.Unpin?
        var choose: (@MainActor (NewFrameChoice?) -> Void)?
        func open(
            kind: NewLeaf, favorites: [Favorite], active: SessionPlace?, home: String, unpin: @escaping NewFramePicker.Unpin,
            choose: @escaping @MainActor (NewFrameChoice?) -> Void
        ) {
            opened.append((kind, favorites, active))
            self.unpin = unpin
            self.choose = choose
        }
    }

    @MainActor final class FakePanel: FolderChoosing {
        var asked: [Bool] = []
        var answer: URL?
        func choose(in window: NSWindow?, dark: Bool, done: @escaping @MainActor (URL?) -> Void) {
            asked.append(dark)
            done(answer)
        }
    }

    @MainActor final class Rig {
        let picker = FakePicker()
        let panel = FakePanel()
        var favorites = [Favorite(worktree: "/Users/owner/src/pli", repository: "/Users/owner/src/pli")]
        var active: SessionPlace?
        var opened: [(NewLeaf, SessionPlace?)] = []
        var dark = true
        var room = Room.work
        lazy var flow = NewFrameFlow(
            picker: { [unowned self] in picker }, folders: panel, home: "/Users/owner", room: { [unowned self] in room },
            favorites: { [unowned self] in favorites }, setFavorites: { [unowned self] in favorites = $0 },
            active: { [unowned self] in active }, dark: { [unowned self] in dark }, window: { nil },
            repository: { path in path.hasPrefix("/Users/owner/src/atlas") ? "/Users/owner/src/atlas" : nil },
            open: { [unowned self] kind, place in opened.append((kind, place)) })
    }

    @Test func cmdTAsksWhereWithTheFavoritesAndTheActiveFolder() {
        let rig = Rig()
        rig.active = SessionPlace(worktree: "/Users/owner/elsewhere", repository: "/Users/owner/elsewhere")
        rig.flow.start(.claude)
        #expect(rig.picker.opened.count == 1)
        #expect(rig.picker.opened.first?.kind == .claude && rig.picker.opened.first?.favorites == rig.favorites)
        #expect(rig.picker.opened.first?.active == rig.active)
    }

    @Test func aPickOpensThatKindThere() {
        let rig = Rig()
        rig.flow.start(.shell)
        let place = SessionPlace(worktree: "/Users/owner/src/pli", repository: "/Users/owner/src/pli")
        rig.picker.choose?(.place(place))
        #expect(rig.opened.count == 1 && rig.opened.first?.0 == .shell && rig.opened.first?.1 == place)
        rig.flow.start(.shell)
        rig.picker.choose?(nil)
        #expect(rig.opened.count == 1, "closing the list opens nothing")
    }

    @Test func otherAsksThePanelInTheRoomsAppearanceAndFindsTheRepository() async {
        let rig = Rig()
        rig.dark = false
        rig.panel.answer = URL(fileURLWithPath: "/Users/owner/src/atlas/.claude/worktrees/fix")
        rig.flow.start(.claude)
        rig.picker.choose?(.other)
        #expect(rig.panel.asked == [false])
        for _ in 0..<100 where rig.opened.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(rig.opened.first?.0 == .claude)
        #expect(rig.opened.first?.1 == SessionPlace(worktree: "/Users/owner/src/atlas/.claude/worktrees/fix", repository: "/Users/owner/src/atlas"))
        #expect(rig.favorites.count == 1, "a folder chosen there is not pinned")
    }

    @Test func aFolderOutsideARepositoryIsItsOwnRepository() async {
        let rig = Rig()
        rig.panel.answer = URL(fileURLWithPath: "/Users/owner/Desktop/atelier")
        rig.flow.start(.shell)
        rig.picker.choose?(.other)
        for _ in 0..<100 where rig.opened.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(rig.opened.first?.1 == SessionPlace(worktree: "/Users/owner/Desktop/atelier", repository: "/Users/owner/Desktop/atelier"))
    }

    @Test func cancellingThePanelOpensNothing() async {
        let rig = Rig()
        rig.flow.start(.shell)
        rig.picker.choose?(.other)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.opened.isEmpty)
    }

    @Test func unpinningInTheListUnpinsAndHandsBackWhatIsLeft() {
        let rig = Rig()
        rig.favorites.append(Favorite(worktree: "/Users/owner/src/bedford", repository: "/Users/owner/src/bedford"))
        rig.flow.start(.shell)
        let left = rig.picker.unpin?(rig.favorites[0])
        #expect(left?.map(\.worktree) == ["/Users/owner/src/bedford"] && rig.favorites == left)
    }
}
