import CoreGraphics
import PliDesign

/// One thing in the settings card that takes a click or a key.
enum SettingsControl: Hashable {
    case icon(AppIcon)
    case textSmaller
    case textBigger
    case textReset
    case option(OptionKey)
    case usage(Bool)
    case done
}

/// Where each part of the settings card sits, in points counted down from the card's top left (SPEC 11.5).
struct SettingsGeometry: Equatable {
    typealias Metric = Metrics.Settings

    var size: CGSize { CGSize(width: Metric.width, height: foot.maxY + Metric.padding) }

    /// The smallest host the card sits whole in, with its margin on every side.
    var minimumHost: CGSize {
        CGSize(width: size.width + 2 * Metric.windowMargin, height: size.height + 2 * Metric.windowMargin)
    }

    private var content: CGFloat { Metric.contentWidth }
    private var left: CGFloat { Metric.padding }

    var title: CGRect { CGRect(x: left, y: Metric.padding, width: content, height: Metric.titleLine) }

    // Sections run down the card: a label, 12 pt, the control.
    var iconsLabel: CGRect { label(below: title, gap: Metric.titleGap) }
    var tilesTop: CGFloat { iconsLabel.maxY + Metric.labelGap }
    func tile(_ icon: AppIcon) -> CGRect {
        let index = CGFloat(AppIcon.allCases.firstIndex(of: icon) ?? 0)
        return CGRect(x: left + index * (Metric.tile + Metric.tileGap), y: tilesTop, width: Metric.tile, height: Metric.tile)
    }
    func tileName(_ icon: AppIcon) -> CGRect {
        let tile = tile(icon)
        return CGRect(x: tile.minX, y: tile.maxY + Metric.nameGap, width: tile.width, height: Metric.nameLine)
    }
    private var tilesBottom: CGFloat { tileName(.field).maxY }

    var textLabel: CGRect { label(at: tilesBottom + Metric.sectionGap) }
    var stepper: CGRect {
        CGRect(x: left, y: textLabel.maxY + Metric.labelGap, width: Metric.stepperWidth, height: Metrics.ViewSwitch.height)
    }
    var reset: CGRect {
        CGRect(x: stepper.maxX + Metric.resetGap, y: stepper.minY, width: Metric.hit, height: stepper.height)
    }
    var note: CGRect {
        CGRect(x: left, y: stepper.maxY + Metric.noteGap, width: content, height: Metric.nameLine)
    }

    var optionLabel: CGRect { label(at: note.maxY + Metric.sectionGap) }
    var optionControl: CGRect { control(under: optionLabel) }

    var usageLabel: CGRect { label(at: optionControl.maxY + Metric.sectionGap) }
    var usageControl: CGRect {
        CGRect(x: left, y: usageLabel.maxY + Metric.labelGap, width: Metric.stepperWidth, height: Metrics.ViewSwitch.height)
    }
    /// Two lines: what is counted, then what never is.
    var usageNote: CGRect {
        CGRect(x: left, y: usageControl.maxY + Metric.noteGap, width: content, height: 2 * Metric.nameLine)
    }

    var foot: CGRect { footRect(below: usageNote.maxY) }
    var done: CGRect {
        CGRect(x: left + content - Metric.doneSize.width, y: foot.minY, width: Metric.doneSize.width, height: Metric.doneSize.height)
    }
    var version: CGRect {
        CGRect(x: left, y: foot.minY, width: content - Metric.doneSize.width - Metric.padding, height: Metric.doneSize.height)
    }

    private func label(below rect: CGRect, gap: CGFloat) -> CGRect { label(at: rect.maxY + gap) }
    private func label(at y: CGFloat) -> CGRect { CGRect(x: left, y: y, width: content, height: Metric.labelLine) }
    private func control(under label: CGRect) -> CGRect {
        CGRect(x: left, y: label.maxY + Metric.labelGap, width: content, height: Metrics.ViewSwitch.height)
    }
    private func footRect(below y: CGFloat) -> CGRect {
        CGRect(x: left, y: y + Metric.sectionGap, width: content, height: Metric.doneSize.height)
    }

    /// The `index`th of `count` segments of a control: 24 pt tall, 3 pt in, as the view switch's current segment is.
    static func segment(_ index: Int, of count: Int, in control: CGRect) -> CGRect {
        let inset = (control.height - Metrics.ViewSwitch.segmentHeight) / 2
        let width = (control.width - 2 * inset) / CGFloat(count)
        return CGRect(
            x: control.minX + inset + CGFloat(index) * width, y: control.minY + inset, width: width,
            height: Metrics.ViewSwitch.segmentHeight)
    }

    /// The stepper's minus and plus segments, a third of it each, with the value between.
    func stepperPart(_ control: SettingsControl) -> CGRect {
        switch control {
        case .textSmaller: Self.segment(0, of: 3, in: stepper)
        case .textBigger: Self.segment(2, of: 3, in: stepper)
        default: Self.segment(1, of: 3, in: stepper)
        }
    }

    /// The rectangle that takes a click for `control`.
    func rect(of control: SettingsControl) -> CGRect {
        switch control {
        case .icon(let icon): tile(icon).union(tileName(icon))
        case .textSmaller, .textBigger: stepperPart(control)
        case .textReset: reset
        case .option(let key): Self.segment(OptionKey.allCases.firstIndex(of: key) ?? 0, of: 3, in: optionControl)
        case .usage(let on): Self.segment(on ? 0 : 1, of: 2, in: usageControl)
        case .done: done
        }
    }

    /// The control under a point, given whether Reset is showing.
    func control(at point: CGPoint, showsReset: Bool) -> SettingsControl? {
        var all: [SettingsControl] = AppIcon.allCases.map(SettingsControl.icon)
        all += [.textSmaller, .textBigger] + (showsReset ? [.textReset] : [])
        all += OptionKey.allCases.map(SettingsControl.option)
        all += [.usage(true), .usage(false)]
        all.append(.done)
        return all.first { rect(of: $0).contains(point) }
    }
}
