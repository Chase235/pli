import AppKit
import Testing

/// A key event made with no characters matches a menu item with no key equivalent and no modifiers, as the menu bar's
/// About item is.
/// The menu bar is the process's, so a test's key that no view takes reached whatever bar another test had set and
/// put the About panel on the owner's screen mid-run. The keys the tests press carry what the keyboard sends.
@MainActor @Suite struct TestKeysTests {
    final class Recorder: NSObject {
        var fired = 0
        @objc func fire(_ sender: Any?) { fired += 1 }
    }

    /// An item as the menu bar makes About: no key equivalent and no modifiers.
    private func menu(_ recorder: Recorder) -> NSMenu {
        let menu = NSMenu(title: "")
        let item = NSMenuItem(title: "No key", action: #selector(Recorder.fire(_:)), keyEquivalent: "")
        item.keyEquivalentModifierMask = []
        item.target = recorder
        menu.addItem(item)
        return menu
    }

    @Test func aKeyWithNoCharactersFindsTheItemWithNoKey() throws {
        _ = NSApplication.shared
        let recorder = Recorder()
        let empty = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125))
        #expect(menu(recorder).performKeyEquivalent(with: empty) && recorder.fired == 1, "the trap this suite guards")
    }

    @Test func theKeysTestsPressFindNoItemWithNoKey() {
        _ = NSApplication.shared
        let recorder = Recorder()
        let menu = menu(recorder)
        for code: UInt16 in [123, 124, 125, 126, 36, 48, 49, 51, 53] {
            #expect(!menu.performKeyEquivalent(with: TestKeys.down(code)), "key code \(code)")
        }
        for key in [SidebarKeyCode.up, .down, .left, .right, .return, .escape, .delete] {
            #expect(!key.characters.isEmpty, "\(key)")
        }
        #expect(recorder.fired == 0)
    }
}
