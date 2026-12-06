import AppKit
import Carbon.HIToolbox
import PliTerminal
@testable import PliUI
import Testing

@MainActor @Suite struct KeyTranslationTests {
    private func event(
        _ code: Int, _ characters: String, ignoring: String? = nil, flags: NSEvent.ModifierFlags = [],
        type: NSEvent.EventType = .keyDown, repeating: Bool = false
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: ignoring ?? characters, isARepeat: repeating,
            keyCode: UInt16(code)))
    }

    private func bytes(_ event: NSEvent, text: String? = nil, optionAsAlt: OptionAsAlt = .never, setup: String = "") throws -> String {
        let terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 0)
        terminal.write(setup)
        let encoder = try KeyEncoder()
        encoder.optionAsAlt = optionAsAlt
        let key = KeyTranslation.keyEvent(event, text: text)
        return String(decoding: try encoder.encode(key, for: terminal), as: UTF8.self)
    }

    @Test func physicalKeysMapToTheirW3CNames() {
        #expect(KeyTranslation.key(UInt16(kVK_ANSI_A)) == .a)
        #expect(KeyTranslation.key(UInt16(kVK_ANSI_Grave)) == .backquote)
        #expect(KeyTranslation.key(UInt16(kVK_Return)) == .enter)
        #expect(KeyTranslation.key(UInt16(kVK_Delete)) == .backspace)
        #expect(KeyTranslation.key(UInt16(kVK_ForwardDelete)) == .delete)
        #expect(KeyTranslation.key(UInt16(kVK_UpArrow)) == .arrowUp)
        #expect(KeyTranslation.key(UInt16(kVK_ANSI_KeypadEnter)) == .numpadEnter)
        #expect(KeyTranslation.key(UInt16(kVK_F12)) == .f12)
        #expect(KeyTranslation.key(UInt16(kVK_RightOption)) == .altRight)
        #expect(KeyTranslation.key(UInt16(kVK_ISO_Section)) == .intlBackslash)
        #expect(KeyTranslation.key(0xFFFF) == .unidentified)
    }

    @Test func modifiersKeepTheirSide() {
        let rightOption = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x40)
        #expect(KeyTranslation.modifiers(rightOption) == [.alt, .rightAlt])
        #expect(KeyTranslation.modifiers([.shift, .control, .command]) == [.shift, .control, .super])
        #expect(KeyTranslation.modifiers([.capsLock]) == [.capsLock])
    }

    @Test func plainTextTypesItself() throws {
        #expect(try bytes(event(kVK_ANSI_A, "a")) == "a")
        #expect(try bytes(event(kVK_ANSI_A, "A", ignoring: "a", flags: .shift)) == "A")
    }

    @Test func controlBelongsToTheProgram() throws {
        #expect(try bytes(event(kVK_ANSI_C, "\u{3}", ignoring: "c", flags: .control)) == "\u{3}")
        #expect(try bytes(event(kVK_ANSI_D, "\u{4}", ignoring: "d", flags: .control)) == "\u{4}")
    }

    @Test func specialKeysFollowTheTerminalsModes() throws {
        #expect(try bytes(event(kVK_Return, "\r")) == "\r")
        #expect(try bytes(event(kVK_Delete, "\u{7f}")) == "\u{7f}")
        #expect(try bytes(event(kVK_UpArrow, "\u{F700}")) == "\u{1b}[A")
        #expect(try bytes(event(kVK_UpArrow, "\u{F700}"), setup: "\u{1b}[?1h") == "\u{1b}OA")
        #expect(try bytes(event(kVK_Escape, "\u{1b}")) == "\u{1b}")
    }

    @Test func optionComposesUnlessItIsSetToSendAlt() throws {
        let optionP = try event(kVK_ANSI_P, "π", ignoring: "p", flags: .option)
        #expect(try bytes(optionP, text: "π") == "π")
        let leftOptionP = try event(kVK_ANSI_P, "π", ignoring: "p", flags: NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x20))
        #expect(try bytes(leftOptionP, text: KeyTranslation.altText(leftOptionP), optionAsAlt: .leftOnly) == "\u{1b}p")
    }

    @Test func commandChordsSendNothingInLegacyMode() throws {
        #expect(try bytes(event(kVK_ANSI_A, "a", flags: .command)) == "")
    }

    @Test func aRepeatIsAPressForLegacyPrograms() throws {
        let held = try event(kVK_ANSI_X, "x", repeating: true)
        #expect(KeyTranslation.keyEvent(held, text: nil).action == .repeat)
        #expect(try bytes(held) == "x")
    }

    @Test func functionKeyTextIsDroppedAndTheUnshiftedKeyIsKept() throws {
        let up = KeyTranslation.keyEvent(try event(kVK_UpArrow, "\u{F700}"), text: nil)
        #expect(up.text.isEmpty)
        let shifted = KeyTranslation.keyEvent(try event(kVK_ANSI_1, "!", ignoring: "1", flags: .shift), text: nil)
        #expect(shifted.unshiftedCodepoint == "1")
    }
}
