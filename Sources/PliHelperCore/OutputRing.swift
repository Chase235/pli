/// The newest output bytes, so a client that reconnects inside them gets only what it missed.
/// `endOffset` counts every byte ever appended.
struct OutputRing: ~Copyable {
    let capacity: Int
    private(set) var endOffset: UInt64 = 0
    private let storage: UnsafeMutableRawBufferPointer

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        storage = .allocate(byteCount: self.capacity, alignment: 16)
    }

    deinit {
        storage.deallocate()
    }

    var startOffset: UInt64 { endOffset - min(endOffset, UInt64(capacity)) }

    func contains(_ offset: UInt64) -> Bool {
        offset >= startOffset && offset <= endOffset
    }

    mutating func append(_ bytes: UnsafeRawBufferPointer) {
        guard !bytes.isEmpty else { return }
        let kept = min(bytes.count, capacity)
        var source = UnsafeRawBufferPointer(rebasing: bytes[(bytes.count - kept)...])
        var position = Int((endOffset &+ UInt64(bytes.count - kept)) % UInt64(capacity))
        while !source.isEmpty {
            let piece = min(source.count, capacity - position)
            UnsafeMutableRawBufferPointer(rebasing: storage[position ..< position + piece])
                .copyMemory(from: UnsafeRawBufferPointer(rebasing: source[..<piece]))
            source = UnsafeRawBufferPointer(rebasing: source[piece...])
            position = (position + piece) % capacity
        }
        endOffset &+= UInt64(bytes.count)
    }

    /// Calls `body` with the bytes from `offset` to the end, in at most two pieces, and returns true.
    /// Returns false, without calling `body`, when the ring no longer holds or never held `offset`.
    func withBytes(from offset: UInt64, _ body: (UnsafeRawBufferPointer) -> Void) -> Bool {
        guard contains(offset) else { return false }
        let length = Int(endOffset - offset)
        guard length > 0 else { return true }
        let start = Int(offset % UInt64(capacity))
        let first = min(length, capacity - start)
        body(UnsafeRawBufferPointer(rebasing: storage[start ..< start + first]))
        if first < length {
            body(UnsafeRawBufferPointer(rebasing: storage[0 ..< length - first]))
        }
        return true
    }
}
