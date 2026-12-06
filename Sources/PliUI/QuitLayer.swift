import AppKit
import PliDesign
import QuartzCore

/// Everything the quit card draws, apart from where it sits.
struct QuitDrawing: Equatable {
    var palette: Appearance = .graphite
    var focused: QuitControl = .quit
    var showsFocus = false
    var scale: CGFloat = 2
}

/// The quit card's content as layers in the card, so a capture draws it with the card. It sits in ``CardLayer/content``
/// and draws nothing until told; nothing in it animates.
final class QuitLayer: QuietLayer {
    private let geometry = QuitGeometry()
    private let title = TextLayer()
    private let line = TextLayer()
    private let cancel = HairlineButtonLayer()
    private let quit = HairlineButtonLayer()
    private let focusRing = QuietShapeLayer()

    override init() {
        super.init()
        for layer in [title, line, cancel, quit, focusRing] as [CALayer] { addSublayer(layer) }
        focusRing.fillColor = nil
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func update(_ drawing: QuitDrawing) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = drawing.palette.tokens
        let scale = drawing.scale
        frame = CGRect(origin: .zero, size: geometry.size)

        title.set(QuitConfirmText.title, font: Fonts.display, color: tokens[.text], scale: scale)
        title.place(x: geometry.title.minX, centerY: geometry.title.midY, width: geometry.title.width)
        line.set(QuitConfirmText.line, font: Fonts.name, color: tokens[.textDim], scale: scale)
        line.place(x: geometry.line.minX, centerY: geometry.line.midY, width: geometry.line.width)
        cancel.update(QuitConfirmText.cancel, in: geometry.cancel, tokens: tokens, scale: scale)
        quit.update(QuitConfirmText.quit, in: geometry.quit, emphasis: .primary, tokens: tokens, scale: scale)

        guard drawing.showsFocus else {
            focusRing.isHidden = true
            return
        }
        focusRing.isHidden = false
        focusRing.frame = bounds
        focusRing.strokeColor = tokens[.text]
        focusRing.lineWidth = Metrics.Sidebar.focusRing
        focusRing.path = CardShape.path(in: geometry.rect(of: drawing.focused).insetBy(dx: -2, dy: -2), radius: Metrics.ViewSwitch.radius + 2)
    }
}
