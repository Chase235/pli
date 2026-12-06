public enum SnapshotFormat: String, Codable, Hashable, Sendable, CaseIterable {
    case vtReplay = "vt-replay"
    case ghosttySnapshot = "ghostty-snapshot"

    var code: UInt8 {
        switch self {
        case .vtReplay: 1
        case .ghosttySnapshot: 2
        }
    }

    init?(code: UInt8) {
        switch code {
        case 1: self = .vtReplay
        case 2: self = .ghosttySnapshot
        default: return nil
        }
    }
}

/// A place in one helper's output: the helper's epoch and a byte offset in its output.
public struct OutputPosition: Codable, Hashable, Sendable {
    public var epoch: Epoch
    public var offset: UInt64

    public init(epoch: Epoch, offset: UInt64) {
        self.epoch = epoch
        self.offset = offset
    }
}

/// A client's request for a session. `output` false asks for State and events only, with no snapshot or output.
/// Formats this build does not know are skipped when read.
///
/// `resume` is the output a client already holds. When the epoch is the helper's own, its recent output still
/// covers the offset, and the session has not resized since, the helper sends the bytes after it instead of a
/// snapshot.
public struct Attach: Codable, Hashable, Sendable {
    public var output: Bool
    public var formats: [SnapshotFormat]
    public var ghosttyBuild: String?
    public var resume: OutputPosition?

    public init(
        output: Bool = true, formats: [SnapshotFormat] = [.vtReplay], ghosttyBuild: String? = nil,
        resume: OutputPosition? = nil
    ) {
        self.output = output
        self.formats = formats
        self.ghosttyBuild = ghosttyBuild
        self.resume = resume
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        output = try container.decodeIfPresent(Bool.self, forKey: .output) ?? true
        let names = try container.decodeIfPresent([String].self, forKey: .formats) ?? []
        formats = names.compactMap(SnapshotFormat.init(rawValue:))
        ghosttyBuild = try container.decodeIfPresent(String.self, forKey: .ghosttyBuild)
        resume = try container.decodeIfPresent(OutputPosition.self, forKey: .resume)
    }

    /// `ghostty-snapshot` only when the client accepts it and runs the helper's exact libghostty-vt build,
    /// because that byte format carries no compatibility promise across builds. `vt-replay` otherwise.
    public func format(helperBuild: String?) -> SnapshotFormat {
        guard formats.contains(.ghosttySnapshot), let ghosttyBuild, ghosttyBuild == helperBuild else { return .vtReplay }
        return .ghosttySnapshot
    }
}

/// One piece of a snapshot. Every chunk of a snapshot carries the same format and offset: the count of output
/// bytes the whole snapshot covers. Live output resumes from that offset.
///
/// A helper sends a ``SessionState`` right before every snapshot, and its `size` is the grid the snapshot was taken
/// at, because a `vt-replay` redraws correctly only in a fresh terminal of that size.
///
/// Its payload is a `u8` format code, a `u8` of flags whose low bit marks the last chunk, a `u16` of zero,
/// a `u32` chunk index from zero and the `u64` offset, all little-endian, then the data.
public struct SnapshotChunk: Hashable, Sendable {
    public static let headerSize = 16
    public static let maxData = Wire.maxPayload - headerSize

    public var format: SnapshotFormat
    public var offset: UInt64
    public var index: UInt32
    public var isLast: Bool
    public var data: ArraySlice<UInt8>

    public init(format: SnapshotFormat, offset: UInt64, index: UInt32, isLast: Bool, data: ArraySlice<UInt8>) {
        self.format = format
        self.offset = offset
        self.index = index
        self.isLast = isLast
        self.data = data
    }

    public init(format: SnapshotFormat, offset: UInt64, index: UInt32, isLast: Bool, data: [UInt8]) {
        self.init(format: format, offset: offset, index: index, isLast: isLast, data: data[...])
    }
}

/// PTY bytes from the helper. `offset` counts every byte the session produced before the first one here.
public struct Output: Hashable, Sendable {
    public static let maxBytes = Wire.maxPayload - 8

    public var offset: UInt64
    public var bytes: ArraySlice<UInt8>

    public init(offset: UInt64, bytes: ArraySlice<UInt8>) {
        self.offset = offset
        self.bytes = bytes
    }

    public init(offset: UInt64, bytes: [UInt8]) {
        self.init(offset: offset, bytes: bytes[...])
    }
}

/// Bytes for the PTY. A sequence belongs to the connection that sends it: the helper answers it with
/// ``Message/inputAck(sequence:)`` or ``Refused`` on that connection alone and compares no sequences across
/// connections. It writes every input it reads, so a client that reconnects never resends one, since what its old
/// connection sent may already be written.
public struct Input: Hashable, Sendable {
    public static let maxBytes = Wire.maxPayload - 8

    public var sequence: UInt64
    public var bytes: ArraySlice<UInt8>

    public init(sequence: UInt64, bytes: ArraySlice<UInt8>) {
        self.sequence = sequence
        self.bytes = bytes
    }

    public init(sequence: UInt64, bytes: [UInt8]) {
        self.init(sequence: sequence, bytes: bytes[...])
    }
}

/// Columns and rows are at least one and at most ``maxColumns`` and ``maxRows``, more than any display shows at
/// any font size, because one Resize sizes the helper's terminal and a full-screen redraw touches every cell.
/// Cell sizes are pixels, zero when the client cannot tell.
public struct TerminalSize: Codable, Hashable, Sendable {
    public static let maxColumns: UInt16 = 2048
    public static let maxRows: UInt16 = 1024
    /// Shared by every reader of a size, so a grid too large is never called too small.
    static let boundsReason = "columns must be 1 to \(maxColumns) and rows 1 to \(maxRows)"

    public let columns: UInt16
    public let rows: UInt16
    public let cellWidth: UInt16
    public let cellHeight: UInt16

    public init?(columns: UInt16, rows: UInt16, cellWidth: UInt16 = 0, cellHeight: UInt16 = 0) {
        guard (1 ... Self.maxColumns).contains(columns), (1 ... Self.maxRows).contains(rows) else { return nil }
        self.columns = columns
        self.rows = rows
        self.cellWidth = cellWidth
        self.cellHeight = cellHeight
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let size = TerminalSize(
            columns: try container.decode(UInt16.self, forKey: .columns),
            rows: try container.decode(UInt16.self, forKey: .rows),
            cellWidth: try container.decode(UInt16.self, forKey: .cellWidth),
            cellHeight: try container.decode(UInt16.self, forKey: .cellHeight))
        guard let size else {
            throw DecodingError.dataCorrupted(.init(codingPath: container.codingPath, debugDescription: Self.boundsReason))
        }
        self = size
    }
}
