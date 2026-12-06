import CoreText
import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// Five frames, numbered 1 to 5: the first active, the last two off canvas.
@MainActor private func frames() -> [SessionSummary] {
    [
        summary(1, repository: "atlas", worktree: "fix-ledger", mark: .filledDot),
        summary(2, repository: "atlas", worktree: "pricing-v2", mark: .ring),
        summary(3, repository: "harbor", worktree: "cache-eviction", mark: .smallDimDot),
        summary(4, repository: "atlas", worktree: "onboarding", onCanvas: false, mark: .ring),
        summary(5, repository: "harbor", worktree: "lint-pass", onCanvas: false, mark: .dash),
    ]
}

@MainActor @Suite struct SidebarRowsTests {
    @Test func theRowsFollowTheModelAndChangeWithIt() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        #expect(stage.controller.listRows.count == 5)
        #expect(stage.controller.listRows.map(\.id) == stage.fake.summaries.map { SidebarRowID.frame($0.id) })
        var next = stage.fake.summaries
        next.removeLast()
        stage.fake.set(next)
        #expect(stage.controller.listRows.count == 4, "a change to the model redraws the list")
        #expect(stage.rowLayer(.frame(stage.fake.summaries[0].id)) != nil)
    }

    @Test func aRowThatLeavesTakesItsLayerAndItsViewWithIt() {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let gone = stage.fake.summaries[4].id
        #expect(stage.rowLayer(.frame(gone)) != nil && stage.view.list.rowView(.frame(gone)) != nil)
        stage.fake.set(Array(stage.fake.summaries.dropLast()))
        #expect(stage.rowLayer(.frame(gone)) == nil && stage.view.list.rowView(.frame(gone)) == nil)
    }

    @Test func theActiveRowTakesTheRaisedFillAndTheAccentNumber() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let tokens = stage.controller.palette.tokens
        let active = try #require(stage.rowLayer(.frame(stage.fake.summaries[0].id)))
        let other = try #require(stage.rowLayer(.frame(stage.fake.summaries[1].id)))
        func filled(_ layer: SidebarRowLayer) -> Bool {
            (layer.sublayers ?? []).contains { $0.backgroundColor == tokens[.surfaceRaised] && !$0.isHidden }
        }
        #expect(filled(active))
        #expect(!filled(other))
        #expect(color("1", in: active) == tokens[.accentText])
        #expect(color("2", in: other) == tokens[.textFaint])
        #expect(color("atlas \u{B7} working", in: active) == tokens[.textDim], "the second line is textDim on the active row")
        #expect(color("atlas \u{B7} needs you", in: other) == tokens[.textFaint])
    }

    @Test func aFrameOffCanvasNamesItselfInTextFaint() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let tokens = stage.controller.palette.tokens
        let off = try #require(stage.rowLayer(.frame(stage.fake.summaries[3].id)))
        let on = try #require(stage.rowLayer(.frame(stage.fake.summaries[1].id)))
        #expect(color("onboarding", in: off) == tokens[.textFaint])
        #expect(color("pricing-v2", in: on) == tokens[.text])
    }

    @Test func theMarkOfARowIsTheFramesMark() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        for item in stage.fake.summaries {
            let layer = try #require(stage.rowLayer(.frame(item.id)))
            let mark = try #require((layer.sublayers ?? []).compactMap { $0 as? MarkLayer }.first)
            #expect(mark.mark == item.mark)
            #expect(!mark.isHidden)
        }
    }

    @Test func aNewPaletteRecolorsEveryRowAtOnce() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        stage.view.palette = .day
        let tokens = AppearanceTokens.day
        let active = try #require(stage.rowLayer(.frame(stage.fake.summaries[0].id)))
        #expect((active.sublayers ?? []).contains { $0.backgroundColor == tokens[.surfaceRaised] && !$0.isHidden })
        #expect(active.animationKeys() == nil)
    }

    @Test func aCollapsedFolderShowsOneMarkAtItsRightEdge() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Work", holding: stage.fake.summaries[1...3].map(\.id)))
        stage.fake.changeFolders(.collapse(folder))
        let layer = try #require(stage.rowLayer(.folder(folder)))
        let mark = try #require((layer.sublayers ?? []).compactMap { $0 as? MarkLayer }.first)
        #expect(!mark.isHidden && mark.mark == .ring, "a waiting frame never hides inside a folder")
        #expect(abs(layer.bounds.width - (mark.position.x + Metrics.Mark.diameter / 2 + (Metrics.Sidebar.padding - Metrics.Sidebar.rowInset))) < 0.001)
        stage.fake.changeFolders(.expand(folder))
        let open = try #require(stage.rowLayer(.folder(folder)))
        #expect((open.sublayers ?? []).compactMap { $0 as? MarkLayer }.allSatisfy { $0.isHidden }, "an open folder shows its frames, not a mark")
    }

    @Test func theCountPillHoldsTheCount() throws {
        let stage = SidebarStage(frames())
        defer { stage.close() }
        let folder = FolderID()
        stage.fake.changeFolders(.create(folder, name: "Work", holding: stage.fake.summaries[0...2].map(\.id)))
        let layer = try #require(stage.rowLayer(.folder(folder)))
        let texts = (layer.sublayers ?? []).compactMap { $0 as? TextLayer }.compactMap(\.text)
        #expect(texts.contains("3") && texts.contains("Work"))
        let pill = try #require((layer.sublayers ?? []).first { abs($0.bounds.height - Metrics.CountPill.size.height) < 0.001 && !$0.isHidden })
        #expect(pill.bounds.width == Metrics.CountPill.size.width)
        #expect(pill.cornerRadius == Metrics.CountPill.radius)
    }
}

/// The color a row's visible line of text carries, as the sidebar set it.
@MainActor func color(_ string: String, in layer: SidebarRowLayer) -> CGColor? {
    (layer.sublayers ?? []).compactMap { $0 as? TextLayer }.first {
        !$0.isHidden && $0.text == string
    }?.foregroundColorFromString
}

extension TextLayer {
    /// The color the layer's string carries, as the sidebar set it.
    var foregroundColorFromString: CGColor? { ink }
}
