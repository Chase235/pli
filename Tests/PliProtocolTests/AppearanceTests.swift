import Foundation
import Testing
import PliProtocol

private func color(_ hex: UInt32) -> TerminalColors.Color {
    TerminalColors.Color(
        red: UInt8(truncatingIfNeeded: hex >> 16), green: UInt8(truncatingIfNeeded: hex >> 8),
        blue: UInt8(truncatingIfNeeded: hex))
}

private func terminalColors(
    _ scheme: TerminalColors.Scheme, text: UInt32, surface: UInt32, selection: UInt32, palette: [UInt32]
) throws -> TerminalColors {
    try #require(TerminalColors(
        scheme: scheme, foreground: color(text), background: color(surface), cursor: color(text),
        selection: color(selection), palette: palette.map(color)))
}

func graphite() throws -> TerminalColors {
    try terminalColors(
        .dark, text: 0xECE7E0, surface: 0x1A1917, selection: 0x383530,
        palette: [
            0x0C0B09, 0xBB7365, 0x8FB593, 0xAB7A07, 0x7EA6CF, 0xC28FB0, 0x65AFB7, 0xD5D0C8,
            0x78736C, 0xCF8576, 0xA1C8A6, 0xCD7D09, 0x90B8E3, 0xD6A2C3, 0x78C3CA, 0xECE7E0,
        ])
}

func day() throws -> TerminalColors {
    try terminalColors(
        .light, text: 0x38342F, surface: 0xF6F1EA, selection: 0xD4CDC2,
        palette: [
            0xE8E1D7, 0x7A3528, 0x497850, 0x8A6419, 0x416F9E, 0x8E567C, 0x29777E, 0x4B4741,
            0x807B73, 0x682418, 0x386640, 0x755411, 0x305E8B, 0x7C456B, 0x10656D, 0x38342F,
        ])
}

private let graphiteJSON = ##"{"background":"#1a1917","cursor":"#ece7e0","foreground":"#ece7e0","##
    + ##""palette":["#0c0b09","#bb7365","#8fb593","#ab7a07","#7ea6cf","#c28fb0","#65afb7","#d5d0c8","##
    + ##""#78736c","#cf8576","#a1c8a6","#cd7d09","#90b8e3","#d6a2c3","#78c3ca","#ece7e0"],"##
    + ##""scheme":"dark","selection":"#383530"}"##

private func payload(of colors: TerminalColors) throws -> String {
    var encoder = FrameEncoder(writesPreface: false)
    try encoder.encode(colors)
    return String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
}

private func frame(_ payload: [UInt8], type: MessageType = .appearance) -> Frame {
    Frame(header: FrameHeader(length: UInt32(payload.count), type: type, channel: 0, sequence: 6), payload: payload[...])
}

private func frame(json: String, type: MessageType = .appearance) -> Frame {
    frame(Array(json.utf8), type: type)
}

/// The graphite payload as a JSON object, to break one piece at a time.
private func graphiteObject() throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: Data(graphiteJSON.utf8)) as? [String: Any])
}

private func json(_ object: Any) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]), as: UTF8.self)
}

private func expectMalformed(_ frame: Frame, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
    do {
        let read = try TerminalColors(decoding: frame)
        Issue.record("accepted \(read): \(comment?.rawValue ?? "")", sourceLocation: sourceLocation)
    } catch {
        guard case .malformed(let type, let detail) = error else {
            Issue.record("wrong error \(error): \(comment?.rawValue ?? "")", sourceLocation: sourceLocation)
            return
        }
        #expect(type == .appearance, comment, sourceLocation: sourceLocation)
        #expect(!detail.isEmpty, comment, sourceLocation: sourceLocation)
    }
}

private func brokenColors() -> [Any] {
    [
        "#fff", "ece7e0", "#ece7e", "#ece7e00", "#gggggg", "#+12345", "#-12345", " #ece7e0", "#ece7e0 ", "", "#",
        "#ＥＣＥ７Ｅ０", "#ece7e\u{0}", "rgb:ec/e7/e0", 15_527_904, true, NSNull(), ["#ece7e0"],
    ]
}

@Suite struct AppearanceTests {
    @Test func takesTheCodeAfterMouse() {
        #expect(MessageType.appearance.rawValue == 0x010D)
        #expect(MessageType.appearance.name == "Appearance")
        #expect(MessageType.registry.contains(.appearance))
    }

    @Test(arguments: [0, 7, 0xFFFF] as [UInt16])
    func roundTripsThroughTheWire(channel: UInt16) throws {
        for sent in [try graphite(), try day()] {
            var encoder = FrameEncoder()
            try encoder.encode(sent, channel: channel)
            let frames = try decodeAll(Array(encoder.pending), chunks: [3, 5, 64])
            try #require(frames.count == 1)
            #expect(frames[0].header.type == .appearance)
            #expect(frames[0].header.channel == channel)
            #expect(try TerminalColors(decoding: frames[0]) == sent)
        }
    }

    @Test func sharesAStreamWithMessages() throws {
        var encoder = FrameEncoder()
        try encoder.encode(.hello(Hello(build: "pli 0.1.0", role: .interactive)))
        try encoder.encode(graphite())
        try encoder.encode(.attach(Attach()))
        try encoder.encode(day())
        let frames = try decodeAll(Array(encoder.pending), chunks: [1, 2, 3, 500])
        #expect(frames.map(\.header.type) == [.hello, .appearance, .attach, .appearance])
        #expect(frames.map(\.header.sequence) == [0, 1, 2, 3])
        #expect(try TerminalColors(decoding: frames[1]) == graphite())
        #expect(try TerminalColors(decoding: frames[3]) == day())
        #expect(try Message(decoding: frames[2]) == .attach(Attach()))
    }

    @Test func goldenJSON() throws {
        #expect(try payload(of: graphite()) == graphiteJSON)
        #expect(try payload(of: day()).contains(##""scheme":"light","selection":"#d4cdc2"}"##))
    }

    @Test func thePaletteHoldsSixteenColors() {
        let gray = color(0x808080)
        func make(_ count: Int) -> TerminalColors? {
            TerminalColors(
                scheme: .dark, foreground: gray, background: gray, cursor: gray, selection: gray,
                palette: Array(repeating: gray, count: count))
        }
        #expect(TerminalColors.paletteCount == 16)
        #expect(make(16)?.palette.count == 16)
        for count in [0, 1, 15, 17, 256] {
            #expect(make(count) == nil, "\(count) colors")
        }
    }

    @Test func colorsReadInEitherCaseAndWriteLowercase() throws {
        let shouted = graphiteJSON.replacingOccurrences(of: "#ece7e0", with: "#ECE7E0")
            .replacingOccurrences(of: "#cd7d09", with: "#Cd7D09")
        #expect(try TerminalColors(decoding: frame(json: shouted)) == graphite())
        #expect(color(0xECE7E0).description == "#ece7e0")
        #expect(color(0x000000).description == "#000000")
        #expect(color(0x0A0B0C).description == "#0a0b0c")
        #expect(color(0xFFFFFF).description == "#ffffff")
    }

    @Test func readsKeysANewerAppAdds() throws {
        let newer = String(graphiteJSON.dropLast()) + ##","name":"Graphite","future":{"x":[1,2]}}"##
        #expect(try TerminalColors(decoding: frame(json: newer)) == graphite())
    }

    @Test func aFrameOfAnotherTypeIsNotAnAppearance() {
        #expect(throws: MessageError.unknownType(.hello)) {
            try TerminalColors(decoding: frame(json: graphiteJSON, type: .hello))
        }
        #expect(throws: MessageError.unknownType(MessageType(rawValue: 0x010E))) {
            try TerminalColors(decoding: frame(json: graphiteJSON, type: MessageType(rawValue: 0x010E)))
        }
    }

    @Test(arguments: ["scheme", "foreground", "background", "cursor", "selection", "palette"])
    func everyKeyIsNeeded(key: String) throws {
        var object = try graphiteObject()
        object[key] = nil
        expectMalformed(frame(json: try json(object)), "without \(key)")
    }

    @Test(arguments: ["foreground", "background", "cursor", "selection"])
    func aBrokenColorIsMalformed(key: String) throws {
        for broken in brokenColors() {
            var object = try graphiteObject()
            object[key] = broken
            expectMalformed(frame(json: try json(object)), "\(key) \(broken)")
        }
    }

    @Test func aBrokenPaletteColorIsMalformed() throws {
        for broken in brokenColors() {
            var object = try graphiteObject()
            var palette = try #require(object["palette"] as? [Any])
            palette[9] = broken
            object["palette"] = palette
            expectMalformed(frame(json: try json(object)), "palette \(broken)")
        }
    }

    @Test(arguments: [0, 1, 15, 17, 256])
    func aPaletteOfAnotherSizeIsMalformed(count: Int) throws {
        var object = try graphiteObject()
        object["palette"] = Array(repeating: "#808080", count: count)
        expectMalformed(frame(json: try json(object)), "\(count) colors")
    }

    @Test func aSchemeOtherThanDarkOrLightIsMalformed() throws {
        for broken in ["Dark", "LIGHT", "dim", "", 1, NSNull(), ["dark"]] as [Any] {
            var object = try graphiteObject()
            object["scheme"] = broken
            expectMalformed(frame(json: try json(object)), "scheme \(broken)")
        }
    }

    @Test(arguments: ["", "{", "[]", "null", "1", #""dark""#, "{}", ##"{"palette":"#ece7e0"}"##])
    func aPayloadThatIsNotAnAppearanceIsMalformed(payload: String) {
        expectMalformed(frame(json: payload), "\(payload)")
    }

    @Test(arguments: OtherEncoding.allCases)
    func aPayloadReadsOnlyAsUTF8WithoutAByteOrderMark(encoding: OtherEncoding) {
        expectMalformed(frame(encoding.bytes(of: graphiteJSON)), "\(encoding)")
    }

    @Test func invalidUTF8IsMalformedEvenInAValueANewerAppAdds() throws {
        let head = Array(graphiteJSON.dropLast().utf8) + Array(#","future":""#.utf8)
        let tail = Array(#""}"#.utf8)
        #expect(try TerminalColors(decoding: frame(head + Array("é🧵".utf8) + tail)) == graphite())
        for broken: [UInt8] in [[0xC0, 0x80], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE2, 0x82], [0x80], [0xFF]] {
            expectMalformed(frame(head + broken + tail), "\(hex(broken))")
        }
    }
}

@Suite struct AppearanceUnsupportedTests {
    /// Stands for a helper built before Appearance, which reads every frame as a Message.
    @Test func aPeerThatReadsOnlyMessagesAnswersUnsupportedAndReadsOn() throws {
        var app = FrameEncoder()
        try app.encode(.hello(Hello(build: "pli 0.1.0", role: .interactive)))
        try app.encode(graphite())
        try app.encode(.ack(Ack(revision: 4)))

        var replies = FrameEncoder()
        var handled: [Message] = []
        for frame in try decodeAll(Array(app.pending), chunks: [5, 9, 17, 100]) {
            do {
                handled.append(try Message(decoding: frame))
            } catch .unknownType {
                try replies.encode(.unsupported(Unsupported(replyingTo: frame.header)))
            } catch {
                Issue.record("unexpected \(error)")
            }
        }
        #expect(handled == [.hello(Hello(build: "pli 0.1.0", role: .interactive)), .ack(Ack(revision: 4))])
        let reply = try #require(try decodeAll(Array(replies.pending), chunks: [64]).first)
        #expect(try Message(decoding: reply) == .unsupported(Unsupported(type: .appearance, sequence: 1)))
    }
}

@Suite struct AppearanceFuzzTests {
    /// Each piece of a document is valid, broken, or missing at random, and extra keys come and go. The document
    /// decodes to exactly the appearance it spells when every piece is valid, and is malformed otherwise.
    @Test(arguments: 0 ..< 200)
    func nearlyValidDocumentsDecodeOnlyWhenWhole(seed: Int) throws {
        var rng = SeededGenerator(seed: UInt64(seed) &* 0x010D &+ 0xA77E)
        var object: [String: Any] = [:]
        var whole = true

        func pick<T>(_ values: [T]) -> T? { values.randomElement(using: &rng) }
        func validColor() -> (String, TerminalColors.Color) {
            let value = UInt32.random(in: 0 ... 0xFF_FFFF, using: &rng)
            let digits = String(value, radix: 16)
            let text = "#" + String(repeating: "0", count: 6 - digits.count) + digits
            return (Bool.random(using: &rng) ? text.uppercased() : text, color(value))
        }
        func place(_ key: String, valid: Any, broken: [Any]) {
            switch Int.random(in: 0 ..< 20, using: &rng) {
            case 0:
                whole = false
            case 1, 2:
                whole = false
                object[key] = pick(broken)
            default:
                object[key] = valid
            }
        }

        let scheme = pick(TerminalColors.Scheme.allCases) ?? .dark
        place("scheme", valid: scheme.rawValue, broken: ["Dark", "dim", "", 0, NSNull()])
        var colors: [TerminalColors.Color] = []
        for key in ["foreground", "background", "cursor", "selection"] {
            let (text, value) = validColor()
            colors.append(value)
            place(key, valid: text, broken: brokenColors())
        }
        let entries = (0 ..< 16).map { _ in validColor() }
        var broken: [Any] = [Array(entries.prefix(15).map(\.0)), entries.map(\.0) + ["#000000"], [] as [Any], "#000000", NSNull()]
        if let bad = pick(brokenColors()) {
            var damaged: [Any] = entries.map(\.0)
            damaged[Int.random(in: 0 ..< 16, using: &rng)] = bad
            broken.append(damaged)
        }
        place("palette", valid: entries.map(\.0), broken: broken)
        for index in 0 ..< Int.random(in: 0 ... 3, using: &rng) {
            object["extra\(index)"] = pick([1, "x", [1, 2], ["deep": ["a"]], NSNull()] as [Any])
        }

        let sent = frame(json: try json(object))
        if whole {
            let expected = try #require(TerminalColors(
                scheme: scheme, foreground: colors[0], background: colors[1], cursor: colors[2], selection: colors[3],
                palette: entries.map(\.1)))
            #expect(try TerminalColors(decoding: sent) == expected)
        } else {
            expectMalformed(sent, "seed \(seed)")
        }
    }

    /// A valid payload with bytes damaged at random never traps. What still decodes writes back to itself, and
    /// the rest is malformed.
    @Test(arguments: 0 ..< 200)
    func damagedPayloadsAreReadOrRefused(seed: Int) throws {
        var rng = SeededGenerator(seed: UInt64(seed) &+ 0xC010)
        let alphabet = Array(##"#0123456789abcdefABCDEFgxz",:[]{} \+-.e"##.utf8)
        var bytes = Array(try payload(of: Bool.random(using: &rng) ? graphite() : day()).utf8)
        for _ in 0 ..< Int.random(in: 1 ... 6, using: &rng) {
            let at = Int.random(in: 0 ..< bytes.count, using: &rng)
            switch Int.random(in: 0 ..< 4, using: &rng) {
            case 0: bytes[at] = alphabet.randomElement(using: &rng) ?? 0
            case 1: bytes.remove(at: at)
            case 2: bytes.insert(alphabet.randomElement(using: &rng) ?? 0, at: at)
            default: bytes[at] = UInt8.random(in: 0 ... 255, using: &rng)
            }
            if bytes.isEmpty { break }
        }

        let read: TerminalColors
        do {
            read = try TerminalColors(decoding: frame(bytes))
        } catch {
            guard case .malformed(let type, let detail) = error else {
                Issue.record("wrong error \(error)")
                return
            }
            #expect(type == .appearance)
            #expect(!detail.isEmpty)
            return
        }
        #expect(read.palette.count == TerminalColors.paletteCount)
        #expect(try TerminalColors(decoding: frame(Array(payload(of: read).utf8))) == read)
    }
}
