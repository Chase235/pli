import CoreGraphics
import PliDesign

/// One thing in the quit card that takes a click or a key.
enum QuitControl: Hashable {
    case cancel
    case quit
}

/// Where each part of the quit card sits, in points counted down from its top left (SPEC 11.10). Every length is one
/// settings already holds, so the card is settings' own form at a smaller size.
struct QuitGeometry: Equatable {
    typealias Metric = Metrics.QuitConfirm

    var size: CGSize { CGSize(width: Metric.width, height: Metric.height) }

    var title: CGRect { CGRect(x: Metric.padding, y: Metric.padding, width: Metric.contentWidth, height: Metric.titleLine) }
    var line: CGRect { CGRect(x: Metric.padding, y: title.maxY + Metric.lineGap, width: Metric.contentWidth, height: Metric.line) }

    /// Quit takes the right edge, where Done sits in settings, and Cancel sits beside it.
    var quit: CGRect {
        CGRect(
            x: Metric.padding + Metric.contentWidth - Metric.button.width, y: line.maxY + Metric.footGap, width: Metric.button.width,
            height: Metric.button.height)
    }
    var cancel: CGRect {
        CGRect(x: quit.minX - Metric.buttonGap - Metric.button.width, y: quit.minY, width: Metric.button.width, height: Metric.button.height)
    }

    func rect(of control: QuitControl) -> CGRect {
        switch control {
        case .cancel: cancel
        case .quit: quit
        }
    }

    func control(at point: CGPoint) -> QuitControl? {
        [QuitControl.cancel, .quit].first { rect(of: $0).contains(point) }
    }
}
