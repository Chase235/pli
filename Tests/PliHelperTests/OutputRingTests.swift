import Testing
@testable import PliHelperCore

private func gap(_ ring: borrowing OutputRing, from offset: UInt64) -> [UInt8]? {
    var bytes: [UInt8] = []
    let found = ring.withBytes(from: offset) { bytes += $0 }
    return found ? bytes : nil
}

private func append(_ ring: inout OutputRing, _ bytes: [UInt8]) {
    bytes.withUnsafeBytes { ring.append($0) }
}

@Suite struct OutputRingTests {
    @Test func holdsEverythingUntilItWraps() {
        var ring = OutputRing(capacity: 8)
        append(&ring, [1, 2, 3])
        let (end, start) = (ring.endOffset, ring.startOffset)
        #expect(end == 3)
        #expect(start == 0)
        #expect(gap(ring, from: 0) == [1, 2, 3])
        #expect(gap(ring, from: 2) == [3])
        #expect(gap(ring, from: 3) == [])
    }

    @Test func keepsTheNewestBytesAcrossTheSeam() {
        var ring = OutputRing(capacity: 8)
        append(&ring, Array(0 ..< 6))
        append(&ring, Array(6 ..< 11))
        let (end, start) = (ring.endOffset, ring.startOffset)
        #expect(end == 11)
        #expect(start == 3)
        #expect(gap(ring, from: 3) == Array(3 ..< 11))
        #expect(gap(ring, from: 7) == Array(7 ..< 11))
        #expect(gap(ring, from: 2) == nil)
    }

    @Test func aWriteLargerThanTheRingKeepsItsTail() {
        var ring = OutputRing(capacity: 4)
        append(&ring, [9])
        append(&ring, Array(0 ..< 10))
        let end = ring.endOffset
        #expect(end == 11)
        #expect(gap(ring, from: 7) == [6, 7, 8, 9])
        #expect(gap(ring, from: 6) == nil)
    }

    @Test func refusesOffsetsAheadOfTheOutput() {
        var ring = OutputRing(capacity: 4)
        append(&ring, [1, 2])
        #expect(gap(ring, from: 3) == nil)
        let ahead = ring.contains(3)
        let atTheEnd = ring.contains(2)
        #expect(!ahead)
        #expect(atTheEnd)
    }

    @Test func manyWritesMatchAPlainCopyOfTheTail() {
        var ring = OutputRing(capacity: 1000)
        var all: [UInt8] = []
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 500 {
            let chunk = (0 ..< Int.random(in: 0 ... 700, using: &generator)).map { _ in UInt8.random(in: 0 ... 255, using: &generator) }
            all += chunk
            append(&ring, chunk)
            let offset = UInt64(max(0, all.count - Int.random(in: 0 ... 1000, using: &generator)))
            #expect(gap(ring, from: offset) == Array(all[Int(offset)...]))
        }
    }
}
