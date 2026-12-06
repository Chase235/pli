import PliProtocol
import PliTerminal

/// The one seam between a leaf's input and its helper.
///
/// Keys, committed text, pastes and mouse events leave here as Key, Paste and Mouse messages, and the helper encodes
/// each against its own terminal, because the mirror can lag a mode change by the output still in flight (SPEC
/// 8.4). The session manager sends focus the same way. Nothing here encodes a byte; the mirror only says whether
/// the program asked for mouse reports, which decides whether the mouse selects in the leaf instead.
@MainActor
final class LeafInput {
    enum PasteResult: Hashable, Sendable {
        case sent
        case nothing
        case tooLarge
    }

    /// Half of what a link holds, so a paste that gets this far always fits beside what already waits.
    static let maxPasteBytes = 16 << 20

    var optionAsAlt = OptionAsAlt.always

    private let terminal: (SessionID) -> Terminal?
    private let send: (SessionID, InputItem) -> Void

    init(terminal: @escaping (SessionID) -> Terminal?, send: @escaping (SessionID, InputItem) -> Void) {
        self.terminal = terminal
        self.send = send
    }

    /// Whether Option skips the text input system and reaches the program as Alt.
    func sendsAlt(_ modifiers: KeyModifiers) -> Bool {
        optionAsAlt.sendsAlt(modifiers)
    }

    /// Whether the program asked for mouse reports. Otherwise the mouse selects and scrolls in the leaf.
    func reportsMouse(for id: SessionID) -> Bool {
        terminal(id)?.isMouseTrackingEnabled ?? false
    }

    /// A key, with the text the layout or an input method gave it. Text too long for one key goes as a paste.
    func key(_ event: KeyEvent, to id: SessionID) {
        guard event.text.utf8.count <= KeyInput.maxTextBytes else {
            text(event.text, to: id)
            return
        }
        send(id, .key(Self.message(event, optionAsAlt: optionAsAlt)))
    }

    /// Text committed outside a key press, as from the character viewer. Control characters never come from
    /// composition, so they are dropped.
    @discardableResult
    func text(_ text: String, to id: SessionID) -> Bool {
        let printable = text.unicodeScalars.filter { $0.value >= 0x20 && !(0x7F...0x9F).contains($0.value) }
        guard !printable.isEmpty else { return false }
        send(id, .paste(text: String(String.UnicodeScalarView(printable)), source: .text))
        return true
    }

    /// The helper decides whether the paste could run a command, against the program's live modes, and the
    /// session manager hears when it asks the user first.
    func paste(_ text: String, to id: SessionID) -> PasteResult {
        guard !text.isEmpty else { return .nothing }
        guard text.utf8.count <= Self.maxPasteBytes else { return .tooLarge }
        send(id, .paste(text: text, source: .clipboard))
        return .sent
    }

    func mouse(_ events: [MouseEvent], geometry: MouseGeometry, to id: SessionID) {
        let grid = MouseInput.Geometry(
            screenWidth: UInt32(clamping: max(1, geometry.screenWidth)), screenHeight: UInt32(clamping: max(1, geometry.screenHeight)),
            cellWidth: UInt32(clamping: max(1, geometry.cellWidth)), cellHeight: UInt32(clamping: max(1, geometry.cellHeight)))
        for event in events {
            send(id, .mouse(Self.message(event, geometry: grid)))
        }
    }

    static func message(_ event: KeyEvent, optionAsAlt: OptionAsAlt) -> KeyInput {
        let action: KeyInput.Action = switch event.action {
        case .press: .press
        case .release: .release
        case .repeat: .repeat
        }
        let option: KeyInput.OptionAsAlt = switch optionAsAlt {
        case .never: .never
        case .always: .always
        case .leftOnly: .left
        case .rightOnly: .right
        }
        return KeyInput(
            sequence: 0, key: event.key.rawValue, action: action, modifiers: InputModifiers(rawValue: event.modifiers.rawValue),
            consumedModifiers: event.consumedModifiers.map { InputModifiers(rawValue: $0.rawValue) }, text: event.text,
            unshiftedCodepoint: event.unshiftedCodepoint, isComposing: event.isComposing, optionAsAlt: option)
    }

    static func message(_ event: MouseEvent, geometry: MouseInput.Geometry) -> MouseInput {
        let action: MouseInput.Action = switch event.action {
        case .press: .press
        case .release: .release
        case .motion: .motion
        }
        let button: MouseInput.Button? = event.button.map { button in
            switch button {
            case .left: .left
            case .right: .right
            case .middle: .middle
            case .wheelUp: .wheelUp
            case .wheelDown: .wheelDown
            case .wheelLeft: .wheelLeft
            case .wheelRight: .wheelRight
            case .back: .back
            case .forward: .forward
            case .button10: .button10
            case .button11: .button11
            }
        }
        return MouseInput(
            action: action, button: button, modifiers: InputModifiers(rawValue: event.modifiers.rawValue), x: event.x, y: event.y,
            isAnyButtonPressed: event.isAnyButtonPressed, geometry: geometry)
    }
}
