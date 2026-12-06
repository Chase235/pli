import GhosttyVt

public enum MouseAction: Hashable, Sendable {
    case press, release, motion
}

public enum MouseButton: Hashable, Sendable {
    case left, right, middle
    case wheelUp, wheelDown, wheelLeft, wheelRight
    case back, forward, button10, button11

    var ghostty: GhosttyMouseButton {
        switch self {
        case .left: GHOSTTY_MOUSE_BUTTON_LEFT
        case .right: GHOSTTY_MOUSE_BUTTON_RIGHT
        case .middle: GHOSTTY_MOUSE_BUTTON_MIDDLE
        case .wheelUp: GHOSTTY_MOUSE_BUTTON_FOUR
        case .wheelDown: GHOSTTY_MOUSE_BUTTON_FIVE
        case .wheelLeft: GHOSTTY_MOUSE_BUTTON_SIX
        case .wheelRight: GHOSTTY_MOUSE_BUTTON_SEVEN
        case .back: GHOSTTY_MOUSE_BUTTON_EIGHT
        case .forward: GHOSTTY_MOUSE_BUTTON_NINE
        case .button10: GHOSTTY_MOUSE_BUTTON_TEN
        case .button11: GHOSTTY_MOUSE_BUTTON_ELEVEN
        }
    }
}

/// A mouse event in surface pixels, with the origin at the top left of the leaf's grid area.
/// Wheel motion is a press of a wheel button.
public struct MouseEvent: Hashable, Sendable {
    public var action: MouseAction
    public var button: MouseButton?
    public var modifiers: KeyModifiers
    public var x: Double
    public var y: Double
    public var isAnyButtonPressed: Bool

    public init(
        action: MouseAction,
        button: MouseButton?,
        modifiers: KeyModifiers = [],
        x: Double,
        y: Double,
        isAnyButtonPressed: Bool = false
    ) {
        self.action = action
        self.button = button
        self.modifiers = modifiers
        self.x = x
        self.y = y
        self.isAnyButtonPressed = isAnyButtonPressed
    }
}

/// The drawn grid in pixels, used to turn positions into cells.
public struct MouseGeometry: Hashable, Sendable {
    public var screenWidth: Int
    public var screenHeight: Int
    public var cellWidth: Int
    public var cellHeight: Int
    public var paddingTop: Int
    public var paddingBottom: Int
    public var paddingLeft: Int
    public var paddingRight: Int

    public init(
        screenWidth: Int,
        screenHeight: Int,
        cellWidth: Int,
        cellHeight: Int,
        paddingTop: Int = 0,
        paddingBottom: Int = 0,
        paddingLeft: Int = 0,
        paddingRight: Int = 0
    ) {
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.cellWidth = cellWidth
        self.cellHeight = cellHeight
        self.paddingTop = paddingTop
        self.paddingBottom = paddingBottom
        self.paddingLeft = paddingLeft
        self.paddingRight = paddingRight
    }

    func ghostty() throws(TerminalError) -> GhosttyMouseEncoderSize {
        let positive = [screenWidth, screenHeight, cellWidth, cellHeight]
        let paddings = [paddingTop, paddingBottom, paddingLeft, paddingRight]
        let fits = { (value: Int) in value <= Int(UInt32.max) }
        guard positive.allSatisfy({ $0 >= 1 && fits($0) }), paddings.allSatisfy({ $0 >= 0 && fits($0) }) else {
            throw .invalidArgument("geometry")
        }
        var size = GhosttyMouseEncoderSize()
        size.size = MemoryLayout<GhosttyMouseEncoderSize>.stride
        size.screen_width = UInt32(screenWidth)
        size.screen_height = UInt32(screenHeight)
        size.cell_width = UInt32(cellWidth)
        size.cell_height = UInt32(cellHeight)
        size.padding_top = UInt32(paddingTop)
        size.padding_bottom = UInt32(paddingBottom)
        size.padding_left = UInt32(paddingLeft)
        size.padding_right = UInt32(paddingRight)
        return size
    }

    // The cell libghostty-vt's encoder reports for a position, with its own float widths, so a
    // repeat is judged exactly where the library would judge it.
    func cell(x: Float, y: Float) -> GridPoint {
        let width = max(0, screenWidth - (paddingLeft + paddingRight))
        let height = max(0, screenHeight - (paddingTop + paddingBottom))
        let columns = max(1, Int(Float(width) / Float(cellWidth)))
        let rows = max(1, Int(Float(height) / Float(cellHeight)))
        let column = (max(0, Double(x) - Double(paddingLeft)) / Double(cellWidth)).rounded(.down)
        let row = (max(0, Double(y) - Double(paddingTop)) / Double(cellHeight)).rounded(.down)
        return GridPoint(column: Int(min(column, Double(columns - 1))), row: Int(min(row, Double(rows - 1))))
    }
}

/// Turns mouse events into reports when the program asks for them, from the terminal's live
/// tracking mode and format. Motion is reported only when it reaches a new cell, as xterm and
/// Ghostty do, except in pixel reports. Confined to one thread at a time, like a terminal.
public final class MouseEncoder {
    private static let mouseModes: [TerminalMode] = [
        .mouseX10, .mouseNormal, .mouseButton, .mouseAny, .mouseUTF8, .mouseSGR, .mouseURXVT, .mouseSGRPixels,
    ]

    private struct Report {
        var cell: GridPoint
        // A freed terminal's address can go to the next one made, and a strong reference would
        // hold a closed terminal's history.
        weak var terminal: Terminal?
        var modes: UInt8
    }

    private let encoder: GhosttyMouseEncoder
    private let event: GhosttyMouseEvent
    private var geometry: MouseGeometry?
    private var lastReport: Report?

    public convenience init() throws(TerminalError) {
        try self.init(allocator: nil)
    }

    init(allocator: UnsafePointer<GhosttyAllocator>?) throws(TerminalError) {
        var madeEncoder: GhosttyMouseEncoder?
        try check(ghostty_mouse_encoder_new(allocator, &madeEncoder), "ghostty_mouse_encoder_new")
        guard let madeEncoder else { throw .library(call: "ghostty_mouse_encoder_new", code: 0) }
        var madeEvent: GhosttyMouseEvent?
        let result = ghostty_mouse_event_new(allocator, &madeEvent)
        guard result == GHOSTTY_SUCCESS, let madeEvent else {
            ghostty_mouse_encoder_free(madeEncoder)
            throw TerminalError(result, call: "ghostty_mouse_event_new")
        }
        encoder = madeEncoder
        event = madeEvent
    }

    deinit {
        ghostty_mouse_event_free(event)
        ghostty_mouse_encoder_free(encoder)
    }

    /// The report bytes, or none when the program has not asked for this kind of event.
    public func encode(
        _ mouseEvent: MouseEvent,
        geometry: MouseGeometry,
        for terminal: Terminal
    ) throws(TerminalError) -> [UInt8] {
        let position = GhosttyMousePosition(x: Float(mouseEvent.x), y: Float(mouseEvent.y))
        guard position.x.isFinite, position.y.isFinite else { throw .invalidArgument("position") }
        if geometry != self.geometry {
            var size = try geometry.ghostty()
            try check(ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size), "ghostty_mouse_encoder_set(SIZE)")
            self.geometry = geometry
            lastReport = nil
        }
        terminal.enter()
        defer { terminal.leave() }
        // The library's own repeat check forgets the last cell on every set_from_terminal, which
        // each event needs to see the live modes, so repeats are caught here instead.
        var modes: UInt8 = 0
        for (bit, mode) in Self.mouseModes.enumerated() where terminal.isEnabled(mode) { modes |= 1 << bit }
        let report = Report(cell: geometry.cell(x: position.x, y: position.y), terminal: terminal, modes: modes)
        if let lastReport, lastReport.terminal !== terminal || lastReport.modes != modes {
            self.lastReport = nil
        }
        if mouseEvent.action == .motion, !terminal.isEnabled(.mouseSGRPixels), lastReport?.cell == report.cell { return [] }
        try check(ghostty_mouse_encoder_set_from_terminal(encoder, terminal.handle), "ghostty_mouse_encoder_set_from_terminal")
        var pressed = mouseEvent.isAnyButtonPressed
        try check(
            ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed),
            "ghostty_mouse_encoder_set(ANY_BUTTON_PRESSED)")
        let action = switch mouseEvent.action {
        case .press: GHOSTTY_MOUSE_ACTION_PRESS
        case .release: GHOSTTY_MOUSE_ACTION_RELEASE
        case .motion: GHOSTTY_MOUSE_ACTION_MOTION
        }
        try check(ghostty_mouse_event_set_action(event, action), "ghostty_mouse_event_set_action")
        if let button = mouseEvent.button {
            try check(ghostty_mouse_event_set_button(event, button.ghostty), "ghostty_mouse_event_set_button")
        } else {
            try check(ghostty_mouse_event_clear_button(event), "ghostty_mouse_event_clear_button")
        }
        try check(ghostty_mouse_event_set_mods(event, mouseEvent.modifiers.rawValue), "ghostty_mouse_event_set_mods")
        try check(ghostty_mouse_event_set_position(event, position), "ghostty_mouse_event_set_position")
        var written = 0
        let encoded = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 64) { buffer in
            let result = ghostty_mouse_encoder_encode(encoder, event, buffer.baseAddress, buffer.count, &written)
            return (result, Array(buffer.prefix(result == GHOSTTY_SUCCESS ? written : 0)))
        }
        try check(encoded.0, "ghostty_mouse_encoder_encode")
        if !encoded.1.isEmpty { lastReport = report }
        return encoded.1
    }
}
