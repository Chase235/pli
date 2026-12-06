import GhosttyVt

extension GhosttyString {
    var string: String {
        guard let ptr, len > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: len), as: UTF8.self)
    }
}

enum ByteSink {
    static let append: GhosttyWriterFn = { userdata, data, length in
        guard let userdata, let data else { return false }
        let output = userdata.assumingMemoryBound(to: [UInt8].self)
        output.pointee.append(contentsOf: UnsafeBufferPointer(start: data, count: length))
        return true
    }

    static func collect(_ body: (GhosttyWriter) -> GhosttyResult) -> (GhosttyResult, [UInt8]) {
        var output: [UInt8] = []
        let result = withUnsafeMutablePointer(to: &output) { pointer in
            body(GhosttyWriter(write: append, userdata: UnsafeMutableRawPointer(pointer)))
        }
        return (result, output)
    }
}

/// Fills one buffer of a fixed size from a writer and hands it over each time it is full.
final class PieceSink {
    private let storage: UnsafeMutableRawBufferPointer
    private var filled = 0
    private let deliver: (UnsafeRawBufferPointer) -> Void

    init(size: Int, deliver: @escaping (UnsafeRawBufferPointer) -> Void) {
        storage = .allocate(byteCount: size, alignment: 16)
        self.deliver = deliver
    }

    deinit {
        storage.deallocate()
    }

    var writer: GhosttyWriter {
        GhosttyWriter(write: Self.write, userdata: Unmanaged.passUnretained(self).toOpaque())
    }

    func append(_ bytes: UnsafeRawBufferPointer) {
        var rest = bytes
        while !rest.isEmpty {
            let taken = min(storage.count - filled, rest.count)
            UnsafeMutableRawBufferPointer(rebasing: storage[filled ..< filled + taken]).copyMemory(from: UnsafeRawBufferPointer(rebasing: rest[..<taken]))
            filled += taken
            rest = UnsafeRawBufferPointer(rebasing: rest[taken...])
            if filled == storage.count {
                deliver(UnsafeRawBufferPointer(storage))
                filled = 0
            }
        }
    }

    func append(_ bytes: [UInt8]) {
        bytes.withUnsafeBytes { append($0) }
    }

    func finish() {
        guard filled > 0 else { return }
        deliver(UnsafeRawBufferPointer(rebasing: storage[..<filled]))
        filled = 0
    }

    private static let write: GhosttyWriterFn = { userdata, data, length in
        guard let userdata, let data else { return false }
        Unmanaged<PieceSink>.fromOpaque(userdata).takeUnretainedValue().append(UnsafeRawBufferPointer(start: data, count: length))
        return true
    }
}

// One allocation of the exact size, where appending would grow by doubling and keep the slack.
func joined(_ pieces: [[UInt8]]) -> [UInt8] {
    let total = pieces.reduce(0) { $0 + $1.count }
    return [UInt8](unsafeUninitializedCapacity: total) { buffer, count in
        for piece in pieces {
            piece.withUnsafeBufferPointer { source in
                guard let from = source.baseAddress, let to = buffer.baseAddress else { return }
                (to + count).initialize(from: from, count: source.count)
            }
            count += piece.count
        }
    }
}

func gridDimension(_ value: Int, _ name: String) throws(TerminalError) -> UInt16 {
    guard value >= 1, value <= Int(UInt16.max) else { throw .invalidArgument(name) }
    return UInt16(value)
}

func pixelDimension(_ value: Int, _ name: String) throws(TerminalError) -> UInt32 {
    guard value >= 0, value <= Int(UInt32.max) else { throw .invalidArgument(name) }
    return UInt32(value)
}
