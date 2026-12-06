import AppKit
import ImageIO
import PliDesign
import QuartzCore

/// Where the icon artwork sits: the app's Resources when bundled, and the repository's own folder for a build run from
/// the package.
@MainActor
enum AppIconImages {
    private static var cache: [String: CGImage] = [:]
    /// More folders that hold `AppIcons`, for a process that is not the app, such as the test runner.
    static var searchFolders: [URL] = []

    static func url(_ name: String) -> URL? {
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL { candidates.append(resources.appending(path: "AppIcons/\(name).png")) }
        candidates += searchFolders.map { $0.appending(path: "AppIcons/\(name).png") }
        var folder = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<8 {
            guard let current = folder else { break }
            candidates.append(current.appending(path: "Resources/AppIcons/\(name).png"))
            folder = current.deletingLastPathComponent()
        }
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static var cachedCount: Int { cache.count }

    static func dropCache() { cache = [:] }

    /// Loads every tile now, which makes the first use of ImageIO here and not on the first open. Returns how many
    /// tiles it holds.
    @discardableResult
    static func warm() -> Int {
        AppIcon.allCases.filter { tile($0) != nil }.count
    }

    /// The icon in the Dock's form, 1024 px with its margin and shadow.
    static func dock(_ icon: AppIcon) -> NSImage? {
        url(icon.rawValue).flatMap { NSImage(contentsOf: $0) }
    }

    /// The icon in the tile's form: the shape alone, 384 px.
    static func tile(_ icon: AppIcon) -> CGImage? {
        let name = "\(icon.rawValue)-tile"
        if let cached = cache[name] { return cached }
        guard let url = url(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        cache[name] = image
        return image
    }
}

/// Everything the settings card draws, apart from where it sits.
struct SettingsDrawing: Equatable {
    var palette: Appearance = .graphite
    var icon: AppIcon = .field
    var hoveredIcon: AppIcon?
    var sizeText = "13 pt"
    var note = ""
    var showsReset = false
    var canShrink = true
    var canGrow = true
    var option: OptionKey = .both
    var sharesUsage = true
    var version = ""
    var focused: SettingsControl?
    var showsFocus = false
    var scale: CGFloat = 2
}

/// The settings card's content as layers in the card, so a capture draws it with the card. It sits in
/// ``CardLayer/content`` and draws nothing until told; nothing in it animates.
final class SettingsLayer: QuietLayer {
    private let geometry = SettingsGeometry()
    private let title = TextLayer()
    private let version = TextLayer()
    private let labels = (0..<4).map { _ in TextLayer() }
    private let usageNotes = (0..<2).map { _ in TextLayer() }
    private var tiles: [AppIcon: QuietLayer] = [:]
    private var names: [AppIcon: TextLayer] = [:]
    private let chosenRing = QuietShapeLayer()
    private let hoverRing = QuietShapeLayer()
    private let option = SegmentedLayer(count: 3)
    private let usage = SegmentedLayer(count: 2)
    static let usageTitles = ["On", "Off"]
    static let usageLines = ["Counts each install and each day you use pli, with its version and macOS.", "Nothing from your sessions."]
    private let stepper = QuietLayer()
    private let stepperValue = TextLayer()
    private let minus = QuietShapeLayer()
    private let plus = QuietShapeLayer()
    private let reset = TextLayer()
    private let note = TextLayer()
    private let done = HairlineButtonLayer()
    private let focusRing = QuietShapeLayer()

    override init() {
        super.init()
        for layer in [
            title, version, note, stepper, stepperValue, minus, plus, reset, done, option, usage,
        ] as [CALayer] {
            addSublayer(layer)
        }
        for label in labels + usageNotes { addSublayer(label) }
        for icon in AppIcon.allCases {
            let tile = QuietLayer()
            tile.contentsGravity = .resize
            tile.magnificationFilter = .trilinear
            tile.minificationFilter = .trilinear
            tiles[icon] = tile
            addSublayer(tile)
            let name = TextLayer()
            names[icon] = name
            addSublayer(name)
        }
        for ring in [chosenRing, hoverRing, focusRing] {
            ring.fillColor = nil
            addSublayer(ring)
        }
        stepper.cornerRadius = Metrics.ViewSwitch.radius
        stepper.cornerCurve = .continuous
        stepper.borderWidth = Metrics.hairline
        for glyph in [minus, plus] {
            glyph.fillColor = nil
            glyph.lineWidth = Metrics.Settings.stepperStroke
            glyph.lineCap = .butt
        }
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// A tile's icon shape, as a continuous corner the size of the icon's own.
    static func tileRadius() -> CGFloat { 185.4 * Metrics.Settings.tile / 824 }

    @MainActor
    func update(_ drawing: SettingsDrawing) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = drawing.palette.tokens
        let scale = drawing.scale
        let m = Metrics.Settings.self
        frame = CGRect(origin: .zero, size: geometry.size)

        title.set("Settings", font: Fonts.display, color: tokens[.text], scale: scale)
        title.place(x: geometry.title.minX, centerY: geometry.title.midY, width: geometry.title.width)
        let sections = [
            ("App icon", geometry.iconsLabel), ("Text size", geometry.textLabel), ("Option key", geometry.optionLabel),
            ("Usage counts", geometry.usageLabel),
        ]
        for (label, (text, rect)) in zip(labels, sections) {
            label.set(text, font: Fonts.label, color: tokens[.textFaint], kern: Fonts.labelKern, scale: scale)
            label.place(x: rect.minX, centerY: rect.midY, width: rect.width)
        }

        for icon in AppIcon.allCases {
            guard let tile = tiles[icon], let name = names[icon] else { continue }
            tile.frame = geometry.tile(icon)
            tile.contents = AppIconImages.tile(icon)
            tile.contentsScale = scale
            let chosen = icon == drawing.icon
            name.set(icon.title, font: Fonts.label, color: tokens[chosen ? .text : .textDim], alignment: .left, scale: scale)
            let rect = geometry.tileName(icon)
            name.place(x: rect.minX, centerY: rect.midY, width: rect.width)
        }
        ring(chosenRing, around: drawing.icon, width: m.chosenRing, color: tokens[.accent], visible: true)
        if let hovered = drawing.hoveredIcon, hovered != drawing.icon {
            ring(hoverRing, around: hovered, width: m.hoverRing, color: tokens[.hairlineActive], visible: true)
        } else {
            hoverRing.isHidden = true
        }

        option.update(
            frame: geometry.optionControl, titles: OptionKey.allCases.map(\.title),
            current: OptionKey.allCases.firstIndex(of: drawing.option) ?? 0, tokens: tokens, scale: scale)
        usage.update(
            frame: geometry.usageControl, titles: Self.usageTitles, current: drawing.sharesUsage ? 0 : 1, tokens: tokens, scale: scale)
        for (index, (layer, line)) in zip(usageNotes, Self.usageLines).enumerated() {
            let lineHeight = geometry.usageNote.height / 2
            layer.set(line, font: Fonts.label, color: tokens[.textFaint], scale: scale)
            layer.place(
                x: geometry.usageNote.minX, centerY: geometry.usageNote.minY + lineHeight * (CGFloat(index) + 0.5),
                width: geometry.usageNote.width)
        }

        stepper.frame = geometry.stepper
        stepper.borderColor = tokens[.hairline]
        stepper.isHidden = false
        let center = geometry.stepperPart(.textReset)
        stepperValue.set(
            drawing.sizeText, font: Fonts.stepperValue, color: tokens[.text], alignment: .center, scale: scale)
        stepperValue.place(x: center.minX, centerY: center.midY, width: center.width)
        glyph(minus, in: geometry.stepperPart(.textSmaller), plus: false, enabled: drawing.canShrink, tokens: tokens)
        glyph(plus, in: geometry.stepperPart(.textBigger), plus: true, enabled: drawing.canGrow, tokens: tokens)
        reset.isHidden = !drawing.showsReset
        if drawing.showsReset {
            reset.set("Reset", font: Fonts.name, color: tokens[.textDim], alignment: .center, scale: scale)
            reset.place(x: geometry.reset.minX, centerY: geometry.reset.midY, width: geometry.reset.width)
        }
        note.set(drawing.note, font: Fonts.label, color: tokens[.textFaint], scale: scale)
        note.place(x: geometry.note.minX, centerY: geometry.note.midY, width: geometry.note.width)

        version.set(drawing.version, font: Fonts.data, color: tokens[.textFaint], scale: scale)
        version.place(x: geometry.version.minX, centerY: geometry.version.midY, width: geometry.version.width)
        done.update("Done", in: geometry.done, tokens: tokens, scale: scale)

        placeFocus(drawing, tokens: tokens)
    }

    private func ring(_ layer: QuietShapeLayer, around icon: AppIcon, width: CGFloat, color: CGColor, visible: Bool) {
        let m = Metrics.Settings.self
        let reach = m.ringOffset + width / 2
        let rect = geometry.tile(icon).insetBy(dx: -reach, dy: -reach)
        layer.isHidden = !visible
        layer.frame = bounds
        layer.path = CardShape.path(in: rect, radius: Self.tileRadius() + reach)
        layer.strokeColor = color
        layer.lineWidth = width
    }

    private func glyph(_ layer: QuietShapeLayer, in rect: CGRect, plus: Bool, enabled: Bool, tokens: AppearanceTokens) {
        let half = Metrics.Settings.stepperGlyph / 2
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX - half, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX + half, y: rect.midY))
        if plus {
            path.move(to: CGPoint(x: rect.midX, y: rect.midY - half))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.midY + half))
        }
        layer.frame = bounds
        layer.path = path
        layer.strokeColor = tokens[enabled ? .textDim : .textFaint]
    }

    private func placeFocus(_ drawing: SettingsDrawing, tokens: AppearanceTokens) {
        guard drawing.showsFocus, let control = drawing.focused else {
            focusRing.isHidden = true
            return
        }
        focusRing.isHidden = false
        focusRing.frame = bounds
        focusRing.strokeColor = tokens[.text]
        focusRing.lineWidth = Metrics.Sidebar.focusRing
        switch control {
        case .icon(let icon):
            let reach = Metrics.Settings.focusOffset + Metrics.Sidebar.focusRing / 2
            focusRing.path = CardShape.path(
                in: geometry.tile(icon).insetBy(dx: -reach, dy: -reach), radius: Self.tileRadius() + reach)
        case .done:
            focusRing.path = CardShape.path(in: geometry.rect(of: control).insetBy(dx: -2, dy: -2), radius: Metrics.ViewSwitch.radius + 2)
        default:
            focusRing.path = CardShape.path(in: geometry.rect(of: control), radius: Metrics.ViewSwitch.segmentRadius)
        }
    }
}

/// The view switch's shape with `count` segments: a hairline outline, the current segment on `surfaceRaised`, and the
/// labels brightest on the current one.
final class SegmentedLayer: QuietLayer {
    private let segment = QuietLayer()
    private let titles: [TextLayer]

    init(count: Int) {
        titles = (0..<count).map { _ in TextLayer() }
        super.init()
        cornerRadius = Metrics.ViewSwitch.radius
        cornerCurve = .continuous
        borderWidth = Metrics.hairline
        segment.cornerRadius = Metrics.ViewSwitch.segmentRadius
        segment.cornerCurve = .continuous
        addSublayer(segment)
        for title in titles { addSublayer(title) }
    }

    override init(layer: Any) {
        titles = (layer as? SegmentedLayer)?.titles ?? []
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func update(frame outer: CGRect, titles texts: [String], current: Int, tokens: AppearanceTokens, scale: CGFloat) {
        frame = outer
        borderColor = tokens[.hairline]
        let local = CGRect(origin: .zero, size: outer.size)
        segment.frame = SettingsGeometry.segment(current, of: titles.count, in: local)
        // The card fills with surfaceRaised in Graphite, so the current segment takes the palette's selection fill.
        segment.backgroundColor = tokens[tokens.appearance.paletteSelection]
        for (index, (layer, text)) in zip(titles, texts).enumerated() {
            layer.set(text, font: Fonts.name, color: tokens[index == current ? .text : .textDim], alignment: .center, scale: scale)
            let rect = SettingsGeometry.segment(index, of: titles.count, in: local)
            layer.place(x: rect.minX, centerY: rect.midY, width: rect.width)
        }
    }
}

extension Fonts {
    @MainActor static let stepperValue = NSFont.monospacedSystemFont(ofSize: Typography.stepperValue, weight: .regular)
}
