import Foundation
import PliProtocol
@testable import PliUI
import Testing

@Suite struct InboundDecoderTests {
    private func stream(_ messages: [Message], preface: Bool = true) throws -> [UInt8] {
        var encoder = FrameEncoder(writesPreface: preface)
        for message in messages { try encoder.encode(message) }
        return Array(encoder.pending)
    }

    @Test func contiguousOutputArrivesAsOneRun() throws {
        var decoder = InboundDecoder()
        let bytes = try stream([
            .output(Output(offset: 10, bytes: Array("ab".utf8))),
            .output(Output(offset: 12, bytes: Array("cd".utf8))),
            .inputAck(sequence: 3),
            .output(Output(offset: 14, bytes: Array("e".utf8))),
            .output(Output(offset: 20, bytes: Array("z".utf8))),
        ])
        let batch = decoder.receive(bytes[...])
        #expect(batch.messages == [
            .output(offset: 10, bytes: Array("abcd".utf8)),
            .inputAck(3),
            .output(offset: 14, bytes: Array("e".utf8)),
            .output(offset: 20, bytes: Array("z".utf8)),
        ])
        #expect(batch.payloadBytes == 6)
        #expect(batch.replies.isEmpty)
        #expect(batch.failure == nil)
    }

    @Test func framesSplitAcrossReadsComeOutWhole() throws {
        var decoder = InboundDecoder()
        let bytes = try stream([.hello(Hello(build: "h")), .resync, .output(Output(offset: 0, bytes: [1, 2, 3]))])
        var messages: [Inbound] = []
        for byte in bytes {
            messages += decoder.receive([byte][...]).messages
        }
        #expect(messages == [.hello(Hello(build: "h")), .resync, .output(offset: 0, bytes: [1, 2, 3])])
    }

    @Test func snapshotDataIsCopiedOutOfTheStream() throws {
        var decoder = InboundDecoder()
        let chunk = SnapshotChunk(format: .vtReplay, offset: 7, index: 0, isLast: true, data: Array("screen".utf8))
        let batch = decoder.receive(try stream([.snapshot(chunk)])[...])
        #expect(batch.messages == [.snapshot(SnapshotPiece(format: .vtReplay, offset: 7, index: 0, isLast: true, data: Array("screen".utf8)))])
        #expect(batch.payloadBytes == 6)
    }

    @Test func anUnknownTypeIsAnsweredAndTheStreamGoesOn() throws {
        var decoder = InboundDecoder()
        var bytes = try stream([.hello(Hello(build: "h"))])
        FrameHeader(length: 2, type: MessageType(rawValue: 0x0777), channel: 0, sequence: 9).append(to: &bytes)
        bytes += [0, 0]
        bytes += try stream([.resync], preface: false)
        let batch = decoder.receive(bytes[...])
        #expect(batch.messages == [.hello(Hello(build: "h")), .resync])
        #expect(batch.replies == [.unsupported(Unsupported(type: MessageType(rawValue: 0x0777), sequence: 9))])
    }

    @Test func aMalformedPayloadIsRefusedAndTheStreamGoesOn() throws {
        var decoder = InboundDecoder()
        var bytes = try stream([])
        FrameHeader(length: 1, type: .state, channel: 0, sequence: 4).append(to: &bytes)
        bytes += [0x7B]
        let batch = decoder.receive(bytes[...])
        #expect(batch.messages.isEmpty)
        #expect(batch.replies == [.refused(Refused(type: .state, sequence: 4, reason: .malformed))])
        #expect(batch.failure == nil)
    }

    @Test func lostFramingEndsTheStream() {
        var decoder = InboundDecoder()
        let batch = decoder.receive(Array("HTTP/1.1 200 OK".utf8)[...])
        #expect(batch.failure == .badMagic)
        #expect(decoder.receive([0x70][...]).failure == .badMagic)
    }

    @Test func clientFramesFromAHelperAreIgnored() throws {
        var decoder = InboundDecoder()
        let batch = decoder.receive(try stream([.input(Input(sequence: 1, bytes: [1])), .close, .resize(try gridSize(2, 2))])[...])
        #expect(batch.messages.isEmpty)
        #expect(batch.replies.count == 3)
    }
}
