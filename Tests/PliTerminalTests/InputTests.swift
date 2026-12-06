import Testing
@testable import PliTerminal

private func press(
    _ key: Key,
    _ modifiers: KeyModifiers = [],
    text: String = "",
    unshifted: Unicode.Scalar? = nil
) -> KeyEvent {
    KeyEvent(key: key, modifiers: modifiers, text: text, unshiftedCodepoint: unshifted)
}

@Suite struct KeyEncoderTests {
    @Test(arguments: [
        (press(.a, text: "a", unshifted: "a"), "a"),
        (press(.a, .shift, text: "A", unshifted: "a"), "A"),
        (press(.space, text: " ", unshifted: " "), " "),
        (press(.digit1, .shift, text: "!", unshifted: "1"), "!"),
        (press(.enter), "\r"),
        (press(.tab), "\t"),
        (press(.backspace), "\u{7f}"),
        (press(.escape), "\u{1b}"),
        (press(.c, .control, text: "c", unshifted: "c"), "\u{03}"),
        (press(.a, .control, text: "a", unshifted: "a"), "\u{01}"),
        (press(.arrowUp), "\u{1b}[A"),
        (press(.arrowDown), "\u{1b}[B"),
        (press(.arrowRight), "\u{1b}[C"),
        (press(.arrowLeft), "\u{1b}[D"),
        (press(.arrowUp, .shift), "\u{1b}[1;2A"),
        (press(.arrowLeft, .control), "\u{1b}[1;5D"),
        (press(.home), "\u{1b}[H"),
        (press(.pageDown), "\u{1b}[6~"),
        (press(.f1), "\u{1b}OP"),
        (press(.f4), "\u{1b}OS"),
        (press(.f5), "\u{1b}[15~"),
        (press(.f12), "\u{1b}[24~"),
        (press(.f5, .shift), "\u{1b}[15;2~"),
    ])
    func legacyEncoding(_ event: KeyEvent, _ expected: String) throws {
        let terminal = try makeTerminal()
        #expect(try KeyEncoder().encode(event, for: terminal) == bytes(expected))
    }

    @Test(arguments: [
        (press(.a, text: "a", unshifted: "a"), "a"),
        (press(.enter), "\r"),
        (press(.c, .control, text: "c", unshifted: "c"), "\u{1b}[99;5u"),
        (press(.escape), "\u{1b}[27u"),
        (press(.arrowUp), "\u{1b}[A"),
        (press(.f5), "\u{1b}[15~"),
    ])
    func kittyEncodingWhileTheProgramAsksForIt(_ event: KeyEvent, _ expected: String) throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[>1u")
        #expect(terminal.kittyKeyboardFlags == 1)
        #expect(try KeyEncoder().encode(event, for: terminal) == bytes(expected))
    }

    @Test func kittyModeOffFallsBackToLegacy() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        let controlC = press(.c, .control, text: "c", unshifted: "c")
        terminal.write("\u{1b}[>1u")
        #expect(try encoder.encode(controlC, for: terminal) == bytes("\u{1b}[99;5u"))
        terminal.write("\u{1b}[<u")
        #expect(try encoder.encode(controlC, for: terminal) == [0x03])
        #expect(try encoder.encode(press(.escape), for: terminal) == [0x1B])
    }

    // SPEC 8.4: Option sends Alt unless a setting restores composing, since Claude Code binds
    // Meta+P, Meta+O and Meta+T.
    @Test func aNewEncoderSendsAltForEitherOption() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        #expect(encoder.optionAsAlt == .always)
        #expect(try encoder.encode(press(.p, .alt, text: "π", unshifted: "p"), for: terminal) == bytes("\u{1b}p"))
        #expect(try encoder.encode(press(.o, [.alt, .rightAlt], text: "ø", unshifted: "o"), for: terminal) == bytes("\u{1b}o"))
        #expect(try encoder.encode(press(.t, .alt, text: "†", unshifted: "t"), for: terminal) == bytes("\u{1b}t"))
    }

    @Test func optionAsAltFollowsTheSetting() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        let leftOption = press(.a, .alt, text: "å", unshifted: "a")
        let rightOption = press(.a, [.alt, .rightAlt], text: "å", unshifted: "a")

        encoder.optionAsAlt = .never
        #expect(try encoder.encode(leftOption, for: terminal) == bytes("å"))
        #expect(try encoder.encode(rightOption, for: terminal) == bytes("å"))
        encoder.optionAsAlt = .always
        #expect(try encoder.encode(leftOption, for: terminal) == bytes("\u{1b}a"))
        #expect(try encoder.encode(rightOption, for: terminal) == bytes("\u{1b}a"))
        encoder.optionAsAlt = .leftOnly
        #expect(try encoder.encode(leftOption, for: terminal) == bytes("\u{1b}a"))
        #expect(try encoder.encode(rightOption, for: terminal) == bytes("å"))
        encoder.optionAsAlt = .rightOnly
        #expect(try encoder.encode(leftOption, for: terminal) == bytes("å"))
        #expect(try encoder.encode(rightOption, for: terminal) == bytes("\u{1b}a"))

        encoder.optionAsAlt = .always
        var composed = leftOption
        composed.consumedModifiers = .alt
        #expect(try encoder.encode(composed, for: terminal) == bytes("å"))

        terminal.write("\u{1b}[>1u")
        #expect(try encoder.encode(leftOption, for: terminal) == bytes("\u{1b}[97;3u"))
    }

    @Test func liveModesChangeTheEncoding() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        #expect(try encoder.encode(press(.arrowUp), for: terminal) == bytes("\u{1b}[A"))
        terminal.write("\u{1b}[?1h")
        #expect(try encoder.encode(press(.arrowUp), for: terminal) == bytes("\u{1b}OA"))
        terminal.write("\u{1b}[?1l")
        #expect(try encoder.encode(press(.arrowUp), for: terminal) == bytes("\u{1b}[A"))
    }

    @Test func eventsWithNoOutputEncodeToNothing() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        #expect(try encoder.encode(press(.shiftLeft, .shift), for: terminal).isEmpty)
        #expect(try encoder.encode(press(.controlRight, [.control, .rightControl]), for: terminal).isEmpty)
        var release = press(.a, text: "a", unshifted: "a")
        release.action = .release
        #expect(try encoder.encode(release, for: terminal).isEmpty)
        var composing = press(.e, .alt, text: "´", unshifted: "e")
        composing.isComposing = true
        #expect(try encoder.encode(composing, for: terminal).isEmpty)
    }

    @Test func repeatsEncodeLikePresses() throws {
        let terminal = try makeTerminal()
        var event = press(.b, text: "b", unshifted: "b")
        event.action = .repeat
        #expect(try KeyEncoder().encode(event, for: terminal) == bytes("b"))
    }

    @Test func releasesAreReportedWhenTheProgramAsks() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[>3u")
        var release = press(.a, text: "a", unshifted: "a")
        release.action = .release
        #expect(try KeyEncoder().encode(release, for: terminal) == bytes("\u{1b}[97;1:3u"))
    }

    @Test func controlAndFunctionKeyTextIsIgnored() throws {
        let terminal = try makeTerminal()
        let encoder = try KeyEncoder()
        #expect(try encoder.encode(press(.c, .control, text: "\u{03}", unshifted: "c"), for: terminal) == [0x03])
        #expect(try encoder.encode(press(.arrowUp, text: "\u{F700}"), for: terminal) == bytes("\u{1b}[A"))
        #expect(try encoder.encode(press(.f5, text: "\u{F708}"), for: terminal) == bytes("\u{1b}[15~"))
        #expect(try encoder.encode(press(.enter, text: "\r"), for: terminal) == bytes("\r"))
    }

    @Test func longTextIsEncodedWhole() throws {
        let terminal = try makeTerminal()
        let text = String(repeating: "é", count: 300)
        let encoded = try KeyEncoder().encode(press(.e, text: text, unshifted: "e"), for: terminal)
        #expect(encoded == bytes(text))
    }
}

@Suite struct MouseEncoderTests {
    private let geometry = MouseGeometry(screenWidth: 200, screenHeight: 80, cellWidth: 10, cellHeight: 20)

    private func event(
        _ action: MouseAction,
        _ button: MouseButton?,
        x: Double = 15,
        y: Double = 25,
        modifiers: KeyModifiers = [],
        pressed: Bool = false
    ) -> MouseEvent {
        MouseEvent(action: action, button: button, modifiers: modifiers, x: x, y: y, isAnyButtonPressed: pressed)
    }

    @Test func nothingIsSentWithoutMouseTracking() throws {
        let terminal = try makeTerminal()
        #expect(!terminal.isMouseTrackingEnabled)
        let encoded = try MouseEncoder().encode(event(.press, .left), geometry: geometry, for: terminal)
        #expect(encoded.isEmpty)
    }

    @Test func sgrReportsPressReleaseAndWheel() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1000h\u{1b}[?1006h")
        #expect(terminal.isMouseTrackingEnabled)
        let encoder = try MouseEncoder()
        #expect(try encoder.encode(event(.press, .left), geometry: geometry, for: terminal) == bytes("\u{1b}[<0;2;2M"))
        #expect(try encoder.encode(event(.release, .left), geometry: geometry, for: terminal) == bytes("\u{1b}[<0;2;2m"))
        #expect(try encoder.encode(event(.press, .wheelUp), geometry: geometry, for: terminal) == bytes("\u{1b}[<64;2;2M"))
        #expect(try encoder.encode(event(.press, .wheelDown), geometry: geometry, for: terminal) == bytes("\u{1b}[<65;2;2M"))
        let controlRight = event(.press, .right, x: 199, y: 79, modifiers: .control)
        #expect(try encoder.encode(controlRight, geometry: geometry, for: terminal) == bytes("\u{1b}[<18;20;4M"))
    }

    @Test func x10FormatIsTheDefault() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1000h")
        let encoded = try MouseEncoder().encode(event(.press, .left), geometry: geometry, for: terminal)
        #expect(encoded == [0x1B, 0x5B, 0x4D, 32, 34, 34])
    }

    @Test func motionFollowsTheTrackingMode() throws {
        let terminal = try makeTerminal()
        let encoder = try MouseEncoder()
        terminal.write("\u{1b}[?1000h\u{1b}[?1006h")
        #expect(try encoder.encode(event(.motion, nil, x: 35), geometry: geometry, for: terminal).isEmpty)
        terminal.write("\u{1b}[?1002h")
        #expect(try encoder.encode(event(.motion, nil, x: 35), geometry: geometry, for: terminal).isEmpty)
        let drag = event(.motion, .left, x: 35, pressed: true)
        #expect(try encoder.encode(drag, geometry: geometry, for: terminal) == bytes("\u{1b}[<32;4;2M"))
        terminal.write("\u{1b}[?1003h")
        #expect(try encoder.encode(event(.motion, nil, x: 35), geometry: geometry, for: terminal) == bytes("\u{1b}[<35;4;2M"))
        terminal.write("\u{1b}[?1003l")
        #expect(try encoder.encode(event(.motion, nil, x: 35), geometry: geometry, for: terminal).isEmpty)
    }

    // xterm and Ghostty report button-event and any-event motion only when the pointer reaches a
    // new cell. The 160 by 64 pixel screen with 8 by 16 cells covers the 20 by 4 grid exactly.
    private let exact = MouseGeometry(screenWidth: 160, screenHeight: 64, cellWidth: 8, cellHeight: 16)

    private func lengths(_ encoder: MouseEncoder, _ events: [MouseEvent], on terminal: Terminal) throws -> [Int] {
        try events.map { try encoder.encode($0, geometry: exact, for: terminal).count }
    }

    @Test func motionIsReportedOnlyWhenItReachesANewCell() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1003h\u{1b}[?1006h")
        let moves = [1.0, 3, 5, 9, 9.5, 15.9, 1].map { event(.motion, nil, x: $0, y: 1) }
        #expect(try lengths(try MouseEncoder(), moves, on: terminal) == [10, 0, 0, 10, 0, 0, 10])
    }

    @Test func aDragStaysQuietUntilItLeavesThePressedCell() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1002h\u{1b}[?1006h")
        let events = [event(.press, .left, x: 1, y: 1)]
            + [3.0, 5, 9, 12].map { event(.motion, .left, x: $0, y: 1, pressed: true) }
            + [event(.release, .left, x: 12, y: 1)]
        #expect(try lengths(try MouseEncoder(), events, on: terminal) == [9, 0, 0, 10, 0, 9])
    }

    @Test func pixelReportsAreNeverFolded() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1003h\u{1b}[?1016h")
        let moves = [1.0, 3, 5].map { event(.motion, nil, x: $0, y: 1) }
        #expect(try lengths(try MouseEncoder(), moves, on: terminal).allSatisfy { $0 > 0 })
    }

    @Test func aNewGeometryTerminalOrModeReportsTheSameCellAgain() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1003h\u{1b}[?1006h")
        let encoder = try MouseEncoder()
        let move = event(.motion, nil, x: 3, y: 1)
        #expect(try encoder.encode(move, geometry: exact, for: terminal).count == 10)
        #expect(try encoder.encode(move, geometry: exact, for: terminal).isEmpty)
        let padded = MouseGeometry(screenWidth: 160, screenHeight: 64, cellWidth: 8, cellHeight: 16, paddingTop: 1)
        #expect(try encoder.encode(move, geometry: padded, for: terminal).count == 10)
        let other = try makeTerminal()
        other.write("\u{1b}[?1003h\u{1b}[?1006h")
        #expect(try encoder.encode(move, geometry: padded, for: other).count == 10)
        #expect(try encoder.encode(move, geometry: padded, for: other).isEmpty)
        other.write("\u{1b}[?1003l\u{1b}[?1002h")
        #expect(try encoder.encode(event(.motion, .left, x: 3, y: 1, pressed: true), geometry: padded, for: other).count == 10)
    }

    // The allocator hands a freed terminal's address to the next one made, which has reported nothing.
    @Test(.disabled(if: sanitizerIsLoaded, "the sanitizers hold freed memory back, so no address comes around again"))
    func aTerminalAtAFreedTerminalsAddressReportsTheSameCellAgain() throws {
        let encoder = try MouseEncoder()
        let move = event(.motion, nil, x: 3, y: 1)
        func tracking() throws -> Terminal {
            let terminal = try makeTerminal()
            terminal.write("\u{1b}[?1003h\u{1b}[?1006h")
            return terminal
        }
        func reportAndFree() throws -> ObjectIdentifier {
            let terminal = try tracking()
            #expect(try encoder.encode(move, geometry: exact, for: terminal).count == 10)
            return ObjectIdentifier(terminal)
        }
        var reused = false
        for _ in 0..<64 {
            let freed = try reportAndFree()
            let next = try tracking()
            guard ObjectIdentifier(next) == freed else { continue }
            reused = true
            #expect(try encoder.encode(move, geometry: exact, for: next).count == 10)
            break
        }
        #expect(reused, "no terminal took a freed one's address, so nothing was tested")
    }

    @Test func positionsOutsideTheScreenSendNothing() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1000h\u{1b}[?1006h")
        let encoded = try MouseEncoder().encode(event(.press, .left, x: 500, y: -5), geometry: geometry, for: terminal)
        #expect(encoded.isEmpty)
    }

    @Test func badGeometryAndPositionsAreRejected() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?1000h")
        let encoder = try MouseEncoder()
        for bad in [
            MouseGeometry(screenWidth: 200, screenHeight: 80, cellWidth: 0, cellHeight: 20),
            MouseGeometry(screenWidth: 200, screenHeight: 80, cellWidth: 10, cellHeight: -1),
            MouseGeometry(screenWidth: -1, screenHeight: 80, cellWidth: 10, cellHeight: 20),
            MouseGeometry(screenWidth: 200, screenHeight: 80, cellWidth: 10, cellHeight: 20, paddingLeft: -2),
        ] {
            #expect(throws: TerminalError.invalidArgument("geometry")) {
                try encoder.encode(event(.press, .left), geometry: bad, for: terminal)
            }
        }
        for x in [Double.nan, .infinity, -.infinity, 1e300, -1e300] {
            #expect(throws: TerminalError.invalidArgument("position")) {
                try encoder.encode(event(.press, .left, x: x), geometry: geometry, for: terminal)
            }
        }
    }
}

@Suite struct PasteAndFocusTests {
    @Test func plainPasteIsTheText() throws {
        let terminal = try makeTerminal()
        #expect(try terminal.encodePaste("hi there") == bytes("hi there"))
        #expect(try terminal.encodePaste("") == [])
    }

    @Test func unbracketedNewlinesNeedConsent() throws {
        let terminal = try makeTerminal()
        #expect(throws: TerminalError.unsafePaste) { try terminal.encodePaste("ls\nrm -rf x") }
        #expect(try terminal.encodePaste("ls\nrm", allowUnsafe: true) == bytes("ls\rrm"))
    }

    @Test func bracketedPasteWrapsTheText() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?2004h")
        #expect(try terminal.encodePaste("ls\nrm") == bytes("\u{1b}[200~ls\nrm\u{1b}[201~"))
        #expect(try terminal.encodePaste("one") == bytes("\u{1b}[200~one\u{1b}[201~"))
    }

    @Test func pastedEndMarkerCannotEscapeBracketedMode() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?2004h")
        #expect(throws: TerminalError.unsafePaste) { try terminal.encodePaste("a\u{1b}[201~b") }
        let forced = try terminal.encodePaste("a\u{1b}[201~b", allowUnsafe: true)
        #expect(forced == bytes("\u{1b}[200~a [201~b\u{1b}[201~"))
    }

    @Test func pasteNeverReachesTheReplyHandler() throws {
        let terminal = try makeTerminal()
        var replies: [UInt8] = []
        terminal.onWritePTY = { replies.append(contentsOf: $0) }
        #expect(try terminal.encodePaste("text", source: .text) == bytes("text"))
        #expect(replies.isEmpty)
        terminal.write("\u{1b}[5n")
        #expect(replies == bytes("\u{1b}[0n"))
    }

    @Test func focusReportsOnlyWhenTheProgramAsks() throws {
        let terminal = try makeTerminal()
        #expect(terminal.encodeFocus(true).isEmpty)
        terminal.write("\u{1b}[?1004h")
        #expect(terminal.encodeFocus(true) == bytes("\u{1b}[I"))
        #expect(terminal.encodeFocus(false) == bytes("\u{1b}[O"))
    }
}
