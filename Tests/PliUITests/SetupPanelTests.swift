import AppKit
import PliDesign
import PliProtocol
import PliState
import PliTerminal
@testable import PliUI
import Testing

@MainActor @Suite struct SetupPanelTests {
    private func returnKey() throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    }

    private func letter() throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
    }

    @Test func itsWordsAreTheApprovedOnes() {
        #expect(SetupPanelView.title == "Setup needs Claude Code.")
        #expect(SetupPanelView.line == "Install it, then run Set Up pli from the command palette.")
        #expect(SetupPanelView.button == "Claude Code")
    }

    @Test func clickAndReturnEachOpenTheInstallPageOnce() throws {
        var opened: [URL] = []
        let panel = SetupPanelView(appearance: .graphite) { opened.append($0) }
        panel.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        panel.layoutSubtreeIfNeeded()
        panel.pressButton()
        panel.keyDown(with: try returnKey())
        #expect(opened == [SetupLaunch.installPage, SetupLaunch.installPage])
    }

    /// Figma C, frame 2098:425589: the title, 8 points, the line, 22 points, then the button, 30 high and 14 points wider
    /// than its label on each side, the block centered on the card.
    @Test func theBlockSitsAsPanelCDrawsIt() {
        let geometry = SetupPanelGeometry(size: CGSize(width: 1509, height: 1080), lift: 15.5, buttonLabel: 79)
        #expect(geometry.line.minY - geometry.title.maxY == 8)
        #expect(geometry.button.minY - geometry.line.maxY == 22)
        #expect(geometry.button.size == CGSize(width: 107, height: 30))
        #expect(geometry.button.midX == 754.5 && geometry.title.midX == 754.5)
        #expect(abs((geometry.title.minY + geometry.button.maxY) / 2 - (540 - 15.5)) <= 0.5)
    }

    @Test func aLeafWithThePanelTakesNoTypingAndReturnOpensThePage() throws {
        let leaf = LeafView(session: SessionID())
        let typed = TypedKeys()
        leaf.delegate = typed
        #expect(leaf.acceptsTyping)
        var opened: [URL] = []
        leaf.showSetupPanel { opened.append($0) }
        #expect(!leaf.acceptsTyping)
        leaf.keyDown(with: try letter())
        leaf.keyDown(with: try returnKey())
        #expect(typed.keys == 0 && typed.texts.isEmpty, "the shell behind the panel hears nothing")
        #expect(opened == [SetupLaunch.installPage])
        leaf.hideSetupPanel()
        #expect(leaf.acceptsTyping)
    }

    @Test func theCanvasCoversOnlyTheMarkedFrame() throws {
        let stage = try CanvasStage(leaves: 2, size: CGSize(width: 1800, height: 1131), record: { id, index in
            var record = SessionRecord(id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "s\(index)", created: .now())
            if index == 0 { record.extras[SessionManager.setupMark] = SessionManager.panelMark }
            return record
        })
        defer { stage.close() }
        #expect(stage.canvas.leafViews[stage.fakes[0].session]?.acceptsTyping == false)
        #expect(stage.canvas.leafViews[stage.fakes[1].session]?.acceptsTyping == true)
    }
}

@MainActor
private final class TypedKeys: LeafViewDelegate {
    var keys = 0
    var texts: [String] = []
    func leafView(_ view: LeafView, didPress key: KeyEvent) { keys += 1 }
    func leafView(_ view: LeafView, didCommit text: String) { texts.append(text) }
    func leafView(_ view: LeafView, mouse event: NSEvent, phase: MousePhase) {}
    func leafViewCopy(_ view: LeafView) {}
    func leafViewPaste(_ view: LeafView) { texts.append("paste") }
    func leafViewSendsAlt(_ view: LeafView, modifiers: KeyModifiers) -> Bool { false }
    func leafViewCursorRect(_ view: LeafView) -> NSRect { .zero }
    func leafViewActivate(_ view: LeafView) {}
}
