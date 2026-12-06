import PliProtocol
import PliTerminal
@testable import PliUI
import Testing

@MainActor
private final class InputStage {
    let id = SessionID()
    var terminal: Terminal?
    var sent: [(SessionID, InputItem)] = []
    private(set) var input: LeafInput?

    init() throws {
        terminal = try Terminal(columns: 20, rows: 4, scrollbackLimitBytes: 0)
        let id = id
        input = LeafInput(
            terminal: { [weak self] asked in asked == id ? self?.terminal : nil },
            send: { [weak self] target, item in self?.sent.append((target, item)) })
    }

    var items: [InputItem] { sent.map(\.1) }

    var keys: [KeyInput] {
        items.compactMap { if case .key(let key) = $0 { key } else { nil } }
    }
}

@MainActor @Suite struct LeafInputTests {
    @Test func keysGoToTheHelperAsKeyEventsWhateverTheMirrorsModes() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        input.key(KeyEvent(key: .a, text: "a", unshiftedCodepoint: "a"), to: stage.id)
        input.key(KeyEvent(key: .arrowUp), to: stage.id)
        stage.terminal?.write("\u{1b}[?1h")
        input.key(KeyEvent(key: .arrowUp), to: stage.id)
        #expect(stage.keys == [
            KeyInput(sequence: 0, key: Key.a.rawValue, action: .press, text: "a", unshiftedCodepoint: "a"),
            KeyInput(sequence: 0, key: Key.arrowUp.rawValue, action: .press),
            KeyInput(sequence: 0, key: Key.arrowUp.rawValue, action: .press),
        ])
        #expect(stage.sent.allSatisfy { $0.0 == stage.id })
    }

    @Test func aKeyCarriesEveryFieldTheHelperEncodesWith() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        input.key(
            KeyEvent(
                key: .digit1, action: .repeat, modifiers: [.shift, .rightShift, .control], consumedModifiers: [.shift],
                text: "!", unshiftedCodepoint: "1", isComposing: false),
            to: stage.id)
        input.key(KeyEvent(key: .a, action: .release, text: ""), to: stage.id)
        #expect(stage.keys == [
            KeyInput(
                sequence: 0, key: Key.digit1.rawValue, action: .repeat, modifiers: [.shift, .rightShift, .control],
                consumedModifiers: [.shift], text: "!", unshiftedCodepoint: "1"),
            KeyInput(sequence: 0, key: Key.a.rawValue, action: .release),
        ])
    }

    @Test func optionSendsAltByDefaultAndCanCompose() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        #expect(input.optionAsAlt == .always)
        #expect(input.sendsAlt([.alt]))
        #expect(!input.sendsAlt([.shift]))
        let optionB = KeyEvent(key: .b, modifiers: [.alt], text: "b", unshiftedCodepoint: "b")
        input.key(optionB, to: stage.id)
        input.optionAsAlt = .never
        #expect(!input.sendsAlt([.alt]))
        input.key(optionB, to: stage.id)
        input.optionAsAlt = .rightOnly
        #expect(input.sendsAlt([.alt, .rightAlt]))
        #expect(!input.sendsAlt([.alt]))
        input.key(optionB, to: stage.id)
        input.optionAsAlt = .leftOnly
        input.key(optionB, to: stage.id)
        #expect(stage.keys.map(\.optionAsAlt) == [.always, .never, .right, .left])
    }

    @Test func committedTextGoesAsTextAndDropsControlCharacters() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        #expect(input.text("日本\u{1b}\u{7f}\u{85}x", to: stage.id))
        #expect(!input.text("\u{1b}\r", to: stage.id))
        #expect(!input.text("", to: stage.id))
        #expect(stage.items == [.paste(text: "日本x", source: .text)])
    }

    @Test func aKeyWithMoreTextThanOneKeyCarriesGoesAsText() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        let long = String(repeating: "語", count: KeyInput.maxTextBytes / 3 + 1)
        input.key(KeyEvent(key: .enter, text: long), to: stage.id)
        #expect(stage.items == [.paste(text: long, source: .text)])
    }

    @Test func aPasteGoesWholeForTheHelperToJudge() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        #expect(input.paste("rm -rf build\n", to: stage.id) == .sent)
        stage.terminal?.write("\u{1b}[?2004h")
        #expect(input.paste("echo hi", to: stage.id) == .sent)
        #expect(input.paste("", to: stage.id) == .nothing)
        #expect(stage.items == [.paste(text: "rm -rf build\n", source: .clipboard), .paste(text: "echo hi", source: .clipboard)])
    }

    @Test func aPasteTooLargeToHoldIsRefusedHere() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        #expect(input.paste(String(repeating: "a", count: LeafInput.maxPasteBytes + 1), to: stage.id) == .tooLarge)
        #expect(stage.sent.isEmpty)
        #expect(input.paste(String(repeating: "a", count: 1 << 20), to: stage.id) == .sent)
    }

    @Test func mouseEventsGoWithTheGridTheyLandOn() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        #expect(!input.reportsMouse(for: stage.id))
        stage.terminal?.write("\u{1b}[?1000h\u{1b}[?1006h")
        #expect(input.reportsMouse(for: stage.id))
        let geometry = MouseGeometry(screenWidth: 160, screenHeight: 64, cellWidth: 8, cellHeight: 16)
        let press = MouseEvent(action: .press, button: .left, modifiers: [.shift], x: 1, y: 2)
        let wheel = MouseEvent(action: .press, button: .wheelUp, x: 3, y: 4, isAnyButtonPressed: true)
        input.mouse([press, wheel], geometry: geometry, to: stage.id)
        let grid = MouseInput.Geometry(screenWidth: 160, screenHeight: 64, cellWidth: 8, cellHeight: 16)
        #expect(stage.items == [
            .mouse(MouseInput(action: .press, button: .left, modifiers: [.shift], x: 1, y: 2, geometry: grid)),
            .mouse(MouseInput(action: .press, button: .wheelUp, x: 3, y: 4, isAnyButtonPressed: true, geometry: grid)),
        ])
    }

    @Test func aLeafWhoseScreenHasNotArrivedStillTakesKeys() throws {
        let stage = try InputStage()
        let input = try #require(stage.input)
        stage.terminal = nil
        input.key(KeyEvent(key: .a, text: "a"), to: stage.id)
        #expect(input.paste("a", to: stage.id) == .sent)
        #expect(!input.reportsMouse(for: stage.id))
        #expect(stage.items.count == 2)
    }
}
