import Testing
@testable import PliTerminal

private struct SplitMix {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
}

@Suite struct RobustnessTests {
    @Test func damagedSnapshotsEitherRestoreOrThrowInvalidSnapshot() throws {
        let source = try makeTerminal(columns: 40, rows: 8)
        for index in 0..<200 { source.write("\u{1b}[3\(index % 8)mline \(index)\u{1b}[0m\r\n") }
        source.write("\u{1b}]2;title\u{07}\u{1b}[?2004h\u{1b}]7;file:///tmp\u{07}\u{1b}[31")
        let original = try source.snapshot()
        var random = SplitMix(state: 42)
        var restored = 0
        for _ in 0..<600 {
            var damaged = original
            switch random.below(3) {
            case 0:
                for _ in 0...random.below(4) { damaged[random.below(damaged.count)] ^= UInt8(1 + random.below(255)) }
            case 1:
                damaged.removeLast(1 + random.below(damaged.count - 1))
            default:
                damaged.insert(UInt8(random.below(256)), at: random.below(damaged.count))
            }
            do {
                let terminal = try Terminal(snapshot: damaged, scrollbackLimitBytes: 1 << 16)
                terminal.write("mstill works\r\n")
                _ = try terminal.screenText()
                restored += 1
            } catch {
                #expect(error == .invalidSnapshot)
            }
        }
        #expect(restored < 600)
    }

    @Test func everyKeyEncodesUnderEveryProtocol() throws {
        let encoder = try KeyEncoder()
        let modifierSets: [KeyModifiers] = [[], .shift, .control, .alt, .super, [.control, .alt, .shift], [.alt, .rightAlt]]
        for setup in ["", "\u{1b}[?1h\u{1b}[?66h", "\u{1b}[>31u", "\u{1b}[>4;2m"] {
            let terminal = try makeTerminal()
            terminal.write(setup)
            for option in [OptionAsAlt.never, .always] {
                encoder.optionAsAlt = option
                for key in Key.allCases {
                    for modifiers in modifierSets {
                        for action in [KeyAction.press, .repeat, .release] {
                            let event = KeyEvent(key: key, action: action, modifiers: modifiers, text: "k", unshiftedCodepoint: "k")
                            let encoded = try encoder.encode(event, for: terminal)
                            #expect(encoded.count < 64)
                        }
                    }
                }
            }
        }
    }

    @Test func mouseEncodingNeverFailsForValidInput() throws {
        let encoder = try MouseEncoder()
        let geometry = MouseGeometry(
            screenWidth: 640, screenHeight: 480, cellWidth: 8, cellHeight: 16,
            paddingTop: 2, paddingBottom: 2, paddingLeft: 2, paddingRight: 2)
        let buttons: [MouseButton?] = [nil, .left, .right, .middle, .wheelUp, .wheelDown, .wheelLeft, .wheelRight, .back, .forward, .button10, .button11]
        let positions: [(Double, Double)] = [(0, 0), (-1, -1), (639.9, 479.9), (640, 480), (1e9, 1e9), (320.5, 7.25)]
        for setup in ["\u{1b}[?9h", "\u{1b}[?1000h", "\u{1b}[?1002h\u{1b}[?1005h", "\u{1b}[?1003h\u{1b}[?1006h", "\u{1b}[?1003h\u{1b}[?1015h", "\u{1b}[?1003h\u{1b}[?1016h"] {
            let terminal = try makeTerminal(columns: 80, rows: 30)
            terminal.write(setup)
            for button in buttons {
                for action in [MouseAction.press, .release, .motion] {
                    for (x, y) in positions {
                        let event = MouseEvent(action: action, button: button, modifiers: [.shift, .control], x: x, y: y, isAnyButtonPressed: true)
                        #expect(try encoder.encode(event, geometry: geometry, for: terminal).count < 64)
                    }
                }
            }
        }
    }

    @Test func randomBytesWithEveryHandlerSet() throws {
        let terminal = try makeTerminal(columns: 30, rows: 6)
        var replies = 0
        var events = 0
        terminal.onWritePTY = { replies += $0.count }
        terminal.onTitleChange = { _ in events += 1 }
        terminal.onWorkingDirectoryChange = { _ in events += 1 }
        terminal.onBell = { events += 1 }
        terminal.onDesktopNotification = { _ in events += 1 }
        terminal.onProgressReport = { _ in events += 1 }
        terminal.onProgramStatus = { _ in events += 1 }
        terminal.onSemanticPrompt = { _ in events += 1 }
        var random = SplitMix(state: 7)
        let fragments = [
            "\u{1b}]7501;state=working:id=", "\u{1b}]2;", "\u{1b}]7;file://x/", "\u{1b}[", "\u{1b}]133;", "\u{1b}]9;4;",
            "\u{07}", "\u{1b}\\", "\u{1b}[c", "\u{1b}[6n", "\u{1b}]7501;?\u{07}", "\u{1b}c", "é", "\u{1F600}", "\r\n", "text",
        ].map(bytes)
        for _ in 0..<20_000 {
            if random.below(4) == 0 {
                terminal.write((0..<random.below(16)).map { _ in UInt8(random.below(256)) })
            } else {
                terminal.write(fragments[random.below(fragments.count)])
            }
            if random.below(500) == 0 {
                try terminal.resize(columns: 1 + random.below(60), rows: 1 + random.below(20), cellWidthPixels: 8, cellHeightPixels: 16)
            }
        }
        terminal.write("\u{18}\u{1b}c\u{1b}[5n")
        #expect(replies > 0)
        #expect(events > 0)
        #expect(try terminal.snapshot().count > 0)
        #expect(terminal.retainedQueueBytes <= 64 << 10)
    }

    @Test func viewportAndTextExtremes() throws {
        let terminal = try makeTerminal()
        for index in 0..<100 { terminal.write("line \(index)\r\n") }
        for scroll in [ViewportScroll.rows(.min), .rows(.max), .row(.max), .prompts(.min), .prompts(.max)] {
            try terminal.scrollViewport(scroll)
        }
        #expect(try terminal.lastLines(.max).hasSuffix("line 99"))
        #expect(try terminal.lastLines(1) == "line 99")
    }

    @Test func pasteStripsEveryControlByteWhenForced() throws {
        let terminal = try makeTerminal()
        terminal.write("\u{1b}[?2004h")
        let controls = (0..<32).map { Character(Unicode.Scalar(UInt8($0))) } + ["\u{7f}"]
        let text = "a" + String(controls) + "b" + String(repeating: "z", count: 1 << 20)
        let encoded = try terminal.encodePaste(text, allowUnsafe: true)
        let inner = encoded.dropFirst(6).dropLast(6)
        #expect(Array(encoded.prefix(6)) == bytes("\u{1b}[200~"))
        #expect(Array(encoded.suffix(6)) == bytes("\u{1b}[201~"))
        #expect(!inner.contains(0x1B))
        #expect(!inner.contains(0x00))
        #expect(inner.count == text.utf8.count)
    }
}
