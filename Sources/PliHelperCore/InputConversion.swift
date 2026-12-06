import PliProtocol
import PliTerminal

extension KeyEvent {
    init(_ input: KeyInput) {
        let action: KeyAction = switch input.action {
        case .press: .press
        case .release: .release
        case .repeat: .repeat
        }
        self.init(
            key: Key(rawValue: input.key) ?? .unidentified, action: action,
            modifiers: KeyModifiers(rawValue: input.modifiers.rawValue),
            consumedModifiers: input.consumedModifiers.map { KeyModifiers(rawValue: $0.rawValue) }, text: input.text,
            unshiftedCodepoint: input.unshiftedCodepoint, isComposing: input.isComposing)
    }
}

extension OptionAsAlt {
    init(_ value: KeyInput.OptionAsAlt) {
        self = switch value {
        case .never: .never
        case .always: .always
        case .left: .leftOnly
        case .right: .rightOnly
        }
    }
}

extension PasteSource {
    init(_ source: PasteInput.Source) {
        self = source == .clipboard ? .clipboard : .text
    }
}

extension MouseEvent {
    init(_ input: MouseInput) {
        let action: MouseAction = switch input.action {
        case .press: .press
        case .release: .release
        case .motion: .motion
        }
        let button: MouseButton? = input.button.map { button in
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
        self.init(
            action: action, button: button, modifiers: KeyModifiers(rawValue: input.modifiers.rawValue), x: input.x,
            y: input.y, isAnyButtonPressed: input.isAnyButtonPressed)
    }
}

extension MouseGeometry {
    init(_ geometry: MouseInput.Geometry) {
        self.init(
            screenWidth: Int(geometry.screenWidth), screenHeight: Int(geometry.screenHeight),
            cellWidth: Int(geometry.cellWidth), cellHeight: Int(geometry.cellHeight), paddingTop: Int(geometry.paddingTop),
            paddingBottom: Int(geometry.paddingBottom), paddingLeft: Int(geometry.paddingLeft),
            paddingRight: Int(geometry.paddingRight))
    }
}
