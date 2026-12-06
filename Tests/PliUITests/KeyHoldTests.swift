import AppKit
@testable import PliUI
import Testing

private final class Focusable: NSView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor @Suite struct KeyHoldTests {
    private func stage() -> (window: NSWindow, card: Focusable, frame: Focusable) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let card = Focusable(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
        let frame = Focusable(frame: NSRect(x: 100, y: 0, width: 50, height: 50))
        window.contentView?.addSubview(card)
        window.contentView?.addSubview(frame)
        return (window, card, frame)
    }

    @Test func theCardTakesTheKeysAndTakesThemBackWhenAFrameGetsThem() async {
        let (window, card, frame) = stage()
        defer { window.close() }
        let hold = KeyHold()
        hold.hold(card, in: window)
        #expect(window.firstResponder === card)
        window.makeFirstResponder(frame)
        #expect(await eventually { window.firstResponder === card })
        hold.release()
    }

    @Test func releasingGivesUpTheKeysAndStopsWatching() async {
        let (window, card, frame) = stage()
        defer { window.close() }
        let hold = KeyHold()
        hold.hold(card, in: window)
        hold.release()
        #expect(window.firstResponder !== card)
        window.makeFirstResponder(frame)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(window.firstResponder === frame, "a released hold leaves the keys where they went")
    }

    @Test func releasingLeavesKeysThatAFrameAlreadyHolds() {
        let (window, card, frame) = stage()
        defer { window.close() }
        let hold = KeyHold()
        hold.hold(card, in: window)
        window.makeFirstResponder(frame)
        hold.release()
        #expect(window.firstResponder === frame)
    }
}
