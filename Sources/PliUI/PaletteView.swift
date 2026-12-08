import AppKit
import PliDesign

extension Fonts {
    /// Light SF Pro at the display size, for the palette's query.
    static let paletteField = NSFont.systemFont(ofSize: Typography.paletteField, weight: .light)
}

enum PaletteText {
    static let header = "Run or open"
    static let hint = "Search commands and frames"
    static let empty = "No matches"
}

/// The palette's rows, drawn in one pass (SPEC 13): the action, its target and its shortcut. Selection and matches
/// show by brightness and a fill of the palette's own, never the system accent.
@MainActor
final class PaletteRowsView: NSView {
    var palette: Appearance = .graphite { didSet { if palette != oldValue { needsDisplay = true } } }
    var geometry = PaletteGeometry(width: 0, matches: 0) { didSet { if geometry != oldValue { needsDisplay = true } } }
    var rows: [PaletteModel.Row] = [] { didSet { needsDisplay = true } }
    var selection = 0 { didSet { if selection != oldValue { needsDisplay = true } } }
    /// Whether the query has text, which sets the unmatched part of a title a step dimmer than its matches.
    var isFiltering = false
    /// What the list says when it has no rows.
    var emptyText = PaletteText.empty { didSet { if emptyText != oldValue { needsDisplay = true } } }
    var onChoose: ((Int) -> Void)?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let tokens = palette.tokens
        guard !rows.isEmpty else {
            let line = NSAttributedString(
                string: emptyText, attributes: [.font: Fonts.name, .foregroundColor: tokens.nsColor(.textDim)])
            line.draw(at: textOrigin(in: geometry.rowRect(0), height: line.size().height))
            return
        }
        for (index, row) in rows.enumerated() {
            let rect = geometry.rowRect(index)
            let selected = index == selection
            if selected {
                tokens.nsColor(palette.paletteSelection).setFill()
                NSBezierPath(roundedRect: rect, xRadius: Metrics.Sidebar.rowRadius, yRadius: Metrics.Sidebar.rowRadius).fill()
            }
            draw(row, in: rect, selected: selected, tokens: tokens)
        }
    }

    private func draw(_ row: PaletteModel.Row, in rect: CGRect, selected: Bool, tokens: AppearanceTokens) {
        let inset = Metrics.CommandPalette.padding - Metrics.CommandPalette.listInset
        var textRect = rect.insetBy(dx: inset, dy: 0)
        if let right = row.entry.shortcut?.written ?? row.entry.trailing {
            let written = NSAttributedString(
                string: right,
                attributes: [.font: Fonts.data, .foregroundColor: tokens.nsColor(selected ? .text : .textDim)])
            let size = written.size()
            written.draw(at: NSPoint(x: textRect.maxX - size.width, y: textOrigin(in: rect, height: size.height).y))
            textRect.size.width -= size.width.rounded(.up) + Metrics.CommandPalette.columnGap
        }
        let label = Self.label(row, selected: selected, filtering: isFiltering, tokens: tokens)
        let height = label.size().height
        label.draw(with: CGRect(x: textRect.minX, y: textOrigin(in: rect, height: height).y, width: max(0, textRect.width), height: ceil(height)),
                   options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin])
    }

    /// The action, then its target in the data face, each with its matched characters one step brighter than the rest.
    static func label(_ row: PaletteModel.Row, selected: Bool, filtering: Bool, tokens: AppearanceTokens) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        func run(_ text: String, font: NSFont, hits: Set<Int>, base: ColorToken, extra: CGFloat = 0) -> NSAttributedString {
            let out = NSMutableAttributedString()
            for (offset, character) in text.enumerated() {
                let bright = selected || hits.contains(offset)
                var attributes: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: tokens.nsColor(bright ? .text : base), .paragraphStyle: paragraph,
                ]
                if extra != 0, offset == text.count - 1 { attributes[.kern] = extra }
                out.append(NSAttributedString(string: String(character), attributes: attributes))
            }
            return out
        }
        let titleBase: ColorToken = filtering ? .textDim : .text
        let label = NSMutableAttributedString()
        let hasDetail = row.entry.detail != nil
        label.append(run(row.entry.title, font: Fonts.name, hits: row.titleHits, base: titleBase,
                         extra: hasDetail ? Metrics.CommandPalette.columnGap : 0))
        if let detail = row.entry.detail { label.append(run(detail, font: Fonts.data, hits: row.detailHits, base: .textDim)) }
        return label
    }

    /// Text sits at the row's vertical middle, rounded down so it lands on a whole point.
    private func textOrigin(in rect: CGRect, height: CGFloat) -> NSPoint {
        NSPoint(x: rect.minX + Metrics.CommandPalette.padding - Metrics.CommandPalette.listInset, y: rect.minY + ((rect.height - height) / 2).rounded(.down))
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = geometry.row(at: point), rows.indices.contains(index) { onChoose?(index) }
    }
}

/// A single-line query field in light display type. It takes the palette's colors, so the system accent never
/// reaches the caret, the selection or a focus ring.
@MainActor
final class PaletteField: NSTextField {
    var palette: Appearance = .graphite { didSet { if palette != oldValue { restyle() } } }
    /// The words the empty field shows.
    var hint = PaletteText.hint { didSet { if hint != oldValue { restyle() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        cell?.isScrollable = true
        cell?.wraps = false
        font = Fonts.paletteField
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func restyle() {
        let tokens = palette.tokens
        textColor = tokens.nsColor(.text)
        placeholderAttributedString = NSAttributedString(
            string: hint, attributes: [.font: Fonts.paletteField, .foregroundColor: tokens.nsColor(.textDim)])
        styleEditor()
    }

    /// The field editor is shared by the window, so its caret and selection take the palette's colors each time the
    /// field takes focus.
    func styleEditor() {
        guard let editor = currentEditor() as? NSTextView else { return }
        editor.takePliColors(palette.tokens)
    }
}

/// A plain container that counts y down from its top, as the card's parts are laid out.
final class TopDownView: NSView {
    override var isFlipped: Bool { true }
}

/// The card: the header, the field and the rows on a card at the overlay depth, with no animation in or out.
@MainActor
final class PaletteCardView: NSView, NSTextFieldDelegate {
    let cardView = CardView(frame: .zero)
    /// Everything above the card's own layers, so a capture can draw the text without the card under it.
    let contents = TopDownView(frame: .zero)
    let header = NSTextField(labelWithString: PaletteText.header)
    let field = PaletteField(frame: .zero)
    let rows = PaletteRowsView(frame: .zero)
    private let separator = NSView(frame: .zero)
    private(set) var geometry = PaletteGeometry(width: 0, matches: 0)

    var model: PaletteModel? { didSet { reload() } }
    var palette: Appearance = .graphite { didSet { if palette != oldValue { restyle() } } }
    var onClose: (() -> Void)?
    var onRun: ((PaletteEntry) -> Void)?
    /// Hears the field's text before the rows filter on it, and returns true when it acted on it instead.
    var onQuery: ((String) -> Bool)?
    /// Hears an editing command the card does not handle, and returns true when it acted on it.
    var onCommand: ((Selector) -> Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        cardView.card.setLevel(.overlay)
        addSubview(cardView)
        addSubview(contents)
        header.font = Fonts.display
        header.isBordered = false
        header.drawsBackground = false
        separator.wantsLayer = true
        for view in [header, field, separator, rows] { contents.addSubview(view) }
        field.delegate = self
        rows.onChoose = { [weak self] index in
            // The list reports the row's place among the rows it shows, and the model counts from the first match.
            guard let model = self?.model else { return }
            model.select(model.scrollOffset + index)
            self?.commit()
        }
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private func restyle() {
        let tokens = palette.tokens
        cardView.card.appearance = palette
        header.textColor = tokens.nsColor(.text)
        field.palette = palette
        rows.palette = palette
        separator.layer?.backgroundColor = tokens[.hairline]
    }

    /// Sizes the card for the model's matches inside a host this size, and puts every part in its place.
    func place(in host: CGSize) {
        let matches = model?.rows.count ?? 0
        frame = PaletteGeometry.cardFrame(in: host, matches: matches)
        geometry = PaletteGeometry(width: bounds.width, matches: matches)
        cardView.frame = bounds
        contents.frame = bounds
        header.frame = geometry.headerRect
        // A single-line field draws at the top of its frame, so the frame is one line tall and centered in the 48 pt.
        let line = ceil(Fonts.paletteField.ascender - Fonts.paletteField.descender + Fonts.paletteField.leading)
        let slot = geometry.fieldRect
        field.frame = CGRect(x: slot.minX, y: slot.minY + ((slot.height - line) / 2).rounded(.down), width: slot.width, height: line)
        separator.frame = geometry.separatorRect
        rows.frame = geometry.listRect
        rows.geometry = geometry
        needsLayout = true
    }

    /// Takes the model's rows into the list. The card and the field keep what they have.
    func reload() {
        guard let model else { return }
        rows.isFiltering = !model.query.isEmpty
        rows.rows = Array(model.visible)
        rows.selection = model.selection - model.scrollOffset
        if let superview { place(in: superview.bounds.size) }
    }

    func commit() {
        guard let entry = model?.commitSelection() else { return }
        onRun?(entry)
    }

    // MARK: Field

    func controlTextDidChange(_ notification: Notification) {
        if onQuery?(field.stringValue) == true { return }
        model?.query = field.stringValue
        reload()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveBackward(_:)):
            move(-1)
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveForward(_:)):
            move(1)
        case #selector(NSResponder.insertNewline(_:)):
            commit()
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
        default:
            return onCommand?(selector) ?? false
        }
        return true
    }

    func move(_ delta: Int) {
        model?.moveSelection(by: delta)
        reload()
    }
}

/// Covers the host while the palette is open: a click outside the card closes it, and nothing under it hears the
/// click. Closed, it is hidden and takes no part in drawing or hit testing.
@MainActor
final class PaletteOverlay: NSView {
    let card = PaletteCardView(frame: .zero)
    var onClose: (() -> Void)? {
        get { card.onClose }
        set { card.onClose = newValue }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        addSubview(card)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func layout() {
        super.layout()
        if !isHidden { card.place(in: bounds.size) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !card.frame.contains(point) { card.onClose?() }
    }

    override func rightMouseDown(with event: NSEvent) { mouseDown(with: event) }
    override func otherMouseDown(with event: NSEvent) { mouseDown(with: event) }
    override func scrollWheel(with event: NSEvent) {}
}
