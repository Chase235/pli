import PliProtocol

/// What a leaf sends its program. The helper encodes each one against its own terminal (SPEC 8.4), so the mirror's
/// modes never decide the bytes.
enum InputItem: Hashable, Sendable {
    case key(KeyInput)
    case paste(text: String, source: PasteInput.Source)
    case focus(Bool)
    case mouse(MouseInput)
}

/// Numbers a leaf's input and sends one item at a time, so every byte reaches the program in the order it was
/// typed, even past a busy refusal (SPEC 7.4). A key or a paste waits for its own InputAck. Focus and mouse events
/// carry no sequence, so an empty Input follows each, which the helper acknowledges once everything before it is
/// written. After a busy refusal an empty Input goes first, and the refused item goes again once that is
/// acknowledged. Sequences continue the helper's count from the first State. A paste the helper finds unsafe holds
/// everything behind it until the user answers. A paste too large for one frame goes in parts, each a paste of its
/// own, and one answer covers them all.
struct InputPacer {
    enum Notice: Hashable, Sendable {
        case unsafePaste
        /// The helper refused one item for this reason, and it was dropped.
        case refused(MessageType, RefusalReason)
        /// The session can take no more input, as when its program has exited.
        case closed(RefusalReason)
    }

    /// JSON a paste part may take, which leaves room in the frame for its other fields.
    static let partBudget = Wire.maxPayload - 1024
    private static let itemOverhead = 64

    let limit: Int
    private(set) var dropped = 0
    /// Items the helper refused as busy and that went again.
    private(set) var busyRefusals = 0
    /// Bytes held, the item in flight included.
    private(set) var waiting = 0
    private(set) var isClosed = false

    private enum Item: Hashable {
        case key(KeyInput)
        case paste(PasteInput, group: UInt64)
        case focus(Bool)
        case mouse(MouseInput)
    }

    private struct Pending: Hashable {
        var item: Item
        var bytes: Int
    }

    private enum Flight {
        case sent(Pending, sequence: UInt64, frame: UInt32)
        /// A focus or mouse event and the empty Input behind it. `busy` records a busy refusal of the event.
        case marked(Pending, frame: UInt32, probe: UInt64, probeFrame: UInt32, busy: Bool)
        /// The empty Input that follows a busy refusal.
        case probe(Pending, sequence: UInt64, frame: UInt32)
    }

    private var next: UInt64?
    private var queue: [Pending] = []
    private var head = 0
    private var flight: Flight?
    private var retry: Pending?
    private var confirming: Pending?
    private var groups: UInt64 = 0

    init(limit: Int) {
        self.limit = limit
    }

    var isSettled: Bool { head == queue.count && flight == nil && retry == nil && confirming == nil }
    var isConfirming: Bool { confirming != nil }

    mutating func start(after acked: UInt64) {
        next = max(next ?? 0, acked &+ 1)
    }

    /// False when the item does not fit beside what already waits, or the session takes no more input.
    @discardableResult
    mutating func submit(_ item: InputItem) -> Bool {
        let items: [Item]
        let bytes: Int
        switch item {
        case .key(let key):
            items = [.key(key)]
            bytes = key.text.utf8.count + Self.itemOverhead
        case .paste(let text, let source):
            guard !text.isEmpty else { return true }
            groups &+= 1
            items = Self.split(text, budget: Self.partBudget).map { .paste(PasteInput(sequence: 0, text: $0, source: source), group: groups) }
            bytes = text.utf8.count
        case .focus(let focused):
            items = [.focus(focused)]
            bytes = Self.itemOverhead
        case .mouse(let mouse):
            items = [.mouse(mouse)]
            bytes = Self.itemOverhead
        }
        guard !isClosed, waiting + bytes <= limit else {
            dropped += bytes
            return false
        }
        waiting += bytes
        var left = bytes
        for (index, item) in items.enumerated() {
            let share = index == items.count - 1 ? left : Self.size(item)
            queue.append(Pending(item: item, bytes: share))
            left -= share
        }
        return true
    }

    mutating func acknowledge(_ sequence: UInt64) {
        switch flight {
        case .sent(let pending, let sent, _) where sequence >= sent:
            flight = nil
            finish(pending)
        case .marked(let pending, _, let probe, _, let busy) where sequence >= probe:
            flight = nil
            if busy { putBack(pending) } else { finish(pending) }
        case .probe(let pending, let sent, _) where sequence >= sent:
            flight = nil
            putBack(pending)
        default:
            break
        }
    }

    mutating func refused(_ refusal: Refused) -> Notice? {
        let frame = refusal.sequence, reason = refusal.reason
        switch flight {
        case .sent(let pending, _, let sent) where sent == frame:
            flight = nil
            switch reason {
            case .busy:
                busyRefusals += 1
                retry = pending
                return nil
            case .unsafePaste where Self.isPaste(pending.item):
                confirming = pending
                return .unsafePaste
            case .exited:
                close()
                return .closed(reason)
            default:
                finish(pending)
                return .refused(refusal.type, reason)
            }
        case .marked(let pending, let sent, let probe, let probeFrame, _) where sent == frame:
            if reason == .exited {
                close()
                return .closed(reason)
            }
            if reason == .busy {
                busyRefusals += 1
                flight = .marked(pending, frame: sent, probe: probe, probeFrame: probeFrame, busy: true)
                return nil
            }
            return .refused(refusal.type, reason)
        case .marked(let pending, _, _, let probeFrame, let busy) where probeFrame == frame:
            flight = nil
            return refusedProbe(pending, resend: busy, reason: reason)
        case .probe(let pending, _, let probeFrame) where probeFrame == frame:
            flight = nil
            return refusedProbe(pending, resend: true, reason: reason)
        default:
            return nil
        }
    }

    /// The helper refuses an empty Input as busy only past its count of queued inputs, so a busy one leaves the
    /// item where it stood: sent again if it was refused too, delivered if it was not.
    private mutating func refusedProbe(_ pending: Pending, resend: Bool, reason: RefusalReason) -> Notice? {
        guard reason == .busy else {
            close()
            return .closed(reason)
        }
        if resend { retry = pending } else { finish(pending) }
        return nil
    }

    /// The user's answer about the paste the helper found unsafe. Every later part of the same paste takes it too.
    mutating func answerPaste(allow: Bool) {
        guard let pending = confirming, case .paste(var paste, let group) = pending.item else { return }
        confirming = nil
        if allow {
            paste.allowUnsafe = true
            putBack(Pending(item: .paste(paste, group: group), bytes: pending.bytes))
            for index in head ..< queue.count {
                if case .paste(var later, group) = queue[index].item {
                    later.allowUnsafe = true
                    queue[index].item = .paste(later, group: group)
                }
            }
        } else {
            finish(pending)
            let parts = queue[head...].filter { if case .paste(_, group) = $0.item { true } else { false } }
            waiting -= parts.reduce(0) { $0 + $1.bytes }
            queue = queue[head...].filter { if case .paste(_, group) = $0.item { false } else { true } }
            head = 0
        }
    }

    /// Sends what may go now. `send` queues one frame and returns its header sequence, which a Refused names.
    mutating func drain(_ send: (Message) -> UInt32) {
        guard !isClosed, confirming == nil, flight == nil, let sequence = next else { return }
        if let pending = retry {
            retry = nil
            let frame = send(.input(Input(sequence: sequence, bytes: [])))
            flight = .probe(pending, sequence: sequence, frame: frame)
            next = sequence &+ 1
            return
        }
        guard head < queue.count else { return }
        let pending = queue[head]
        head += 1
        compact()
        flight = Self.send(pending, sequence: sequence, marked: true, send)
        next = sequence &+ 1
    }

    /// Sends everything waiting at once, in order, for a link that is about to close. Nothing is resent after this.
    mutating func flushAll(_ send: (Message) -> UInt32) {
        guard !isClosed else { return }
        var sequence = next ?? 1
        let waitingItems = (retry.map { [$0] } ?? []) + queue[head...]
        for pending in waitingItems {
            _ = Self.send(pending, sequence: sequence, marked: false, send)
            sequence &+= 1
        }
        next = sequence
        retry = nil
        confirming = nil
        flight = nil
        queue = []
        head = 0
        waiting = 0
    }

    private static func send(_ pending: Pending, sequence: UInt64, marked: Bool, _ send: (Message) -> UInt32) -> Flight {
        switch pending.item {
        case .key(var key):
            key.sequence = sequence
            return .sent(pending, sequence: sequence, frame: send(.key(key)))
        case .paste(var paste, _):
            paste.sequence = sequence
            return .sent(pending, sequence: sequence, frame: send(.paste(paste)))
        case .focus, .mouse:
            let message: Message = if case .focus(let focused) = pending.item {
                .focus(FocusChange(focused: focused))
            } else if case .mouse(let mouse) = pending.item {
                .mouse(mouse)
            } else {
                .resync
            }
            let frame = send(message)
            guard marked else { return .sent(pending, sequence: sequence, frame: frame) }
            let probeFrame = send(.input(Input(sequence: sequence, bytes: [])))
            return .marked(pending, frame: frame, probe: sequence, probeFrame: probeFrame, busy: false)
        }
    }

    private mutating func finish(_ pending: Pending) {
        waiting -= pending.bytes
    }

    private mutating func putBack(_ pending: Pending) {
        if head > 0 {
            head -= 1
            queue[head] = pending
        } else {
            queue.insert(pending, at: 0)
        }
    }

    private mutating func close() {
        isClosed = true
        flight = nil
        retry = nil
        confirming = nil
        queue = []
        head = 0
        waiting = 0
    }

    private mutating func compact() {
        if head == queue.count {
            queue.removeAll(keepingCapacity: true)
            head = 0
        } else if head > 64, head >= queue.count / 2 {
            queue.removeSubrange(0 ..< head)
            head = 0
        }
    }

    private static func isPaste(_ item: Item) -> Bool {
        if case .paste = item { true } else { false }
    }

    private static func size(_ item: Item) -> Int {
        switch item {
        case .key(let key): key.text.utf8.count + itemOverhead
        case .paste(let paste, _): paste.text.utf8.count
        case .focus, .mouse: itemOverhead
        }
    }

    /// Parts of `text` whose JSON takes at most `budget` bytes each. A cut never falls inside a character's
    /// bytes or between a carriage return and its line feed, so a part may run over only where one such unit is
    /// larger than the budget.
    static func split(_ text: String, budget: Int) -> [String] {
        let bytes = Array(text.utf8)
        guard jsonBytes(bytes[...]) > budget else { return bytes.isEmpty ? [] : [text] }
        var parts: [String] = []
        var start = 0, cost = 0, index = 0
        while index < bytes.count {
            var end = index + 1
            while end < bytes.count, bytes[end] & 0xC0 == 0x80 { end += 1 }
            if bytes[index] == 0x0D, end < bytes.count, bytes[end] == 0x0A { end += 1 }
            let unit = jsonBytes(bytes[index ..< end])
            if cost + unit > budget, index > start {
                parts.append(String(decoding: bytes[start ..< index], as: UTF8.self))
                start = index
                cost = 0
            }
            cost += unit
            index = end
        }
        if start < bytes.count { parts.append(String(decoding: bytes[start...], as: UTF8.self)) }
        return parts
    }

    static func jsonBytes(_ text: String) -> Int { jsonBytes(Array(text.utf8)[...]) }

    /// What Foundation's encoder writes for these UTF-8 bytes inside a string: short escapes for a few controls,
    /// six bytes for the rest, two for a quote or a backslash, and every other byte as it is.
    static func jsonBytes(_ bytes: ArraySlice<UInt8>) -> Int {
        var total = 0
        for byte in bytes {
            switch byte {
            case 0x08, 0x09, 0x0A, 0x0C, 0x0D, 0x22, 0x5C: total += 2
            case 0x00 ..< 0x20: total += 6
            default: total += 1
            }
        }
        return total
    }
}
