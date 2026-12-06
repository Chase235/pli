import PliProtocol

/// One snapshot chunk with its data copied out of the stream, so the decoder's buffer is never shared.
struct SnapshotPiece: Hashable, Sendable {
    var format: SnapshotFormat
    var offset: UInt64
    var index: UInt32
    var isLast: Bool
    var data: [UInt8]
}

/// What a helper sends that the app acts on. Output and snapshot bytes own their storage.
enum Inbound: Hashable, Sendable {
    case hello(Hello)
    case state(SessionState)
    case event(Event)
    case snapshot(SnapshotPiece)
    case output(offset: UInt64, bytes: [UInt8])
    case inputAck(UInt64)
    case resync
    case unsupported(Unsupported)
    case refused(Refused)
}

/// The frames from one read. `replies` answer frames this side cannot act on. `payloadBytes` counts output and
/// snapshot data, which the app's main thread returns as credit once it has parsed them.
struct InboundBatch: Sendable {
    var messages: [Inbound] = []
    var replies: [Message] = []
    var payloadBytes = 0
    var failure: FrameError?
}

/// Decodes a helper's stream. Runs of contiguous output join into one, so a burst costs one copy and one hop.
struct InboundDecoder {
    private var decoder = FrameDecoder()

    mutating func receive(_ bytes: some Collection<UInt8>) -> InboundBatch {
        var batch = InboundBatch()
        decoder.append(bytes)
        while true {
            let frame: Frame
            do {
                guard let next = try decoder.next() else { return batch }
                frame = next
            } catch {
                batch.failure = error
                return batch
            }
            switch frame.header.type {
            case .output:
                guard frame.payload.count >= 8 else {
                    batch.replies.append(.refused(Refused(replyingTo: frame.header, reason: .malformed)))
                    continue
                }
                let offset = Self.offset(frame.payload)
                let bytes = frame.payload.dropFirst(8)
                batch.payloadBytes += bytes.count
                if case .output(let start, var run)? = batch.messages.last, start &+ UInt64(run.count) == offset {
                    batch.messages.removeLast()
                    run.append(contentsOf: bytes)
                    batch.messages.append(.output(offset: start, bytes: run))
                } else {
                    batch.messages.append(.output(offset: offset, bytes: Array(bytes)))
                }
            default:
                decode(frame, into: &batch)
            }
        }
    }

    private func decode(_ frame: Frame, into batch: inout InboundBatch) {
        let message: Message
        do {
            message = try Message(decoding: frame)
        } catch .unknownType {
            batch.replies.append(.unsupported(Unsupported(replyingTo: frame.header)))
            return
        } catch {
            batch.replies.append(.refused(Refused(replyingTo: frame.header, reason: .malformed)))
            return
        }
        switch message {
        case .hello(let hello): batch.messages.append(.hello(hello))
        case .state(let state): batch.messages.append(.state(state))
        case .event(let event): batch.messages.append(.event(event))
        case .inputAck(let sequence): batch.messages.append(.inputAck(sequence))
        case .resync: batch.messages.append(.resync)
        case .unsupported(let unsupported): batch.messages.append(.unsupported(unsupported))
        case .refused(let refused): batch.messages.append(.refused(refused))
        case .snapshot(let chunk):
            batch.payloadBytes += chunk.data.count
            batch.messages.append(.snapshot(SnapshotPiece(
                format: chunk.format, offset: chunk.offset, index: chunk.index, isLast: chunk.isLast,
                data: Array(chunk.data))))
        case .output, .input, .attach, .resize, .close, .ack, .key, .paste, .focus, .mouse:
            batch.replies.append(.refused(Refused(replyingTo: frame.header, reason: .role)))
        }
    }

    private static func offset(_ payload: ArraySlice<UInt8>) -> UInt64 {
        var value: UInt64 = 0
        for (shift, byte) in payload.prefix(8).enumerated() {
            value |= UInt64(byte) << (8 * shift)
        }
        return value
    }
}
