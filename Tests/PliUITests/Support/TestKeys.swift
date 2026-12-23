import AppKit

/// Key-downs as the keyboard sends them. A key with no text of its own still carries its function-key character: an
/// event made with none matches the menu bar's About item, which has no key and no modifiers, and a key no view took
/// would reach whatever menu bar another test set and put the About panel on screen (TestKeysTests).
enum TestKeys {
    static func characters(_ code: UInt16) -> String {
        switch code {
        case 123: "\u{F702}"
        case 124: "\u{F703}"
        case 125: "\u{F701}"
        case 126: "\u{F700}"
        case 36: "\r"
        case 76: "\u{3}"
        case 48: "\t"
        case 49: " "
        case 51: "\u{7F}"
        case 53: "\u{1B}"
        default: preconditionFailure("TestKeys has no characters for key code \(code); name them here")
        }
    }

    static func down(
        _ code: UInt16, modifiers: NSEvent.ModifierFlags = [], window: NSWindow? = nil, repeating: Bool = false
    ) -> NSEvent {
        let text = characters(code)
        return NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window?.windowNumber ?? 0,
            context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeating, keyCode: code)!
    }
}
