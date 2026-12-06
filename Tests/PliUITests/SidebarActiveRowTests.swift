import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// SPEC 11: the Frames view keeps its rows where they are, and the active row follows the active frame by every route.
/// These run the real session manager over fake helpers, since the defect lived in how the manager numbers frames.
@MainActor @Suite struct SidebarActiveRowTests {
    @MainActor private final class Rig {
        let harness: Harness
        let fakes: [FakeHelper]
        let stage: SidebarStage

        var ids: [SessionID] { fakes.map(\.session) }
        var manager: SessionManager { harness.manager }

        init(frames count: Int) throws {
            let harness = try Harness()
            let fakes = try (0..<count).map { index in
                try FakeHelper(runtime: harness.test.runtime, kind: .claude(session: UUID()), worktree: "/tmp", screen: "frame\(index + 1)$ ")
            }
            self.harness = harness
            self.fakes = fakes
            let records = fakes.enumerated().map { index, fake in
                SessionRecord(
                    id: fake.session, kind: .claude(session: UUID()), worktree: "/tmp", repository: "/tmp", name: "w\(index + 1)",
                    created: Timestamp(milliseconds: Int64(index + 1)))
            }
            try harness.store.save(AppState(canvas: fakes.map(\.session), sessions: records))
            harness.manager.start()
            stage = SidebarStage(host: harness.manager)
        }

        func settle() async -> Bool {
            await eventually { fakes.allSatisfy { manager.status(for: $0.session) == .live } }
        }

        var rowOrder: [SidebarRowID] { stage.controller.listRows.map(\.id) }

        /// The frame whose row carries the raised fill, or nil when no row does.
        var highlighted: [SessionID] {
            let tokens = stage.controller.palette.tokens
            let shown = stage.controller.listRows.compactMap { row -> SessionID? in
                if case .frame(let id) = row.id { id } else { nil }
            }
            return shown.filter { id in
                (stage.rowLayer(.frame(id))?.sublayers ?? []).contains { $0.backgroundColor == tokens[.surfaceRaised] && !$0.isHidden }
            }
        }

        func number(of id: SessionID) -> String? {
            guard let layer = stage.rowLayer(.frame(id)) else { return nil }
            let tokens = stage.controller.palette.tokens
            return ["1", "2", "3", "4"].first { color($0, in: layer) == tokens[.accentText] || color($0, in: layer) == tokens[.textFaint] }
        }
    }

    @Test func activatingTheThirdFrameFromTheSidebarKeepsItsRowInPlaceAndMovesTheHighlightThere() async throws {
        let rig = try Rig(frames: 3)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let ids = rig.ids
        #expect(rig.rowOrder == ids.map { .frame($0) })
        #expect(rig.highlighted == [ids[0]])
        rig.stage.click(.frame(ids[2]))
        #expect(rig.manager.canvas.active == ids[2])
        #expect(rig.rowOrder == ids.map { .frame($0) }, "a row stays where it is when its frame becomes active")
        #expect(rig.highlighted == [ids[2]], "the highlight is on the row of the active frame")
        #expect(rig.number(of: ids[2]) == "1" && rig.number(of: ids[0]) == "3", "the numbers still name each frame's shortcut")
    }

    @Test func everyRouteToAFrameMovesTheHighlightToItsRow() async throws {
        let rig = try Rig(frames: 4)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let ids = rig.ids
        let order = ids.map { SidebarRowID.frame($0) }

        rig.manager.activate(number: 3)
        #expect(rig.manager.canvas.active == ids[2] && rig.highlighted == [ids[2]], "a number key")
        rig.manager.activate(ids[3])
        #expect(rig.manager.canvas.active == ids[3] && rig.highlighted == [ids[3]], "the palette")
        rig.stage.click(.frame(ids[1]))
        #expect(rig.manager.canvas.active == ids[1] && rig.highlighted == [ids[1]], "a click on a row")
        rig.manager.activate(number: 1)
        #expect(rig.manager.canvas.active == rig.manager.canvas.session(number: 1) && rig.highlighted == [rig.manager.canvas.active!], "frame 1")
        #expect(rig.rowOrder == order, "no route moved a row")
    }

    @Test func jumpingToAWaitingFrameMovesTheHighlightToItsRow() async throws {
        let rig = try Rig(frames: 3)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let ids = rig.ids
        rig.fakes[2].push(agent: .blocked(.unspecified))
        #expect(await eventually { rig.manager.record(for: ids[2])?.agent == .blocked(.unspecified) })
        rig.manager.jumpToWaiting()
        #expect(rig.manager.canvas.active == ids[2] && rig.highlighted == [ids[2]])
        #expect(rig.rowOrder == ids.map { .frame($0) })
    }

    @Test func aFrameBroughtOnCanvasFromOffTakesTheHighlightWithoutMovingItsRow() async throws {
        let rig = try Rig(frames: 3)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let ids = rig.ids
        rig.manager.setCap(2)
        #expect(rig.manager.canvas.offCanvas.count == 1)
        let off = try #require(rig.manager.canvas.offCanvas.first)
        rig.manager.activate(off)
        #expect(rig.manager.canvas.active == off && rig.highlighted == [off])
        #expect(rig.rowOrder == ids.map { .frame($0) })
    }

    @Test func aNewFrameTakesTheLastRowAndTheHighlight() async throws {
        let rig = try Rig(frames: 2)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let ids = rig.ids
        let opened = rig.manager.openLeaf(.shell)
        #expect(rig.rowOrder == (ids + [opened]).map { .frame($0) }, "the newest frame is the last row")
        #expect(rig.highlighted == [opened])
    }

    @Test func theRowsKeepTheirOrderAcrossARelaunch() async throws {
        let rig = try Rig(frames: 3)
        #expect(await rig.settle())
        let ids = rig.ids
        rig.manager.activate(ids[2])
        rig.manager.flushSave()
        rig.stage.close()
        let again = try Harness(test: rig.harness.test)
        again.manager.start()
        let stage = SidebarStage(host: again.manager)
        defer { stage.close() }
        #expect(stage.controller.listRows.map(\.id) == ids.map { .frame($0) })
    }

    @Test func aFolderKeepsItsMembersInTheOrderTheyWereAdded() async throws {
        let rig = try Rig(frames: 4)
        defer { rig.stage.close() }
        #expect(await rig.settle())
        let ids = rig.ids
        let folder = FolderID()
        rig.manager.changeFolders(.create(folder, name: "Pricing", holding: [ids[3], ids[1]]))
        #expect(rig.rowOrder == [.folder(folder), .frame(ids[3]), .frame(ids[1]), .frame(ids[0]), .frame(ids[2])])
        rig.manager.activate(ids[1])
        #expect(rig.rowOrder == [.folder(folder), .frame(ids[3]), .frame(ids[1]), .frame(ids[0]), .frame(ids[2])])
        #expect(rig.highlighted == [ids[1]])
    }

    @Test func twoFramesMadeInTheSameMillisecondKeepAFixedOrderWhoeverIsActive() async throws {
        let harness = try Harness()
        let fakes = try (0..<2).map { _ in try FakeHelper(runtime: harness.test.runtime, kind: .shell, worktree: "/tmp", screen: "x$ ") }
        let ids = fakes.map(\.session)
        let records = ids.map {
            SessionRecord(id: $0, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "w", created: Timestamp(milliseconds: 5))
        }
        try harness.store.save(AppState(canvas: ids, sessions: records))
        harness.manager.start()
        let stage = SidebarStage(host: harness.manager)
        defer { stage.close() }
        let before = stage.controller.listRows.map(\.id)
        harness.manager.activate(ids[1])
        #expect(stage.controller.listRows.map(\.id) == before)
        harness.manager.activate(ids[0])
        #expect(stage.controller.listRows.map(\.id) == before)
        #expect(before == ids.sorted().map { .frame($0) }, "a tie falls to the identity")
    }
}
