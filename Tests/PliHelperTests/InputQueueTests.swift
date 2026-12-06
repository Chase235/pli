import PliProtocol
import Testing
@testable import PliHelperCore

private func push(_ queue: inout InputQueue, _ text: String, client: UInt64? = nil, sequence: UInt64 = 0, frame: UInt32 = 0) {
    Array(text.utf8).withUnsafeBytes { queue.append($0, client: client, sequence: sequence, type: .input, frame: frame) }
}

@Suite struct InputQueueTests {
    @Test func acknowledgesInputOnlyOnceItsLastByteIsWritten() {
        var queue = InputQueue()
        push(&queue, "abc", client: 1, sequence: 1)
        push(&queue, "\u{1b}[0n")
        push(&queue, "de", client: 2, sequence: 7)
        var written: [UInt8] = []
        var done: [InputQueue.Pending] = []
        queue.write({ bytes in written += bytes.prefix(2); return 2 }, completed: { done.append($0) })
        #expect(done.isEmpty)
        queue.write({ bytes in written += bytes.prefix(3); return 3 }, completed: { done.append($0) })
        #expect(done.map(\.sequence) == [1])
        queue.write({ bytes in written += bytes; return bytes.count }, completed: { done.append($0) })
        #expect(done.map(\.sequence) == [1, 7])
        #expect(done.map(\.client) == [1, 2])
        #expect(String(decoding: written, as: UTF8.self) == "abc\u{1b}[0nde")
        #expect(queue.isEmpty)
    }

    @Test func anEmptyInputBehindQueuedBytesIsAcknowledgedAfterThem() {
        var queue = InputQueue()
        push(&queue, "abc", client: 1, sequence: 1)
        push(&queue, "", client: 1, sequence: 2)
        push(&queue, "d", client: 1, sequence: 3)
        var done: [UInt64] = []
        queue.write({ _ in 2 }, completed: { done.append($0.sequence) })
        #expect(done.isEmpty)
        queue.write({ _ in 1 }, completed: { done.append($0.sequence) })
        #expect(done == [1, 2])
        queue.write({ $0.count }, completed: { done.append($0.sequence) })
        #expect(done == [1, 2, 3])
        #expect(queue.isEmpty)
    }

    @Test func removingEverythingNamesEachInputNotYetAcknowledged() {
        var queue = InputQueue()
        push(&queue, "abc", client: 1, sequence: 1, frame: 10)
        push(&queue, "\u{1b}[0n")
        push(&queue, "de", client: 2, sequence: 7, frame: 11)
        push(&queue, "", client: 1, sequence: 8, frame: 12)
        var done: [UInt64] = []
        queue.write({ _ in 3 }, completed: { done.append($0.sequence) })
        #expect(done == [1])
        var unanswered: [InputQueue.Pending] = []
        queue.removeAll { unanswered.append($0) }
        #expect(unanswered.map(\.sequence) == [7, 8])
        #expect(unanswered.map(\.client) == [2, 1])
        #expect(unanswered.map(\.frame) == [11, 12])
        #expect(queue.isEmpty)
        var again = 0
        queue.removeAll { _ in again += 1 }
        #expect(again == 0)
    }

    @Test func aFailedWriteKeepsEverything() {
        var queue = InputQueue()
        push(&queue, "abc", client: 1, sequence: 1)
        var done = 0
        queue.write({ _ in -1 }, completed: { _ in done += 1 })
        queue.write({ _ in 0 }, completed: { _ in done += 1 })
        #expect(queue.count == 3)
        #expect(done == 0)
    }

    @Test func staysCorrectAcrossCompaction() {
        var queue = InputQueue()
        var expected: [UInt8] = []
        var written: [UInt8] = []
        var acked: [UInt64] = []
        for sequence in 1 ... 2_000 as ClosedRange<UInt64> {
            let text = String(repeating: "x", count: Int(sequence % 97) + 1)
            expected += Array(text.utf8)
            push(&queue, text, client: 9, sequence: sequence)
            queue.write({ bytes in
                let take = min(bytes.count, 50)
                written += bytes.prefix(take)
                return take
            }, completed: { acked.append($0.sequence) })
        }
        while !queue.isEmpty {
            queue.write({ bytes in written += bytes; return bytes.count }, completed: { acked.append($0.sequence) })
        }
        #expect(written == expected)
        #expect(acked == Array(1 ... 2_000))
    }
}
