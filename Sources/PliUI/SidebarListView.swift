import AppKit
import PliDesign
import PliState

/// The sidebar's list as AppKit sees it: it takes the pointer, the scroll wheel and the keys, and holds one
/// transparent view per row for tracking and accessibility. It sits over the clip the rows draw in and does the
/// drawing no part of: the controller decides, and the layers show.
final class SidebarListView: NSView, NSTextFieldDelegate {
    weak var controller: SidebarController?
    private var rowViews: [SidebarRowID: SidebarRowView] = [:]
    private var editor: NSTextField?
    private var editorFor: SidebarRename?
    private var resignObserver: (any NSObjectProtocol)?
    /// Keys reach the list only after Cmd-L. A click never takes focus, so typing after a click still reaches the
    /// frame that holds it.
    var allowsFocus = false
    /// Tab leaves the list for the wordmark button.
    var onTab: (() -> Void)?
    /// The sidebar's drawer, which takes the fingers' scroll past the list's end.
    weak var drawerPull: SidebarDrawerPull?
    /// Whether the open drawer lies over a point in window coordinates, where the rows under it take no pointer.
    var drawerCovers: (NSPoint) -> Bool = { _ in false }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { allowsFocus }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // A field that scrolls with its row leaves the list's area, and over it lie the room navigator's header and the plate.
        clipsToBounds = true
        setAccessibilityRole(.list)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func becomeFirstResponder() -> Bool {
        guard allowsFocus else { return false }
        controller?.hasKeyboardFocus = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        allowsFocus = false
        controller?.hasKeyboardFocus = false
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        guard let window else { return }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.windowResignedKey() }
        }
    }

    isolated deinit {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    /// Puts a view over each row where its layers sit, and drops the views of rows that went.
    func sync(_ controller: SidebarController) {
        self.controller = controller
        let clip = controller.clip
        var live = Set<SidebarRowID>()
        for row in controller.listRows {
            guard let rect = controller.rect(of: row.id) else { continue }
            live.insert(row.id)
            let view = rowViews[row.id] ?? makeRowView(row.id)
            view.describe(row)
            view.frame = CGRect(x: rect.minX, y: rect.minY - controller.scroll - clip.minY, width: rect.width, height: rect.height)
        }
        for (id, view) in rowViews where !live.contains(id) {
            view.removeFromSuperview()
            rowViews[id] = nil
        }
        setAccessibilityLabel("\(RoomCatalog.name(of: controller.choice)) frames")
        positionEditor(controller)
    }

    func rowView(_ id: SidebarRowID) -> SidebarRowView? { rowViews[id] }

    /// A row the open drawer lies over, by its middle, leaves what VoiceOver reads.
    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren() ?? []
        guard drawerPull?.isOpen == true else { return children }
        return children.filter { child in
            guard let row = child as? SidebarRowView else { return true }
            return !drawerCovers(row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil))
        }
    }

    private func makeRowView(_ id: SidebarRowID) -> SidebarRowView {
        let view = SidebarRowView(id: id, controller: controller)
        addSubview(view)
        rowViews[id] = view
        return view
    }

    // MARK: Pointer

    /// A point of the event in card coordinates, which is where the controller counts.
    private func cardPoint(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: local.x, y: local.y + (controller?.clip.minY ?? 0))
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller else { return }
        // A click anywhere else in the list keeps what was typed, as clicking away from the field does in Finder.
        controller.commitOpenRename()
        let point = cardPoint(event)
        pressed = controller.target(at: point)
        pressedInHeader = controller.inHeader(point)
        if case .row(.frame)? = pressed { drawerPull?.close() }
        if let pressed { controller.pressed(pressed, at: point) }
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.dragged(to: cardPoint(event))
    }

    override func mouseUp(with event: NSEvent) {
        guard let controller else { return }
        let point = cardPoint(event)
        let target = pressed
        let inHeader = pressedInHeader
        pressed = nil
        pressedInHeader = false
        guard !controller.released(at: point) else { return }
        if inHeader, controller.clickHeader(at: point) { return }
        guard let target, controller.target(at: point) == target else { return }
        controller.click(
            target, command: event.modifierFlags.contains(.command), shift: event.modifierFlags.contains(.shift), clicks: event.clickCount)
    }

    private var pressed: SidebarTarget?
    /// A press that began in the navigator's header, whose release there the navigator may take.
    private var pressedInHeader = false

    override func scrollWheel(with event: NSEvent) {
        let reading = ScrollPhase.reading(event)
        scroll(delta: reading.delta, phase: reading.phase)
    }

    /// `delta` is positive toward the list's end. The drawer takes it while it moves and through the glide after. It
    /// rises from a list already at its end when fingers push on or a wheel burst begins there. The list scrolls the rest.
    func scroll(delta: CGFloat, phase: ScrollPhase) {
        guard let controller else { return }
        if let drawerPull, drawerPull.fromList(delta, phase: phase, listAtEnd: controller.scroll >= controller.maxScroll) { return }
        controller.scroll(by: delta)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let controller, case .row(let id)? = controller.target(at: cardPoint(event)) else { return nil }
        let items = controller.menu(for: id)
        guard !items.isEmpty else { return nil }
        let menu = NSMenu()
        for entry in items {
            let item = ActionMenuItem(title: entry.title, action: entry.action)
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let blocked: NSEvent.ModifierFlags = [.command, .control, .option]
        if event.keyCode == 53, editor == nil, let drawerPull, drawerPull.isOpen || drawerPull.isPulling { return drawerPull.close() }
        if event.keyCode == 48, event.modifierFlags.isDisjoint(with: blocked), editor == nil { return onTab?() ?? () }
        guard let controller, event.modifierFlags.isDisjoint(with: blocked), let key = Self.key(for: event),
              controller.handle(key)
        else { return super.keyDown(with: event) }
    }

    static func key(for event: NSEvent) -> SidebarKey? {
        switch event.keyCode {
        case 126: return .up
        case 125: return .down
        case 123: return .left
        case 124: return .right
        case 36, 76: return .open
        case 53: return .escape
        case 51, 117: return .remove
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "j": return .down
        case "k": return .up
        case "p": return .pin
        default: return nil
        }
    }

    // MARK: Renaming

    /// The editor for a name sits over the name, in pli's own face and colors: a folder's over its row's name, a frame's
    /// over line one's name, which leaves the mark, the number and line two where they are.
    private func positionEditor(_ controller: SidebarController) {
        guard let renaming = controller.renaming, let frame = Self.editorFrame(renaming, in: controller),
              let text = controller.renamingText
        else {
            endEditing()
            return
        }
        if let held = editorFor, held != renaming { endEditing() }
        let tokens = controller.palette.tokens
        let field = editor ?? makeEditor(text)
        editorFor = renaming
        field.textColor = tokens.nsColor(.text)
        if case .room = renaming { field.alignment = .center } else { field.alignment = .natural }
        if let layer = field.layer { EditorShape.apply(to: layer, tokens: tokens) }
        field.frame = frame
        if field.superview == nil {
            addSubview(field)
            window?.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
        (field.currentEditor() as? NSTextView)?.takePliColors(tokens)
    }

    /// Where the editor sits, in the list's own coordinates.
    static func editorFrame(_ renaming: SidebarRename, in controller: SidebarController) -> CGRect? {
        let sidebar = Metrics.Sidebar.self
        if case .room(let room) = renaming {
            guard let segment = controller.navigator.renameFrame(for: room, in: controller.layout.headerFrame) else { return nil }
            let top = segment.minY - controller.scroll - controller.clip.minY
            return CGRect(x: segment.minX, y: top + (segment.height - sidebar.editorHeight) / 2, width: segment.width, height: sidebar.editorHeight)
        }
        guard let row = renaming.row, let rect = controller.rect(of: row) else { return nil }
        let top = rect.minY - controller.scroll - controller.clip.minY
        switch renaming {
        case .folder:
            return CGRect(
                x: sidebar.padding - 3, y: top + rect.height / 2 - sidebar.editorHeight / 2,
                width: rect.width - 2 * (sidebar.padding - sidebar.rowInset) + 6, height: sidebar.editorHeight)
        case .frame:
            guard case .frame(let summary, let indented)? = controller.row(row)?.content else { return nil }
            let inset = sidebar.padding - sidebar.rowInset
            let left = rect.minX + inset + (indented ? sidebar.memberIndent : 0) + Metrics.Mark.diameter + sidebar.markGap
            let number = SidebarText.width("\(summary.number)", font: Fonts.data)
            let right = rect.maxX - inset - number - sidebar.nameGap
            return CGRect(
                x: left - sidebar.editorTextInset, y: top + sidebar.firstLine - sidebar.editorHeight / 2,
                width: max(0, right - left + 2 * sidebar.editorTextInset), height: sidebar.editorHeight)
        case .room:
            return nil
        }
    }

    private func makeEditor(_ name: String) -> NSTextField {
        let field = NSTextField(string: name)
        field.isBordered = false
        field.drawsBackground = false
        field.wantsLayer = true
        field.focusRingType = .none
        field.font = Fonts.name
        field.cell?.usesSingleLineMode = true
        field.delegate = self
        editor = field
        return field
    }

    private func endEditing() {
        guard let field = editor else { return }
        editor = nil
        editorFor = nil
        let hadFocus = window?.firstResponder === field.currentEditor()
        field.removeFromSuperview()
        if hadFocus { controller?.returnFocus?() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            controller?.commitRename(textView.string)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            controller?.cancelRename()
            return true
        default:
            return false
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        // Clicking away keeps what was typed, as Finder does.
        if controller?.renaming != nil, let field = editor { controller?.commitRename(field.stringValue) }
    }

    var isEditing: Bool { editor != nil }

    /// What the field holds now. The field's own value is written only when its editing ends, so the open editor is asked.
    var editedText: String? {
        guard let field = editor else { return nil }
        return field.currentEditor()?.string ?? field.stringValue
    }
}

/// A context menu item that runs a closure.
private final class ActionMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}

/// The rename field's shape, which its capture stand-in shares: `surfaceRaised` with continuous corners and a hairline
/// edge, like every other fill in the sidebar (SPEC 11.1).
enum EditorShape {
    static func apply(to layer: CALayer, tokens: AppearanceTokens) {
        layer.backgroundColor = tokens[.surfaceRaised]
        layer.cornerRadius = Metrics.Sidebar.editorRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = Metrics.hairline
        layer.borderColor = tokens[.hairlineActive]
    }
}
