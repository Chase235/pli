import PliTerminal
import Testing
@testable import PliCLI

private func detachIndex(_ bytes: [UInt8]) -> Int? {
    bytes.withUnsafeBytes { DetachKey.firstIndex(in: $0) }
}

private func controlBackslash(_ modifiers: KeyModifiers = .control, action: KeyAction = .press) -> KeyEvent {
    KeyEvent(key: .backslash, action: action, modifiers: modifiers, text: "\\", unshiftedCodepoint: "\\")
}

/// The keyboard modes a program can set, which reach the local terminal with the rest of its output.
private let keyboardModes = ["", "\u{1b}[>1u", "\u{1b}[>3u", "\u{1b}[>8u", "\u{1b}[>31u", "\u{1b}[>4;1m", "\u{1b}[>4;2m"]

@Suite struct DetachKeyTests {
    /// libghostty-vt's key encoder is Ghostty's own, so these are the bytes Ghostty sends for each key.
    @Test(arguments: keyboardModes)
    func ctrlBackslashDetachesInEveryKeyboardMode(mode: String) throws {
        let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 1 << 20)
        terminal.write(Array(mode.utf8))
        let encoder = try KeyEncoder()
        for modifiers: KeyModifiers in [.control, [.control, .capsLock], [.control, .numLock]] {
            let press = try encoder.encode(controlBackslash(modifiers), for: terminal)
            #expect(detachIndex(press) == 0, "\(press)")
            #expect(detachIndex(Array("ls".utf8) + press + Array("x".utf8)) == 2, "\(press)")
        }
        let release = try encoder.encode(controlBackslash(action: .release), for: terminal)
        #expect(detachIndex(release) == nil, "\(release)")
    }

    @Test(arguments: keyboardModes)
    func otherKeysNeverDetach(mode: String) throws {
        let terminal = try Terminal(columns: 80, rows: 24, scrollbackLimitBytes: 1 << 20)
        terminal.write(Array(mode.utf8))
        let encoder = try KeyEncoder()
        encoder.optionAsAlt = .always
        let others = [
            KeyEvent(key: .backslash, text: "\\", unshiftedCodepoint: "\\"),
            KeyEvent(key: .backslash, modifiers: [.control, .shift], text: "|", unshiftedCodepoint: "\\"),
            KeyEvent(key: .backslash, modifiers: [.control, .alt], text: "\\", unshiftedCodepoint: "\\"),
            KeyEvent(key: .bracketRight, modifiers: .control, text: "]", unshiftedCodepoint: "]"),
            KeyEvent(key: .c, modifiers: .control, text: "c", unshiftedCodepoint: "c"),
            KeyEvent(key: .arrowUp, modifiers: .control),
            KeyEvent(key: .f5),
        ]
        for event in others {
            let bytes = try encoder.encode(event, for: terminal)
            #expect(detachIndex(bytes) == nil || bytes.last == 0x1C, "\(event.key) \(bytes)")
        }
    }

    @Test func plainTextAndOtherSequencesDoNotDetach() {
        #expect(detachIndex(Array("92;5u [92;5u \u{1b}[1;5A \u{1b}[92;6u \u{1b}[93;5u \u{1b}[27;5;93~ \u{1b}[>92;5u".utf8)) == nil)
        #expect(detachIndex(Array("\u{1b}[92;5:3u \u{1b}[92;5:2u \u{1b}[92;5;1;2u \u{1b}[92".utf8)) == nil)
        #expect(detachIndex(Array("\u{1b}[92;5u".utf8).dropLast().map { $0 }) == nil)
        #expect(detachIndex([0x1B, 0x1B, 0x5B, 0x39, 0x32, 0x3B, 0x35, 0x75]) == 1)
        #expect(detachIndex(Array("abc\u{1c}".utf8)) == 3)
    }
}
