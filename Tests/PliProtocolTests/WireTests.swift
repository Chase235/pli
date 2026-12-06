import Foundation
import Testing
import PliProtocol

@Suite struct PrefaceTests {
    @Test func bytesArePliZeroThenMajorThenZero() {
        var out: [UInt8] = []
        Preface(major: 1).append(to: &out)
        #expect(hex(out) == "70 6c 69 00 01 00 00 00")
    }

    @Test func majorIsLittleEndian() {
        var out: [UInt8] = []
        Preface(major: 0x0302).append(to: &out)
        #expect(hex(out) == "70 6c 69 00 02 03 00 00")
    }

    @Test func defaultMajorIsTheWireMajor() {
        #expect(Preface().major == Wire.major)
        #expect(Wire.major == 1)
    }

    @Test func decodesWhatItEncodes() throws {
        var out: [UInt8] = []
        Preface(major: 7).append(to: &out)
        #expect(try Preface(decoding: out) == Preface(major: 7))
    }

    @Test func ignoresTheReservedField() throws {
        #expect(try Preface(decoding: bytes("70 6c 69 00 01 00 ff ff")).major == 1)
    }

    @Test func rejectsWrongMagic() {
        #expect(throws: FrameError.badMagic) { try Preface(decoding: bytes("50 4c 49 00 01 00 00 00")) }
        #expect(throws: FrameError.badMagic) { try Preface(decoding: bytes("70 6c 69 20 01 00 00 00")) }
    }

    @Test func rejectsShortInput() {
        #expect(throws: FrameError.truncatedPreface) { try Preface(decoding: bytes("70 6c 69 00 01 00 00")) }
        #expect(throws: FrameError.truncatedPreface) { try Preface(decoding: [UInt8]()) }
    }
}

@Suite struct FrameHeaderTests {
    @Test func layoutIsLengthTypeChannelSequenceLittleEndian() {
        var out: [UInt8] = []
        FrameHeader(length: 0x0403_0201, type: MessageType(rawValue: 0x0605), channel: 0x0807, sequence: 0x0C0B_0A09)
            .append(to: &out)
        #expect(hex(out) == "01 02 03 04 05 06 07 08 09 0a 0b 0c")
        #expect(FrameHeader.size == 12)
    }

    @Test func maxPayloadIsOneMebibyte() {
        #expect(Wire.maxPayload == 1_048_576)
    }
}

@Suite struct MessageTypeTests {
    static let pinned: [(String, UInt16)] = [
        ("Hello", 0x0001),
        ("Unsupported", 0x0002),
        ("Refused", 0x0003),
        ("Attach", 0x0101),
        ("Snapshot", 0x0102),
        ("Output", 0x0103),
        ("Input", 0x0104),
        ("InputAck", 0x0105),
        ("Resize", 0x0106),
        ("Resync", 0x0107),
        ("Close", 0x0108),
        ("Key", 0x0109),
        ("Paste", 0x010A),
        ("Focus", 0x010B),
        ("Mouse", 0x010C),
        ("Appearance", 0x010D),
        ("Event", 0x0201),
        ("State", 0x0202),
        ("Ack", 0x0203),
    ]

    @Test func codesArePinned() {
        let registry = MessageType.registry.map { ($0.name ?? "", $0.rawValue) }
        #expect(registry.map(\.0) == Self.pinned.map(\.0))
        #expect(registry.map(\.1) == Self.pinned.map(\.1))
    }

    private func protocolSection() throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(text.components(separatedBy: "\n## 7. ").dropFirst().first)
        return section.components(separatedBy: "\n## 8. ")[0]
    }

    /// Read from the table in SPEC 7.3, so a message the spec adds cannot pass a list kept by hand.
    @Test func everyMessageInTheSpecIsRegistered() throws {
        let table = try #require(try protocolSection().components(separatedBy: "\n### 7.3 ").dropFirst().first)
            .components(separatedBy: "\n### ")[0]
        let listed = table.split(separator: "\n").filter { $0.hasPrefix("| `") }.map { String($0.dropFirst(3).prefix { $0 != "`" }) }
        #expect(listed.count >= 15)
        let names = Set(MessageType.registry.compactMap(\.name))
        for name in listed {
            #expect(names.contains(name), "SPEC 7.3 lists \(name), which has no type code")
        }
    }

    @Test func everyRegisteredTypeIsInTheSpec() throws {
        let section = try protocolSection()
        for name in MessageType.registry.compactMap(\.name) {
            #expect(section.contains("`\(name)`"), "\(name) has a type code that SPEC 7 never names")
        }
    }

    @Test func codesAreUniqueAndNeverZero() {
        let codes = MessageType.registry.map(\.rawValue)
        #expect(Set(codes).count == codes.count)
        #expect(!codes.contains(0))
    }

    @Test func unknownCodesHaveNoName() {
        let unknown = MessageType(rawValue: 0x7777)
        #expect(unknown.name == nil)
        #expect(!unknown.isKnown)
        #expect(unknown.description == "0x7777")
        #expect(MessageType(rawValue: 0).name == nil)
        #expect(MessageType.hello.isKnown)
        #expect(MessageType.hello.description == "Hello")
    }
}
