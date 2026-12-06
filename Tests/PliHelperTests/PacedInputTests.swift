import PliClient
import PliProtocol
import Testing
@testable import PliCLI

/// Stands in for the connection: records each frame queued and hands back its sequence.
private struct Sent {
    var frames: [(sequence: UInt64, bytes: [UInt8], frame: UInt32)] = []
    var nextFrame: UInt32 = 40

    mutating func send(_ sequence: UInt64, _ bytes: ArraySlice<UInt8>) -> UInt32 {
        frames.append((sequence, Array(bytes), nextFrame))
        nextFrame += 1
        return nextFrame - 1
    }
}

private func append(_ input: inout PacedInput, _ text: String) {
    Array(text.utf8).withUnsafeBytes { input.append($0) }
}

private func drain(_ input: inout PacedInput, _ sent: inout Sent) throws {
    try input.sendNext { sequence, bytes throws(ClientError) in sent.send(sequence, bytes) }
}

@Suite struct PacedInputTests {
    @Test func oneFrameIsInFlightAtATimeAndTheNextWaitsForItsAcknowledgement() throws {
        var input = PacedInput()
        var sent = Sent()
        append(&input, "one")
        try drain(&input, &sent)
        append(&input, "two")
        try drain(&input, &sent)
        #expect(sent.frames.map(\.bytes) == [Array("one".utf8)])
        #expect(input.undelivered == 3)
        input.acknowledged(sent.frames[0].sequence)
        try drain(&input, &sent)
        #expect(sent.frames.map(\.bytes) == [Array("one".utf8), Array("two".utf8)])
        #expect(sent.frames.map(\.sequence) == [1, 2])
        input.acknowledged(2)
        #expect(input.isSettled)
        #expect(input.undelivered == 0)
    }

    @Test func aFrameHoldsAtMostItsBoundAndRoomFollowsWhatIsHeld() throws {
        var input = PacedInput()
        var sent = Sent()
        let big = [UInt8](repeating: 7, count: PacedInput.limit)
        big.withUnsafeBytes { input.append($0) }
        #expect(input.room == 0)
        try drain(&input, &sent)
        #expect(sent.frames.first?.bytes.count == PacedInput.frameBytes)
        input.acknowledged(1)
        #expect(input.room == PacedInput.frameBytes)
        try drain(&input, &sent)
        input.acknowledged(2)
        #expect(input.room == PacedInput.limit)
        #expect(sent.frames.flatMap(\.bytes) == big)
    }

    @Test func aBusyRefusalSendsAnEmptyInputAndThenTheSameBytesAgain() throws {
        var input = PacedInput()
        var sent = Sent()
        append(&input, "abc")
        try drain(&input, &sent)
        append(&input, "def")
        input.refused(frame: sent.frames[0].frame, reason: .busy)
        try drain(&input, &sent)
        #expect(sent.frames.map(\.bytes) == [Array("abc".utf8), []])
        try drain(&input, &sent)
        #expect(sent.frames.count == 2)
        input.acknowledged(sent.frames[1].sequence)
        try drain(&input, &sent)
        #expect(sent.frames.map(\.bytes) == [Array("abc".utf8), [], Array("abcdef".utf8)])
        #expect(sent.frames.map(\.sequence) == [1, 2, 3])
        input.acknowledged(3)
        try drain(&input, &sent)
        #expect(sent.frames.count == 3)
        #expect(input.isSettled)
    }

    @Test func refusalsAndAcknowledgementsForOtherFramesChangeNothing() throws {
        var input = PacedInput()
        var sent = Sent()
        append(&input, "abc")
        try drain(&input, &sent)
        input.refused(frame: 999, reason: .busy)
        input.acknowledged(0)
        try drain(&input, &sent)
        #expect(sent.frames.count == 1)
        #expect(!input.isSettled)
    }

    @Test(arguments: [RefusalReason.exited, .role, .malformed])
    func anyOtherRefusalCountsEveryByteAsUndelivered(reason: RefusalReason) throws {
        var input = PacedInput()
        var sent = Sent()
        append(&input, "abc")
        try drain(&input, &sent)
        append(&input, "de")
        input.refused(frame: sent.frames[0].frame, reason: reason)
        #expect(input.isClosed)
        #expect(input.isSettled)
        append(&input, "f")
        try drain(&input, &sent)
        #expect(sent.frames.count == 1)
        #expect(input.undelivered == 6)
    }
}
