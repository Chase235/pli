import Darwin

/// Keeps out of the local terminal what belongs to its user. A snapshot sets all 256 palette entries to the
/// helper's and sets tab stops for the session's width. So OSC 4, 5, 10 to 19, 104, 105 and 110 to 119, which set
/// or query colors, never pass, and neither do TBC and HTS, which clear and set tab stops. Nor do the sequences that
/// reach past the screen: OSC 52, the clipboard; OSC 9 and 777, notifications; and OSC 1337, iTerm2's file and
/// clipboard commands. A sequence split across writes is followed across them.
struct RelayFilter {
    private enum State {
        case ground
        case escape
        case csi
        case tabClear
        case oscNumber(Int, digits: Int)
        case dropping
        case droppingEscape
    }

    private static let escape: UInt8 = 0x1B
    private static let bell: UInt8 = 0x07

    private var state = State.ground
    /// The start of an undecided sequence that began in an earlier write: at most ESC ] and four digits.
    private var carried: [UInt8] = []

    init() {
        carried.reserveCapacity(8)
    }

    mutating func pass(_ bytes: UnsafeRawBufferPointer, to emit: (UnsafeRawBufferPointer) -> Void) {
        let count = bytes.count
        var runStart = 0
        var sequenceStart: Int?
        var index = 0
        func keepSequence() {
            guard !carried.isEmpty else { return }
            carried.withUnsafeBytes { emit($0) }
            carried.removeAll(keepingCapacity: true)
        }
        func dropSequence(through end: Int) {
            if let sequenceStart, sequenceStart > runStart {
                emit(UnsafeRawBufferPointer(rebasing: bytes[runStart ..< sequenceStart]))
            }
            carried.removeAll(keepingCapacity: true)
            runStart = end + 1
        }
        while index < count {
            let byte = bytes[index]
            switch state {
            case .ground:
                guard let found = Self.find(Self.escape, in: bytes, from: index) else {
                    index = count
                    continue
                }
                sequenceStart = found
                state = .escape
                index = found + 1
            case .escape:
                switch byte {
                case UInt8(ascii: "]"):
                    state = .oscNumber(0, digits: 0)
                    index += 1
                case UInt8(ascii: "["):
                    state = .csi
                    index += 1
                case UInt8(ascii: "H"):
                    dropSequence(through: index)
                    state = .ground
                    index += 1
                default:
                    keepSequence()
                    state = .ground
                }
            case .csi:
                switch byte {
                case UInt8(ascii: "g"):
                    dropSequence(through: index)
                    state = .ground
                    index += 1
                case UInt8(ascii: "0"), UInt8(ascii: "3"):
                    state = .tabClear
                    index += 1
                default:
                    keepSequence()
                    state = .ground
                }
            case .tabClear:
                if byte == UInt8(ascii: "g") {
                    dropSequence(through: index)
                    index += 1
                } else {
                    keepSequence()
                }
                state = .ground
            case .oscNumber(let number, let digits):
                if (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte), digits < 4 {
                    state = .oscNumber(number * 10 + Int(byte - UInt8(ascii: "0")), digits: digits + 1)
                    index += 1
                } else if digits > 0, Self.isDropped(number), byte == UInt8(ascii: ";") || byte == Self.bell || byte == Self.escape {
                    dropSequence(through: index)
                    state = byte == Self.bell ? .ground : byte == Self.escape ? .droppingEscape : .dropping
                    index += 1
                } else {
                    keepSequence()
                    state = .ground
                }
            case .dropping:
                var stop = index
                while stop < count, ![Self.bell, Self.escape, 0x18, 0x1A].contains(bytes[stop]) { stop += 1 }
                if stop == count {
                    index = count
                    runStart = count
                } else if bytes[stop] == Self.bell || bytes[stop] == Self.escape {
                    state = bytes[stop] == Self.bell ? .ground : .droppingEscape
                    index = stop + 1
                    runStart = index
                } else {
                    // CAN and SUB cancel the sequence and pass, as a terminal would act on them.
                    state = .ground
                    index = stop
                    runStart = stop
                }
            case .droppingEscape:
                if byte == UInt8(ascii: "\\") {
                    state = .ground
                    index += 1
                    runStart = index
                } else if index > 0 {
                    // The ESC ended the dropped sequence and starts one of its own.
                    sequenceStart = index - 1
                    runStart = index - 1
                    state = .escape
                } else {
                    carried.append(Self.escape)
                    sequenceStart = nil
                    state = .escape
                }
            }
        }
        switch state {
        case .ground, .dropping, .droppingEscape:
            if runStart < count { emit(UnsafeRawBufferPointer(rebasing: bytes[runStart ..< count])) }
        case .escape, .csi, .tabClear, .oscNumber:
            if let sequenceStart {
                if sequenceStart > runStart { emit(UnsafeRawBufferPointer(rebasing: bytes[runStart ..< sequenceStart])) }
                carried.append(contentsOf: bytes[sequenceStart ..< count])
            } else {
                carried.append(contentsOf: bytes[runStart ..< count])
            }
        }
    }

    private static func isDropped(_ number: Int) -> Bool {
        [4, 5, 9, 52, 104, 105, 777, 1337].contains(number) || (10 ... 19).contains(number) || (110 ... 119).contains(number)
    }

    private static func find(_ byte: UInt8, in bytes: UnsafeRawBufferPointer, from start: Int) -> Int? {
        guard start < bytes.count, let base = bytes.baseAddress,
              let found = memchr(base + start, Int32(byte), bytes.count - start)
        else { return nil }
        return UnsafeRawPointer(found) - base
    }
}
