import AppKit
import PliDesign
import PliRender

/// What a quit capture shows.
public struct QuitScene: Sendable {
    /// The keyboard ring, which the card draws while it holds the keys, as it does when it opens.
    public var showsFocus = true
    /// Focus on Cancel and not on Quit, as after a Tab.
    public var cancelFocused = false

    /// The card's size in points, for a capture that crops to it.
    public static var cardSize: CGSize { QuitGeometry().size }

    public init() {}
}

/// The quit confirmation open over a canvas scene, for the review captures of SPEC 16.2. It runs on synthetic sessions
/// only.
extension CanvasCapture {
    public func renderQuitConfirm(
        over scene: CaptureScene, window: CGSize, state: QuitScene
    ) throws(CaptureError) -> (image: CGImage, blurDrawn: Bool) {
        let layers = QuitLayer()
        let drawing = QuitDrawing(
            palette: appearance, focused: state.cancelFocused ? .cancel : .quit, showsFocus: state.showsFocus, scale: scale)
        return try renderOverlayCard(over: scene, window: window, cardSize: QuitGeometry().size) { card in
            card.content.addSublayer(layers)
            layers.update(drawing)
        }
    }
}
