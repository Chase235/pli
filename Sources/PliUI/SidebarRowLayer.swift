import AppKit
import PliDesign
import PliGit
import PliState
import QuartzCore

/// Everything the sidebar's layers draw besides the rows themselves.
struct SidebarDrawing {
    var palette: Appearance = .graphite
    var view: SidebarChoice = .personal
    var focused: SidebarRowID?
    /// The ring shows only while the list holds keyboard focus.
    var showsFocus = false
    var selection: Set<SidebarRowID> = []
    var hovered: FolderID?
    /// The row under the pointer, which takes the hover band unless it is the active row.
    var hoveredRow: SidebarRowID?
    var dropTarget: FolderID?
    var dragged: Set<SidebarRowID> = []
    var dragOffset: CGFloat = 0
    /// The folder or frame whose name an editor is covering.
    var renaming: SidebarRename?
    var scale: CGFloat = 2
    /// The most urgent mark in the hidden room, on its segment of the switch (SPEC 11.13).
    var waiting: [Room: Mark] = [:]
    /// How many of each room's frames have a running session, for a navigator that counts them.
    var running: [Room: Int] = [:]
    /// What each room's segment says: the owner's name for it, or its own.
    var roomNames: [Room: String] = [:]
}

/// One row of the sidebar: a fill, an outline, a mark and up to three lines of text, laid out by what the row holds
/// (SPEC 11.1 and 11.2). Parts a row does not use stay hidden, so a row keeps its layers as its content changes.
final class SidebarRowLayer: QuietLayer {
    private let fill = QuietLayer()
    private let outline = QuietLayer()
    private let title = TextLayer()
    private let detail = TextLayer()
    private let trailing = TextLayer()
    private let pill = QuietLayer()
    private let count = TextLayer()
    private var mark: MarkLayer?

    var titleLayer: TextLayer { title }
    var detailLayer: TextLayer { detail }
    var trailingLayer: TextLayer { trailing }
    var fillLayer: QuietLayer { fill }
    var pillLayer: QuietLayer { pill }
    var pillTextLayer: TextLayer { count }

    override init() {
        super.init()
        for layer in [fill, outline] {
            layer.cornerRadius = Metrics.Sidebar.rowRadius
            layer.cornerCurve = .continuous
        }
        outline.borderWidth = Metrics.hairline
        pill.cornerRadius = Metrics.CountPill.radius
        pill.cornerCurve = .continuous
        for layer in [fill, outline, pill, title, detail, trailing, count] { addSublayer(layer) }
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func update(_ row: SidebarRow, size: CGSize, drawing: SidebarDrawing) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = drawing.palette.tokens
        for layer in [fill, outline, pill, detail, trailing, count] { layer.isHidden = true }
        title.isHidden = false
        title.isWrapped = false
        fill.frame = CGRect(origin: .zero, size: size)
        outline.frame = fill.frame
        var markState: (Mark, CGFloat, CGFloat)?
        switch row.content {
        case .folder(let heading, let total, let isOpen, let rolled):
            drawFolder(heading, total, isOpen, rolled, id: row.id, size: size, drawing: drawing, markState: &markState)
        case .frame(let summary, let indented):
            drawFrame(summary, indented: indented, size: size, drawing: drawing, markState: &markState)
        }
        if let (state, x, y) = markState {
            let layer = mark ?? MarkLayer(mark: state)
            if mark == nil {
                mark = layer
                addSublayer(layer)
            }
            layer.appearance = drawing.palette
            layer.setMark(state, animated: true)
            layer.isHidden = false
            layer.position = CGPoint(x: x, y: y)
        } else {
            mark?.isHidden = true
        }
        var outlined = drawing.selection.contains(row.id) || drawing.dragged.contains(row.id)
        if case .folder(let id) = row.id, drawing.dropTarget == id { outlined = true }
        outline.isHidden = !outlined
        outline.borderColor = tokens[.hairlineActive]
        transform = drawing.dragged.contains(row.id) ? CATransform3DMakeTranslation(0, drawing.dragOffset, 0) : CATransform3DIdentity
        zPosition = drawing.dragged.contains(row.id) ? 10 : 0
        if drawing.dragged.contains(row.id) {
            fill.isHidden = false
            fill.backgroundColor = tokens[.surfaceRaised]
        }
    }

    /// The band under a hovered row: `rowHover`, in the shape of the active row's fill. It cuts in and out.
    private func showBand(_ token: ColorToken, if shown: Bool, tokens: AppearanceTokens) {
        fill.isHidden = !shown
        fill.backgroundColor = tokens[token]
    }

    /// The card's padding as a row sees it: the row sits `rowInset` in from the card's side.
    private var inset: CGFloat { Metrics.Sidebar.padding - Metrics.Sidebar.rowInset }

    private func style(_ text: TextLayer, _ string: String, _ font: NSFont, _ color: CGColor, _ drawing: SidebarDrawing, alignment: CATextLayerAlignmentMode = .left) {
        text.set(string, font: font, color: color, alignment: alignment, scale: drawing.scale)
    }

    @MainActor
    private func drawFolder(
        _ heading: String, _ total: Int, _ isOpen: Bool, _ rolled: Mark?, id: SidebarRowID, size: CGSize, drawing: SidebarDrawing,
        markState: inout (Mark, CGFloat, CGFloat)?
    ) {
        let tokens = drawing.palette.tokens
        let sidebar = Metrics.Sidebar.self
        guard case .folder(let folder) = id else { return }
        let lifted = drawing.hovered == folder || drawing.dropTarget == folder
        fill.isHidden = !lifted
        fill.backgroundColor = tokens[.surfaceRaised]
        let centerY = size.height / 2
        let digits = "\(total)"
        let pillSize = CGSize(
            width: max(Metrics.CountPill.size.width, SidebarText.width(digits, font: Fonts.data) + Metrics.CountPill.padding), height: Metrics.CountPill.size.height)
        let right = size.width - inset - (rolled == nil ? 0 : Metrics.Mark.diameter + sidebar.nameGap)
        let room = max(0, right - inset - pillSize.width - sidebar.pillGap)
        let nameWidth = min(SidebarText.width(heading, font: Fonts.name), room)
        title.isHidden = drawing.renaming == .folder(folder)
        style(title, heading, Fonts.name, tokens[.text], drawing)
        title.place(x: inset, centerY: centerY, width: nameWidth)
        pill.isHidden = false
        pill.frame = CGRect(
            x: inset + nameWidth + sidebar.pillGap, y: centerY - pillSize.height / 2, width: pillSize.width, height: pillSize.height)
        pill.backgroundColor = lifted ? tokens[.hairline] : tokens[.surfaceRaised]
        count.isHidden = false
        style(count, digits, Fonts.data, tokens[.textDim], drawing, alignment: .center)
        count.place(x: pill.frame.minX, centerY: centerY, width: pillSize.width)
        if let rolled, !isOpen {
            markState = (rolled, size.width - inset - Metrics.Mark.diameter / 2, centerY)
        }
    }

    @MainActor
    private func drawFrame(
        _ summary: SessionSummary, indented: Bool, size: CGSize, drawing: SidebarDrawing, markState: inout (Mark, CGFloat, CGFloat)?
    ) {
        let tokens = drawing.palette.tokens
        let sidebar = Metrics.Sidebar.self
        let left = inset + (indented ? sidebar.memberIndent : 0)
        let textX = left + Metrics.Mark.diameter + sidebar.markGap
        // The active row's fill wins over a hover, so hovering it changes nothing. On the hover band faint text steps up to
        // `textDim`, as it does on the active fill, since `textFaint` falls under 4.5 to 1 there (SPEC 15.1).
        let hovered = drawing.hoveredRow == .frame(summary.id) && !summary.isActive
        showBand(summary.isActive ? .surfaceRaised : .rowHover, if: summary.isActive || hovered, tokens: tokens)
        let faint: ColorToken = hovered ? .textDim : .textFaint
        markState = (summary.mark, left + Metrics.Mark.diameter / 2, sidebar.firstLine)
        let number = "\(summary.number)"
        let numberWidth = SidebarText.width(number, font: Fonts.data)
        trailing.isHidden = false
        style(
            trailing, number, Fonts.data, tokens[summary.isActive ? .accentText : faint], drawing, alignment: .right)
        trailing.place(x: size.width - inset - numberWidth, centerY: sidebar.firstLine, width: numberWidth)
        let renaming = drawing.renaming == .frame(summary.id)
        title.isHidden = renaming
        style(title, summary.worktree, Fonts.name, tokens[summary.isOnCanvas ? .text : faint], drawing)
        let split = Self.lineOne(
            room: size.width - inset - numberWidth - sidebar.nameGap - textX, name: SidebarText.width(summary.worktree, font: Fonts.name),
            model: summary.model.map { SidebarText.width($0, font: Fonts.data) })
        title.place(x: textX, centerY: sidebar.firstLine, width: split.name)
        if let model = summary.model, split.pill > 0, !renaming {
            let pillSize = CGSize(width: split.pill, height: Metrics.CountPill.size.height)
            pill.isHidden = false
            pill.frame = CGRect(
                origin: CGPoint(x: textX + split.name + sidebar.pillGap, y: sidebar.firstLine - pillSize.height / 2), size: pillSize)
            pill.backgroundColor = tokens[summary.isActive || hovered ? .hairline : .surfaceRaised]
            count.isHidden = false
            style(count, model, Fonts.data, tokens[.textDim], drawing, alignment: .center)
            count.place(
                x: pill.frame.minX + Metrics.CountPill.padding / 2, centerY: sidebar.firstLine,
                width: pillSize.width - Metrics.CountPill.padding)
        }
        detail.isHidden = false
        style(detail, Self.secondLine(summary), Fonts.data, tokens[summary.isActive ? .textDim : faint], drawing)
        detail.place(x: textX, centerY: sidebar.secondLine, width: size.width - inset - textX)
    }
}

extension SidebarRowLayer {
    /// A frame row's second line: its repository and its state.
    static func secondLine(_ summary: SessionSummary) -> String {
        [summary.repository, summary.mark.stateWord].joined(separator: " \u{B7} ")
    }

    /// Line one's room between the mark and the number, split between the name and the model's pill. Both stay whole
    /// when they fit. Otherwise the name keeps half the room, or all of itself if that is less, and the pill takes the
    /// rest, cutting its model short; a pill narrower than a count's has no room and leaves.
    static func lineOne(room: CGFloat, name: CGFloat, model: CGFloat?) -> (name: CGFloat, pill: CGFloat) {
        let room = max(0, room)
        guard let model else { return (min(name, room), 0) }
        let gap = Metrics.Sidebar.pillGap
        let whole = model + Metrics.CountPill.padding
        if name + gap + whole <= room { return (name, whole) }
        let pill = min(whole, room - gap - min(name, room / 2))
        guard pill >= Metrics.CountPill.size.width else { return (min(name, room), 0) }
        return (min(name, room - gap - pill), pill)
    }
}
