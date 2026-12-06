import Foundation
import Testing
import PliProtocol

private func payload(_ message: Message) throws -> String {
    var encoder = FrameEncoder(writesPreface: false)
    try encoder.encode(message)
    return String(decoding: encoder.pending.dropFirst(FrameHeader.size), as: UTF8.self)
}

private func decode(_ type: MessageType, _ json: String) throws(MessageError) -> Message {
    let bytes = Array(json.utf8)
    return try Message(decoding: Frame(header: FrameHeader(length: UInt32(bytes.count), type: type, channel: 0, sequence: 1), payload: bytes[...]))
}

private let geometry = MouseInput.Geometry(screenWidth: 640, screenHeight: 480, cellWidth: 8, cellHeight: 16)

@Suite struct InputMessageTests {
    @Test func typesHaveTheirCodesAndNames() {
        #expect(MessageType.key.rawValue == 0x0109 && MessageType.key.name == "Key")
        #expect(MessageType.paste.rawValue == 0x010A && MessageType.paste.name == "Paste")
        #expect(MessageType.focus.rawValue == 0x010B && MessageType.focus.name == "Focus")
        #expect(MessageType.mouse.rawValue == 0x010C && MessageType.mouse.name == "Mouse")
    }

    @Test func keyGoldenJSON() throws {
        let key = KeyInput(sequence: 3, key: 20, action: .press, modifiers: .shift, text: "A", unshiftedCodepoint: "a")
        #expect(try payload(.key(key))
            == #"{"action":"press","composing":false,"key":20,"modifiers":1,"optionAsAlt":"always","sequence":3,"text":"A","unshifted":97}"#)
    }

    @Test func keyReadsWhatAPlainClientLeavesOut() throws {
        let message = try decode(.key, #"{"sequence":1,"key":58,"action":"press","future":true}"#)
        #expect(message == .key(KeyInput(sequence: 1, key: 58, action: .press)))
        guard case .key(let key) = message else { return }
        #expect(key.modifiers == [] && key.consumedModifiers == nil && key.text.isEmpty)
        #expect(key.unshiftedCodepoint == nil && !key.isComposing && key.optionAsAlt == .always)
    }

    @Test func modifierBitsANewerPeerSendsAreDropped() throws {
        let message = try decode(.key, #"{"sequence":1,"key":20,"action":"press","modifiers":65535,"consumedModifiers":65535}"#)
        guard case .key(let key) = message else {
            Issue.record("not a key")
            return
        }
        #expect(key.modifiers == .all && key.consumedModifiers == .all)
        #expect(InputModifiers.all.rawValue == 0x3FF)
    }

    @Test func modifierBitsMatchTheTerminalLibrary() {
        let bits: [InputModifiers] = [.shift, .control, .alt, .super, .capsLock, .numLock, .rightShift, .rightControl, .rightAlt, .rightSuper]
        #expect(bits.map(\.rawValue) == (0 ..< 10).map { UInt16(1) << $0 })
    }

    @Test func keyTextAtItsLimitReads() throws {
        let text = String(repeating: "é", count: KeyInput.maxTextBytes / 2)
        let key = KeyInput(sequence: 1, key: 20, action: .press, text: text)
        #expect(try decode(.key, payload(.key(key))) == .key(key))
    }

    @Test func pasteTextIsNeverCut() throws {
        let text = String(repeating: "pli pastes this whole line, controls and all \u{1}\u{1B}[201~\n", count: 4000)
        let paste = PasteInput(sequence: 9, text: text)
        let json = try payload(.paste(paste))
        #expect(try decode(.paste, json) == .paste(paste))
        #expect(json.contains(#""source":"clipboard""#) && json.contains(#""allowUnsafe":false"#))
    }

    @Test func pasteReadsDefaults() throws {
        #expect(try decode(.paste, #"{"sequence":2,"text":"hi"}"#) == .paste(PasteInput(sequence: 2, text: "hi")))
    }

    @Test func focusGoldenJSON() throws {
        #expect(try payload(.focus(FocusChange(focused: false))) == #"{"focused":false}"#)
    }

    @Test func mouseGoldenJSON() throws {
        let mouse = MouseInput(action: .release, button: .wheelDown, modifiers: .control, x: 12.5, y: 3, geometry: geometry)
        let expected = #"{"action":"release","anyButtonPressed":false,"button":"wheelDown","#
            + #""geometry":{"cellHeight":16,"cellWidth":8,"paddingBottom":0,"paddingLeft":0,"paddingRight":0,"paddingTop":0,"screenHeight":480,"screenWidth":640},"#
            + #""modifiers":2,"x":12.5,"y":3}"#
        #expect(try payload(.mouse(mouse)) == expected)
    }

    @Test func mouseReadsDefaults() throws {
        let json = #"{"action":"motion","x":1,"y":2,"geometry":{"screenWidth":10,"screenHeight":10,"cellWidth":1,"cellHeight":1}}"#
        let expected = MouseInput(
            action: .motion, button: nil, x: 1, y: 2,
            geometry: MouseInput.Geometry(screenWidth: 10, screenHeight: 10, cellWidth: 1, cellHeight: 1))
        #expect(try decode(.mouse, json) == .mouse(expected))
    }

    @Test(arguments: [
        (MessageType.key, #"{"key":20,"action":"press"}"#),
        (.key, #"{"sequence":1,"action":"press"}"#),
        (.key, #"{"sequence":1,"key":-1,"action":"press"}"#),
        (.key, #"{"sequence":1,"key":20,"action":"hold"}"#),
        (.key, #"{"sequence":1,"key":20,"action":"press","unshifted":55296}"#),
        (.key, #"{"sequence":1,"key":20,"action":"press","unshifted":1114112}"#),
        (.key, #"{"sequence":1,"key":20,"action":"press","optionAsAlt":"sometimes"}"#),
        (.key, #"{"sequence":1,"key":20,"action":"press","modifiers":-1}"#),
        (.paste, #"{"sequence":1}"#),
        (.paste, #"{"text":"x"}"#),
        (.paste, #"{"sequence":1,"text":"x","source":"drop"}"#),
        (.focus, #"{}"#),
        (.focus, #"{"focused":"yes"}"#),
        (.mouse, #"{"action":"press","x":1,"y":1}"#),
        (.mouse, #"{"action":"drag","x":1,"y":1,"geometry":{"screenWidth":1,"screenHeight":1,"cellWidth":1,"cellHeight":1}}"#),
        (.mouse, #"{"action":"press","button":"thumb","x":1,"y":1,"geometry":{"screenWidth":1,"screenHeight":1,"cellWidth":1,"cellHeight":1}}"#),
        (.mouse, #"{"action":"press","x":"left","y":1,"geometry":{"screenWidth":1,"screenHeight":1,"cellWidth":1,"cellHeight":1}}"#),
        (.mouse, #"{"action":"press","x":1,"y":1,"geometry":{"screenWidth":1,"screenHeight":1,"cellWidth":0,"cellHeight":1}}"#),
        (.mouse, #"{"action":"press","x":1,"y":1,"geometry":{"screenWidth":0,"screenHeight":1,"cellWidth":1,"cellHeight":1}}"#),
        (.mouse, #"{"action":"press","x":1,"y":1,"geometry":{"screenWidth":1,"screenHeight":1,"cellWidth":1,"cellHeight":1,"paddingTop":-1}}"#),
    ])
    func malformedInputPayloadsAreTyped(type: MessageType, json: String) {
        do {
            _ = try decode(type, json)
            Issue.record("accepted \(json)")
        } catch {
            guard case .malformed(let reportedType, let detail) = error else {
                Issue.record("wrong error \(error)")
                return
            }
            #expect(reportedType == type)
            #expect(!detail.isEmpty)
        }
    }

    @Test func keyTextOverItsLimitIsMalformed() {
        let text = String(repeating: "a", count: KeyInput.maxTextBytes + 1)
        let json = #"{"sequence":1,"key":20,"action":"press","text":""# + text + #""}"#
        #expect(throws: MessageError.self) { try decode(.key, json) }
    }

    @Test func unsafePasteHasItsOwnRefusal() {
        #expect(RefusalReason.unsafePaste.rawValue == "unsafe-paste")
    }
}
