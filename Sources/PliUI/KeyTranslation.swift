import AppKit
import Carbon.HIToolbox
import PliTerminal

/// Turns AppKit key events into PliTerminal's key events. The text is what the layout typed before Control
/// applied, as libghostty-vt's key encoder expects, and the key is the physical key, so layouts never matter.
enum KeyTranslation {
    /// For key down and key up only: AppKit raises on `characters` for a modifier change.
    static func keyEvent(_ event: NSEvent, text: String?) -> KeyEvent {
        let action: KeyAction = event.type == .keyUp ? .release : (event.isARepeat ? .repeat : .press)
        return KeyEvent(
            key: key(event.keyCode), action: action, modifiers: modifiers(event.modifierFlags),
            text: text ?? self.text(event), unshiftedCodepoint: unshifted(event))
    }

    /// A modifier key going down or up, for programs that ask to hear every key.
    static func modifierEvent(_ event: NSEvent) -> KeyEvent {
        let key = key(event.keyCode)
        let flag: NSEvent.ModifierFlags = switch key {
        case .shiftLeft, .shiftRight: .shift
        case .controlLeft, .controlRight: .control
        case .altLeft, .altRight: .option
        case .metaLeft, .metaRight: .command
        case .capsLock: .capsLock
        default: []
        }
        let down = !flag.isEmpty && event.modifierFlags.contains(flag)
        return KeyEvent(key: key, action: down ? .press : .release, modifiers: modifiers(event.modifierFlags))
    }

    static func text(_ event: NSEvent) -> String {
        guard let characters = event.characters else { return "" }
        if characters.unicodeScalars.count == 1, let scalar = characters.unicodeScalars.first {
            if scalar.value < 0x20 {
                return event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.control)) ?? ""
            }
            if (0xF700...0xF8FF).contains(scalar.value) { return "" }
        }
        return characters
    }

    /// The text with Option lifted, for an Option key set to send Alt.
    static func altText(_ event: NSEvent) -> String {
        event.characters(byApplyingModifiers: event.modifierFlags.subtracting([.option, .control]))
            ?? event.charactersIgnoringModifiers ?? ""
    }

    static func unshifted(_ event: NSEvent) -> Unicode.Scalar? {
        let base = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers
        guard let scalar = base?.unicodeScalars.first, base?.unicodeScalars.count == 1,
              scalar.value >= 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value)
        else { return nil }
        return scalar
    }

    // Device-dependent side bits from IOKit's IOLLEvent.h.
    private static let rightShift: UInt = 0x04
    private static let rightControl: UInt = 0x2000
    private static let rightOption: UInt = 0x40
    private static let rightCommand: UInt = 0x10

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var modifiers: KeyModifiers = []
        let raw = flags.rawValue
        if flags.contains(.shift) {
            modifiers.insert(.shift)
            if raw & rightShift != 0 { modifiers.insert(.rightShift) }
        }
        if flags.contains(.control) {
            modifiers.insert(.control)
            if raw & rightControl != 0 { modifiers.insert(.rightControl) }
        }
        if flags.contains(.option) {
            modifiers.insert(.alt)
            if raw & rightOption != 0 { modifiers.insert(.rightAlt) }
        }
        if flags.contains(.command) {
            modifiers.insert(.super)
            if raw & rightCommand != 0 { modifiers.insert(.rightSuper) }
        }
        if flags.contains(.capsLock) { modifiers.insert(.capsLock) }
        return modifiers
    }

    static func key(_ code: UInt16) -> Key {
        switch Int(code) {
        case kVK_ANSI_A: .a
        case kVK_ANSI_B: .b
        case kVK_ANSI_C: .c
        case kVK_ANSI_D: .d
        case kVK_ANSI_E: .e
        case kVK_ANSI_F: .f
        case kVK_ANSI_G: .g
        case kVK_ANSI_H: .h
        case kVK_ANSI_I: .i
        case kVK_ANSI_J: .j
        case kVK_ANSI_K: .k
        case kVK_ANSI_L: .l
        case kVK_ANSI_M: .m
        case kVK_ANSI_N: .n
        case kVK_ANSI_O: .o
        case kVK_ANSI_P: .p
        case kVK_ANSI_Q: .q
        case kVK_ANSI_R: .r
        case kVK_ANSI_S: .s
        case kVK_ANSI_T: .t
        case kVK_ANSI_U: .u
        case kVK_ANSI_V: .v
        case kVK_ANSI_W: .w
        case kVK_ANSI_X: .x
        case kVK_ANSI_Y: .y
        case kVK_ANSI_Z: .z
        case kVK_ANSI_0: .digit0
        case kVK_ANSI_1: .digit1
        case kVK_ANSI_2: .digit2
        case kVK_ANSI_3: .digit3
        case kVK_ANSI_4: .digit4
        case kVK_ANSI_5: .digit5
        case kVK_ANSI_6: .digit6
        case kVK_ANSI_7: .digit7
        case kVK_ANSI_8: .digit8
        case kVK_ANSI_9: .digit9
        case kVK_ANSI_Grave: .backquote
        case kVK_ANSI_Backslash: .backslash
        case kVK_ANSI_LeftBracket: .bracketLeft
        case kVK_ANSI_RightBracket: .bracketRight
        case kVK_ANSI_Comma: .comma
        case kVK_ANSI_Equal: .equal
        case kVK_ANSI_Minus: .minus
        case kVK_ANSI_Period: .period
        case kVK_ANSI_Quote: .quote
        case kVK_ANSI_Semicolon: .semicolon
        case kVK_ANSI_Slash: .slash
        case kVK_ISO_Section: .intlBackslash
        case kVK_JIS_Underscore: .intlRo
        case kVK_JIS_Yen: .intlYen
        case kVK_Option: .altLeft
        case kVK_RightOption: .altRight
        case kVK_Control: .controlLeft
        case kVK_RightControl: .controlRight
        case kVK_Command: .metaLeft
        case kVK_RightCommand: .metaRight
        case kVK_Shift: .shiftLeft
        case kVK_RightShift: .shiftRight
        case kVK_CapsLock: .capsLock
        case kVK_Function: .fn
        case kVK_Return: .enter
        case kVK_Tab: .tab
        case kVK_Space: .space
        case kVK_Delete: .backspace
        case kVK_ForwardDelete: .delete
        case kVK_Escape: .escape
        case kVK_Help: .insert
        case kVK_Home: .home
        case kVK_End: .end
        case kVK_PageUp: .pageUp
        case kVK_PageDown: .pageDown
        case kVK_UpArrow: .arrowUp
        case kVK_DownArrow: .arrowDown
        case kVK_LeftArrow: .arrowLeft
        case kVK_RightArrow: .arrowRight
        case kVK_ANSI_Keypad0: .numpad0
        case kVK_ANSI_Keypad1: .numpad1
        case kVK_ANSI_Keypad2: .numpad2
        case kVK_ANSI_Keypad3: .numpad3
        case kVK_ANSI_Keypad4: .numpad4
        case kVK_ANSI_Keypad5: .numpad5
        case kVK_ANSI_Keypad6: .numpad6
        case kVK_ANSI_Keypad7: .numpad7
        case kVK_ANSI_Keypad8: .numpad8
        case kVK_ANSI_Keypad9: .numpad9
        case kVK_ANSI_KeypadDecimal: .numpadDecimal
        case kVK_ANSI_KeypadMultiply: .numpadMultiply
        case kVK_ANSI_KeypadPlus: .numpadAdd
        case kVK_ANSI_KeypadClear: .numLock
        case kVK_ANSI_KeypadDivide: .numpadDivide
        case kVK_ANSI_KeypadEnter: .numpadEnter
        case kVK_ANSI_KeypadMinus: .numpadSubtract
        case kVK_ANSI_KeypadEquals: .numpadEqual
        case kVK_JIS_KeypadComma: .numpadComma
        case kVK_F1: .f1
        case kVK_F2: .f2
        case kVK_F3: .f3
        case kVK_F4: .f4
        case kVK_F5: .f5
        case kVK_F6: .f6
        case kVK_F7: .f7
        case kVK_F8: .f8
        case kVK_F9: .f9
        case kVK_F10: .f10
        case kVK_F11: .f11
        case kVK_F12: .f12
        case kVK_F13: .f13
        case kVK_F14: .f14
        case kVK_F15: .f15
        case kVK_F16: .f16
        case kVK_F17: .f17
        case kVK_F18: .f18
        case kVK_F19: .f19
        case kVK_F20: .f20
        case kVK_VolumeUp: .audioVolumeUp
        case kVK_VolumeDown: .audioVolumeDown
        case kVK_Mute: .audioVolumeMute
        case 0x6E: .contextMenu
        default: .unidentified
        }
    }
}

extension Key {
    /// A modifier on its own sends nothing a program shows, so it leaves a scrolled leaf where it is.
    var isModifier: Bool {
        switch self {
        case .shiftLeft, .shiftRight, .controlLeft, .controlRight, .altLeft, .altRight, .metaLeft, .metaRight, .capsLock, .fn:
            true
        default:
            false
        }
    }
}
