import GhosttyVt

/// A terminal emulator backed by libghostty-vt: bytes go in, screen state comes out.
///
/// A terminal is confined to one thread at a time. It may move between threads, as on a
/// serial queue, but two threads must never use it at once. Debug builds assert this.
///
/// Every handler but ``onRenderHold`` runs on the calling thread after the bytes that caused it
/// are parsed, and a handler may call back into the terminal. A write is parsed in pieces of
/// ``pieceBytes`` and handlers run after each piece, so a long write never queues more than a
/// piece's work. Bytes a handler writes before the last piece wait until the rest of the write
/// is parsed. After each piece, replies for the PTY go out first, and every other handler then
/// runs in the order the program sent its sequence. A title or working directory handler runs
/// once per new value, and a run of changes with no other handler's sequence between them runs
/// it once, with the last value. Adjacent bells ring once.
public final class Terminal {
    public static let pieceBytes = 4 << 10

    let handle: GhosttyTerminal
    let allocator: UnsafePointer<GhosttyAllocator>?
    /// The cell size from the last resize, or 0 when it gave none, as a client that cannot tell
    /// its cell size does. Size queries go unanswered while either is 0, and the in-band size
    /// report a resize sends gives 0 pixels.
    public private(set) var cellWidthPixels: Int
    public private(set) var cellHeightPixels: Int
    public private(set) var scrollbackLimitBytes: Int
    private var formatter: GhosttyFormatter?
    /// Set when a reader other than the terminal's own render state took its dirty marks.
    var dirtyMarksTaken = false
    var compressionWatch = CompressionWatch()

    /// The XTVERSION answer, or nil for libghostty's own. Set with ``setVersionReport(_:)``.
    public internal(set) var versionReport: String?
    // libghostty-vt reads this during the callback, so it lives outside any Swift array.
    var versionReportBytes: UnsafeMutableBufferPointer<UInt8>?

    private var deliveredTitle = ""
    private var deliveredWorkingDirectory = ""
    private var pendingReplies: [UInt8] = []
    private var repliesInFlight: [UInt8] = []
    private var pendingEvents: [TerminalEvent] = []
    private var eventsInFlight: [TerminalEvent] = []
    private var isDelivering = false
    private var isBetweenPieces = false
    private var isInsideParse = false
    var isEncoding = false
    private var deferredInput: [UInt8] = []
    /// Bytes fed since a feed last ended at ground, which bounds what the continuation tracker holds.
    private var unfinishedBytes = 0
    private var capturedOutput: [UInt8]?
    #if DEBUG
    private let confinement = ThreadConfinement()
    #endif

    /// Receives replies to terminal queries, for the PTY. Only the session helper sets this.
    /// While it is nil the terminal answers nothing. The buffer is valid only during the call.
    public var onWritePTY: ((UnsafeRawBufferPointer) -> Void)? {
        didSet {
            setCallback(GHOSTTY_TERMINAL_OPT_WRITE_PTY, raw(TerminalCallbacks.writePTY), enabled: onWritePTY != nil)
            setCallback(GHOSTTY_TERMINAL_OPT_SIZE, raw(TerminalCallbacks.size), enabled: onWritePTY != nil)
        }
    }

    public var onTitleChange: ((String) -> Void)? {
        didSet {
            deliveredTitle = title
            setCallback(GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, raw(TerminalCallbacks.titleChanged), enabled: onTitleChange != nil)
            updateResetCallback()
        }
    }

    public var onWorkingDirectoryChange: ((String) -> Void)? {
        didSet {
            deliveredWorkingDirectory = workingDirectory
            setCallback(
                GHOSTTY_TERMINAL_OPT_PWD_CHANGED, raw(TerminalCallbacks.pwdChanged),
                enabled: onWorkingDirectoryChange != nil)
            updateResetCallback()
        }
    }

    /// What `CSI ? 996 n` is answered with, `CSI ? 997 ; 1 n` for dark and `CSI ? 997 ; 2 n` for light. While it is
    /// nil the query goes unanswered. A program that sets mode 2031 is also told of a change, which the host sends
    /// with ``TerminalColorScheme/report``, since the terminal cannot know when the scheme changes.
    public var colorScheme: TerminalColorScheme? {
        didSet {
            setCallback(GHOSTTY_TERMINAL_OPT_COLOR_SCHEME, raw(TerminalCallbacks.colorScheme), enabled: colorScheme != nil)
        }
    }

    public var onBell: (() -> Void)? {
        didSet { setCallback(GHOSTTY_TERMINAL_OPT_BELL, raw(TerminalCallbacks.bell), enabled: onBell != nil) }
    }

    public var onDesktopNotification: ((DesktopNotification) -> Void)? {
        didSet {
            setCallback(
                GHOSTTY_TERMINAL_OPT_DESKTOP_NOTIFICATION, raw(TerminalCallbacks.desktopNotification),
                enabled: onDesktopNotification != nil)
        }
    }

    public var onProgressReport: ((ProgressReport) -> Void)? {
        didSet {
            setCallback(
                GHOSTTY_TERMINAL_OPT_PROGRESS_REPORT, raw(TerminalCallbacks.progressReport),
                enabled: onProgressReport != nil)
        }
    }

    /// Receives OSC 7501 reports. While this is set the terminal also answers the
    /// OSC 7501 support probe through onWritePTY.
    public var onProgramStatus: ((ProgramStatus) -> Void)? {
        didSet {
            setCallback(
                GHOSTTY_TERMINAL_OPT_PROGRAM_STATUS, raw(TerminalCallbacks.programStatus),
                enabled: onProgramStatus != nil)
        }
    }

    public var onSemanticPrompt: ((SemanticPrompt) -> Void)? {
        didSet {
            setCallback(
                GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT, raw(TerminalCallbacks.semanticPrompt),
                enabled: onSemanticPrompt != nil)
        }
    }

    /// Receives the start and end of a render hold, which a program asks for with synchronized
    /// output. Unlike the other handlers it runs inside the write, before the held bytes are
    /// parsed, so a renderer can capture the screen the program means to leave up (SPEC 8.2). A
    /// resize or a reset ends a hold too, and `setMode(.synchronizedOutput, false)` ends one
    /// without the call. The handler may read the terminal and update a render state from it.
    /// Bytes it writes wait until the current call has parsed, and resizing, resetting, encoding,
    /// compressing or searching the terminal from it traps.
    public var onRenderHold: ((Bool) -> Void)? {
        didSet {
            setCallback(GHOSTTY_TERMINAL_OPT_RENDER_HOLD, raw(TerminalCallbacks.renderHold), enabled: onRenderHold != nil)
        }
    }

    public convenience init(columns: Int, rows: Int, scrollbackLimitBytes: Int) throws(TerminalError) {
        try self.init(columns: columns, rows: rows, scrollbackLimitBytes: scrollbackLimitBytes, allocator: nil)
    }

    init(
        columns: Int,
        rows: Int,
        scrollbackLimitBytes: Int,
        allocator: UnsafePointer<GhosttyAllocator>?
    ) throws(TerminalError) {
        let width = try gridDimension(columns, "columns")
        let height = try gridDimension(rows, "rows")
        guard scrollbackLimitBytes >= 0 else { throw .invalidArgument("scrollbackLimitBytes") }
        var created: GhosttyTerminal?
        try check(ghostty_terminal_new(allocator, &created, width, height), "ghostty_terminal_new")
        guard let created else { throw .library(call: "ghostty_terminal_new", code: 0) }
        do {
            try Self.configure(created, scrollbackLimitBytes: scrollbackLimitBytes)
        } catch {
            ghostty_terminal_free(created)
            throw error
        }
        self.handle = created
        self.allocator = allocator
        self.cellWidthPixels = 0
        self.cellHeightPixels = 0
        self.scrollbackLimitBytes = scrollbackLimitBytes
        ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())
    }

    init(adopting handle: GhosttyTerminal, scrollbackLimitBytes: Int, allocator: UnsafePointer<GhosttyAllocator>?) {
        var columns: UInt16 = 0
        var rows: UInt16 = 0
        var width: UInt32 = 0
        var height: UInt32 = 0
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_COLS, &columns)
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_ROWS, &rows)
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_WIDTH_PX, &width)
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_HEIGHT_PX, &height)
        var ground = true
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_VT_GROUND, &ground)
        self.handle = handle
        self.allocator = allocator
        self.cellWidthPixels = cellSize(width, across: columns)
        self.cellHeightPixels = cellSize(height, across: rows)
        self.scrollbackLimitBytes = scrollbackLimitBytes
        self.unfinishedBytes = ground ? 0 : Self.continuationLimitBytes
        ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_USERDATA, nil)
        if let formatter { ghostty_formatter_free(formatter) }
        ghostty_terminal_free(handle)
        versionReportBytes?.deallocate()
    }

    static func configure(_ handle: GhosttyTerminal, scrollbackLimitBytes: Int) throws(TerminalError) {
        var limit = scrollbackLimitBytes
        try check(
            ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &limit),
            "ghostty_terminal_set(SCROLLBACK_MAX_BYTES)")
        var tracked = 0
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_CONTINUATION_MAX_BYTES, &tracked)
        // Setting the limit again would drop a continuation a snapshot decoder just restored.
        if tracked != continuationLimitBytes {
            var continuation = continuationLimitBytes
            try check(
                ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_CONTINUATION_MAX_BYTES, &continuation),
                "ghostty_terminal_set(CONTINUATION_MAX_BYTES)")
        }
        // pli draws no images. With a zero limit the support query goes unanswered and programs
        // fall back to text. A build without Kitty graphics reports the option unsupported.
        var images: UInt64 = 0
        let imagesOff = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &images)
        if imagesOff != GHOSTTY_UNSUPPORTED {
            try check(imagesOff, "ghostty_terminal_set(KITTY_IMAGE_STORAGE_LIMIT)")
        }
        // The library default lets one unterminated APC buffer about 65 MiB, even with images off.
        var apc = apcLimitBytes
        try check(ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_APC_MAX_BYTES, &apc), "ghostty_terminal_set(APC_MAX_BYTES)")
        try check(
            ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_APC_MAX_BYTES_KITTY, &apc),
            "ghostty_terminal_set(APC_MAX_BYTES_KITTY)")
    }

    public var memoryUsage: MemoryUsage {
        enter()
        defer { leave() }
        var usage = GhosttyTerminalMemoryUsage()
        usage.size = MemoryLayout<GhosttyTerminalMemoryUsage>.stride
        guard ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_MEMORY_USAGE, &usage) == GHOSTTY_SUCCESS else {
            return MemoryUsage()
        }
        return MemoryUsage(usage)
    }

    /// Parses bytes from the program, in order.
    public func write(_ bytes: UnsafeRawBufferPointer) {
        guard let base = bytes.baseAddress, bytes.count > 0 else { return }
        enter()
        defer { leave() }
        precondition(!isEncoding, "a pli Terminal cannot be written while it hands out snapshot pieces")
        // Parsing now could land the bytes inside a sequence the program left open.
        if isBetweenPieces || isInsideParse {
            deferredInput.append(contentsOf: bytes)
            return
        }
        parse(base.assumingMemoryBound(to: UInt8.self), count: bytes.count)
        parseDeferredInput()
        deliverPending()
    }

    private func parseDeferredInput() {
        guard !isBetweenPieces, !isInsideParse else { return }
        while !deferredInput.isEmpty {
            let more = deferredInput
            deferredInput = []
            more.withUnsafeBufferPointer { buffer in
                if let start = buffer.baseAddress { parse(start, count: buffer.count) }
            }
        }
    }

    private func parse(_ base: UnsafePointer<UInt8>, count: Int) {
        var offset = 0
        while true {
            let piece = min(Self.pieceBytes, count - offset)
            insideParse { ghostty_terminal_vt_write(handle, base + offset, piece) }
            noteStreamPosition(after: piece)
            offset += piece
            guard offset < count else { return }
            isBetweenPieces = true
            deliverPending(holdingAFold: true)
            isBetweenPieces = false
        }
    }

    public func write<Bytes: Sequence<UInt8>>(_ bytes: Bytes) {
        let handled: Void? = bytes.withContiguousStorageIfAvailable { write(UnsafeRawBufferPointer($0)) }
        if handled == nil {
            Array(bytes).withUnsafeBytes { write($0) }
        }
    }

    public func write(_ text: String) {
        var text = text
        text.withUTF8 { write(UnsafeRawBufferPointer($0)) }
    }

    public func resize(
        columns: Int,
        rows: Int,
        cellWidthPixels: Int,
        cellHeightPixels: Int
    ) throws(TerminalError) {
        let width = try gridDimension(columns, "columns")
        let height = try gridDimension(rows, "rows")
        let cellWidth = try pixelDimension(cellWidthPixels, "cellWidthPixels")
        let cellHeight = try pixelDimension(cellHeightPixels, "cellHeightPixels")
        enter()
        defer { leave() }
        requireIdle("resize")
        let result = insideParse { ghostty_terminal_resize(handle, width, height, cellWidth, cellHeight) }
        if result == GHOSTTY_SUCCESS {
            (self.cellWidthPixels, self.cellHeightPixels) = (cellWidthPixels, cellHeightPixels)
        }
        parseDeferredInput()
        deliverPending()
        try check(result, "ghostty_terminal_resize")
    }

    /// The grid size in cells. A program can change the width itself with DECCOLM, so these
    /// read the terminal each time.
    public var columns: Int {
        enter()
        defer { leave() }
        var value: UInt16 = 0
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_COLS, &value)
        return Int(value)
    }

    public var rows: Int {
        enter()
        defer { leave() }
        var value: UInt16 = 0
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_ROWS, &value)
        return Int(value)
    }

    /// A full reset, as if the program sent RIS, with the same events. The grid size stays.
    public func reset() {
        enter()
        defer { leave() }
        requireIdle("reset")
        insideParse { ghostty_terminal_reset(handle) }
        if onProgramStatus != nil { enqueue(.programStatus(ProgramStatus(state: .clear))) }
        if onProgressReport != nil { enqueue(.progressReport(ProgressReport(state: .remove))) }
        enqueueResetTitleAndDirectory()
        parseDeferredInput()
        deliverPending()
    }


    public var title: String {
        enter()
        defer { leave() }
        var value = GhosttyString()
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_TITLE, &value)
        return value.string
    }

    /// The working directory exactly as the shell reported it: an OSC 7 URI or a bare path.
    public var workingDirectory: String {
        enter()
        defer { leave() }
        var value = GhosttyString()
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_PWD, &value)
        return value.string
    }

    public var cursor: CursorState {
        enter()
        defer { leave() }
        var x: UInt16 = 0
        var y: UInt16 = 0
        var visible = true
        var pendingWrap = false
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x)
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_CURSOR_VISIBLE, &visible)
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_CURSOR_PENDING_WRAP, &pendingWrap)
        return CursorState(column: Int(x), row: Int(y), isVisible: visible, hasPendingWrap: pendingWrap)
    }

    public func isEnabled(_ mode: TerminalMode) -> Bool {
        enter()
        defer { leave() }
        var config = GhosttyTerminalModeConfig(mode: mode.packed, value: false)
        guard ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_MODE, &config) == GHOSTTY_SUCCESS else {
            return false
        }
        return config.value
    }

    /// Sets a mode from the host's side. No handler runs, the render-hold one included, though a program's own
    /// sequence later changes the mode as usual.
    public func setMode(_ mode: TerminalMode, _ enabled: Bool) throws(TerminalError) {
        enter()
        defer { leave() }
        var config = GhosttyTerminalModeConfig(mode: mode.packed, value: enabled)
        try check(ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_MODE, &config), "ghostty_terminal_set(MODE)")
    }

    public var isAlternateScreenActive: Bool {
        enter()
        defer { leave() }
        var screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen)
        return screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }

    /// Default colors answer OSC 10, 11 and 12 queries and color cells without their own.
    /// Nil unsets a color.
    public func setDefaultColors(foreground: RGB?, background: RGB?, cursor: RGB?) throws(TerminalError) {
        enter()
        defer { leave() }
        try setColor(GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, foreground)
        try setColor(GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, background)
        try setColor(GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, cursor)
    }

    /// Sets all 256 palette entries, or restores the built-in palette with nil.
    public func setPalette(_ palette: [RGB]?) throws(TerminalError) {
        enter()
        defer { leave() }
        guard let palette else {
            try check(ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, nil), "ghostty_terminal_set(COLOR_PALETTE)")
            return
        }
        guard palette.count == 256 else { throw .invalidArgument("palette") }
        let colors = palette.map(\.ghostty)
        let result = colors.withUnsafeBufferPointer {
            ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, $0.baseAddress)
        }
        try check(result, "ghostty_terminal_set(COLOR_PALETTE)")
    }

    private func setColor(_ option: GhosttyTerminalOption, _ color: RGB?) throws(TerminalError) {
        let result: GhosttyResult
        if var value = color?.ghostty {
            result = ghostty_terminal_set(handle, option, &value)
        } else {
            result = ghostty_terminal_set(handle, option, nil)
        }
        try check(result, "ghostty_terminal_set(COLOR)")
    }

    func receive(output: UnsafeBufferPointer<UInt8>) {
        if capturedOutput != nil {
            capturedOutput?.append(contentsOf: output)
        } else {
            pendingReplies.append(contentsOf: output)
        }
    }

    func enqueue(_ event: TerminalEvent) {
        switch (event, pendingEvents.last) {
        case (.bell, .bell?):
            return
        case (.title, .title?), (.workingDirectory, .workingDirectory?):
            pendingEvents[pendingEvents.count - 1] = event
        default:
            pendingEvents.append(event)
        }
    }

    // A full reset empties the title and working directory without calling either change callback.
    func enqueueResetTitleAndDirectory() {
        if onTitleChange != nil { enqueue(.title(title)) }
        if onWorkingDirectoryChange != nil { enqueue(.workingDirectory(workingDirectory)) }
    }

    var retainedReplyBytes: Int { pendingReplies.capacity + repliesInFlight.capacity }

    var retainedEventBytes: Int { (pendingEvents.capacity + eventsInFlight.capacity) * MemoryLayout<TerminalEvent>.stride }

    var retainedQueueBytes: Int { retainedReplyBytes + retainedEventBytes }

    static let burstQueueBytes = 16 << 10

    // A burst, such as a flood of queries, should not pin its peak capacity for the session.
    private func releaseBurstCapacity() {
        if retainedReplyBytes > Self.burstQueueBytes {
            pendingReplies = []
            repliesInFlight = []
        }
        if retainedEventBytes > Self.burstQueueBytes {
            pendingEvents = []
            eventsInFlight = []
        }
    }

    /// Runs `body` with every byte libghostty-vt writes for the PTY collected for the caller.
    func capturingOutput(_ body: () -> GhosttyResult) -> (GhosttyResult, [UInt8]) {
        let installed = onWritePTY != nil
        capturedOutput = []
        if !installed { setCallback(GHOSTTY_TERMINAL_OPT_WRITE_PTY, raw(TerminalCallbacks.writePTY), enabled: true) }
        let result = body()
        if !installed { setCallback(GHOSTTY_TERMINAL_OPT_WRITE_PTY, raw(TerminalCallbacks.writePTY), enabled: false) }
        let output = capturedOutput ?? []
        capturedOutput = nil
        return (result, output)
    }

    /// Between pieces, a last event that the next piece could fold into stays queued, so a run of
    /// bells or titles that crosses a cut still runs its handler once.
    private func deliverPending(holdingAFold: Bool = false) {
        guard !isDelivering else { return }
        isDelivering = true
        defer { isDelivering = false }
        while true {
            if !pendingReplies.isEmpty {
                swap(&pendingReplies, &repliesInFlight)
                if let onWritePTY { repliesInFlight.withUnsafeBytes { onWritePTY($0) } }
                repliesInFlight.removeAll(keepingCapacity: true)
            } else if !pendingEvents.isEmpty, !(holdingAFold && pendingEvents.count == 1 && pendingEvents[0].folds) {
                swap(&pendingEvents, &eventsInFlight)
                if holdingAFold, let last = eventsInFlight.last, last.folds {
                    pendingEvents.append(eventsInFlight.removeLast())
                }
                for event in eventsInFlight { dispatch(event) }
                eventsInFlight.removeAll(keepingCapacity: true)
            } else {
                if !holdingAFold { releaseBurstCapacity() }
                return
            }
        }
    }

    private func dispatch(_ event: TerminalEvent) {
        switch event {
        case .bell: onBell?()
        case .desktopNotification(let notification): onDesktopNotification?(notification)
        case .progressReport(let report): onProgressReport?(report)
        case .programStatus(let report): onProgramStatus?(report)
        case .semanticPrompt(let prompt): onSemanticPrompt?(prompt)
        case .title(let value):
            guard let onTitleChange, value != deliveredTitle else { return }
            deliveredTitle = value
            onTitleChange(value)
        case .workingDirectory(let value):
            guard let onWorkingDirectoryChange, value != deliveredWorkingDirectory else { return }
            deliveredWorkingDirectory = value
            onWorkingDirectoryChange(value)
        }
    }

    private func updateResetCallback() {
        let wanted = onTitleChange != nil || onWorkingDirectoryChange != nil
        setCallback(GHOSTTY_TERMINAL_OPT_RESET, raw(TerminalCallbacks.reset), enabled: wanted)
    }

    // libghostty-vt keeps the continuation tracker at the largest size a sequence needed, from a
    // 4 KiB start. At ground no earlier byte is needed, so turning tracking off and on frees it.
    private func noteStreamPosition(after count: Int) {
        var ground = true
        ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_VT_GROUND, &ground)
        guard ground else {
            unfinishedBytes = min(unfinishedBytes + count, Self.continuationLimitBytes + 1)
            return
        }
        if unfinishedBytes > 4 << 10 {
            var off = 0
            var limit = Self.continuationLimitBytes
            ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_CONTINUATION_MAX_BYTES, &off)
            ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_CONTINUATION_MAX_BYTES, &limit)
        }
        unfinishedBytes = 0
    }

    private func insideParse<Result>(_ body: () -> Result) -> Result {
        isInsideParse = true
        defer { isInsideParse = false }
        return body()
    }

    // libghostty-vt is partway through a sequence while onRenderHold runs, and partway through an
    // encode while snapshot pieces are handed out, so a call that changes or encodes the whole
    // terminal then would see, or leave, a state that is not consistent.
    func requireIdle(_ action: StaticString) {
        precondition(!isInsideParse, "a pli Terminal cannot \(action) from inside onRenderHold")
        precondition(!isEncoding, "a pli Terminal cannot \(action) while it hands out snapshot pieces")
    }

    func setCallback(_ option: GhosttyTerminalOption, _ function: UnsafeRawPointer, enabled: Bool) {
        enter()
        defer { leave() }
        let result = ghostty_terminal_set(handle, option, enabled ? function : nil)
        assert(result == GHOSTTY_SUCCESS, "libghostty-vt refused a callback option")
    }

    func requireFormatter() throws(TerminalError) -> GhosttyFormatter {
        if let formatter { return formatter }
        var created: GhosttyFormatter?
        try check(ghostty_formatter_terminal_new(allocator, &created, handle), "ghostty_formatter_terminal_new")
        guard let created else { throw .library(call: "ghostty_formatter_terminal_new", code: 0) }
        formatter = created
        return created
    }

    #if DEBUG
    func enter() {
        assert(confinement.enter(), "a pli Terminal was used from two threads at once")
    }

    func leave() {
        confinement.leave()
    }
    #else
    @inline(__always) func enter() {}
    @inline(__always) func leave() {}
    #endif
}

@inline(__always)
func raw<Function>(_ function: Function) -> UnsafeRawPointer {
    unsafeBitCast(function, to: UnsafeRawPointer.self)
}

// The pixel size is the grid at the last resize times its cell size. DECCOLM changes the grid
// and not the pixel size, so a total that does not divide evenly names no cell size.
private func cellSize(_ total: UInt32, across cells: UInt16) -> Int {
    guard cells > 0, total % UInt32(cells) == 0 else { return 0 }
    return Int(total / UInt32(cells))
}

public struct CursorState: Hashable, Sendable {
    public var column: Int
    public var row: Int
    public var isVisible: Bool
    public var hasPendingWrap: Bool

    public init(column: Int, row: Int, isVisible: Bool, hasPendingWrap: Bool) {
        self.column = column
        self.row = row
        self.isVisible = isVisible
        self.hasPendingWrap = hasPendingWrap
    }
}

/// Memory held by the terminal, both screens summed. Resident bytes cover the pages only, so
/// budget against resident bytes plus image bytes. Image bytes stay zero while Kitty graphics
/// are off, as they are in every terminal this module makes.
public struct MemoryUsage: Hashable, Sendable {
    public var residentBytes = 0
    public var virtualBytes = 0
    public var compressedBytes = 0
    public var imageBytes = 0
    public var pages = 0
    public var compressedPages = 0
    public var isCompressionSupported = false

    public init() {}

    init(_ usage: GhosttyTerminalMemoryUsage) {
        residentBytes = Int(clamping: usage.primary_resident_bytes &+ usage.alternate_resident_bytes)
        virtualBytes = Int(clamping: usage.primary_virtual_bytes &+ usage.alternate_virtual_bytes)
        compressedBytes = Int(clamping: usage.primary_compressed_bytes &+ usage.alternate_compressed_bytes)
        imageBytes = Int(clamping: usage.primary_image_bytes &+ usage.alternate_image_bytes)
        pages = Int(clamping: usage.primary_pages &+ usage.alternate_pages)
        compressedPages = Int(clamping: usage.primary_compressed_pages &+ usage.alternate_compressed_pages)
        isCompressionSupported = usage.compression_supported
    }
}

/// A terminal mode, either an ANSI mode or a DEC private mode.
public struct TerminalMode: Hashable, Sendable {
    public let number: UInt16
    public let isANSI: Bool

    public init?(dec number: UInt16) {
        guard number <= 0x7FFF else { return nil }
        self.init(number, ansi: false)
    }

    public init?(ansi number: UInt16) {
        guard number <= 0x7FFF else { return nil }
        self.init(number, ansi: true)
    }

    private init(_ number: UInt16, ansi: Bool) {
        self.number = number
        self.isANSI = ansi
    }

    var packed: GhosttyMode { ghostty_mode_new(number, isANSI) }

    public static let insert = TerminalMode(4, ansi: true)
    public static let cursorKeys = TerminalMode(1, ansi: false)
    public static let wraparound = TerminalMode(7, ansi: false)
    public static let cursorVisible = TerminalMode(25, ansi: false)
    public static let keypadKeys = TerminalMode(66, ansi: false)
    public static let mouseX10 = TerminalMode(9, ansi: false)
    public static let mouseNormal = TerminalMode(1000, ansi: false)
    public static let mouseButton = TerminalMode(1002, ansi: false)
    public static let mouseAny = TerminalMode(1003, ansi: false)
    public static let focusEvents = TerminalMode(1004, ansi: false)
    public static let mouseUTF8 = TerminalMode(1005, ansi: false)
    public static let mouseSGR = TerminalMode(1006, ansi: false)
    public static let mouseURXVT = TerminalMode(1015, ansi: false)
    public static let mouseSGRPixels = TerminalMode(1016, ansi: false)
    public static let alternateScreen = TerminalMode(1049, ansi: false)
    public static let bracketedPaste = TerminalMode(2004, ansi: false)
    public static let synchronizedOutput = TerminalMode(2026, ansi: false)
    public static let inBandResize = TerminalMode(2048, ansi: false)
    /// A program sets this to be told when the color scheme changes.
    public static let reportColorScheme = TerminalMode(2031, ansi: false)
}
