import AppKit
import PliState

/// What a pick in the New Frame list opens: a place, or the folder panel.
enum NewFrameChoice: Equatable {
    case place(SessionPlace)
    case other
}

/// The New Frame list's words and rows (SPEC 6.2): the active frame's folder when it is no favorite, the favorites in
/// pinned order with their numbers, then Other.
@MainActor
struct NewFramePickerContent {
    static let other = "Other…"
    let header: String
    let hint: String
    let entries: [PaletteEntry]
    /// The row the highlight starts on: the active frame's folder, wherever it sits.
    let selection: Int
    private let numbered: [Favorite]
    private let pinned: [String: Favorite]

    init(
        kind: NewLeaf, favorites: [Favorite], active: SessionPlace?, home: String,
        choose: @escaping @MainActor (NewFrameChoice) -> Void = { _ in }
    ) {
        func row(_ place: SessionPlace, id: String, kind: PaletteEntry.Kind, number: Int?) -> PaletteEntry {
            PaletteEntry(
                id: id, kind: kind, title: LaunchPlan.name(worktree: place.worktree, home: home),
                detail: Self.tilde(place.worktree, home: home), trailing: number.map(String.init), run: { choose(.place(place)) })
        }
        let activeIndex = active.flatMap { active in favorites.firstIndex { Self.same($0.worktree, active.worktree) } }
        var entries: [PaletteEntry] = []
        if let active, activeIndex == nil {
            entries.append(row(active, id: "newframe.here", kind: .worktree, number: nil))
        }
        let offset = entries.count
        var pinned: [String: Favorite] = [:]
        for (index, favorite) in favorites.enumerated() {
            let id = "newframe.favorite.\(favorite.worktree)"
            pinned[id] = favorite
            let place = SessionPlace(worktree: favorite.worktree, repository: favorite.repository)
            entries.append(row(place, id: id, kind: .favorite, number: index < 9 ? index + 1 : nil))
        }
        entries.append(PaletteEntry(id: "newframe.other", kind: .command, title: Self.other, run: { choose(.other) }))
        self.entries = entries
        self.pinned = pinned
        numbered = Array(favorites.prefix(9))
        selection = activeIndex.map { $0 + offset } ?? 0
        header = kind == .claude ? "New Claude Code Frame" : "New Frame"
        hint = favorites.isEmpty ? "Cmd-D pins a frame's folder here" : "Search favorites"
    }

    /// The favorite a digit names, 1 to 9.
    func favorite(number: Int) -> Favorite? {
        numbered.indices.contains(number - 1) ? numbered[number - 1] : nil
    }

    /// The favorite a row pins, or nil for the active folder's row and Other.
    func favorite(entry id: String) -> Favorite? { pinned[id] }

    static func tilde(_ path: String, home: String) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func same(_ a: String, _ b: String) -> Bool {
        func trimmed(_ path: String) -> String { path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path }
        return trimmed(a) == trimmed(b)
    }
}

/// The New Frame list on screen: the command palette's overlay and card with the list's rows. It opens and closes with
/// no animation, and any command run while it shows closes it, choosing nothing.
@MainActor
final class NewFramePicker {
    typealias Unpin = @MainActor (Favorite) -> [Favorite]
    private let overlay = PaletteOverlay(frame: .zero)
    private let host: WindowHost
    private let restoreFocus: () -> Void
    private var choose: (@MainActor (NewFrameChoice?) -> Void)?
    private var unpin: Unpin?
    private var request: (kind: NewLeaf, active: SessionPlace?, home: String)?
    private var content: NewFramePickerContent?
    private var observations: [Observation] = []
    private var responderWatch: NSKeyValueObservation?

    init(host: WindowHost, commands: CommandRegistry, appearance: AppearanceModel, restoreFocus: @escaping () -> Void) {
        self.host = host
        self.restoreFocus = restoreFocus
        overlay.card.palette = appearance.appearance
        host.addOverlay(overlay)
        overlay.onClose = { [weak self] in self?.finish(nil) }
        overlay.card.onRun = { entry in entry.run() }
        overlay.card.onQuery = { [weak self] text in self?.typed(text) ?? false }
        overlay.card.onCommand = { [weak self] selector in self?.command(selector) ?? false }
        observations = [
            appearance.observe { [weak self] palette in self?.overlay.card.palette = palette },
            commands.observePerforms { [weak self] _ in self?.finish(nil) },
        ]
    }

    var isOpen: Bool { !overlay.isHidden }
    var card: PaletteCardView { overlay.card }

    /// `unpin` takes a favorite out and returns the favorites left. `choose` hears the pick, or nil when the list
    /// closes with none.
    func open(
        kind: NewLeaf, favorites: [Favorite], active: SessionPlace?, home: String, unpin: @escaping Unpin,
        choose: @escaping @MainActor (NewFrameChoice?) -> Void
    ) {
        finish(nil)
        self.choose = choose
        self.unpin = unpin
        request = (kind, active, home)
        overlay.card.field.stringValue = ""
        show(favorites, select: nil)
        overlay.isHidden = false
        overlay.frame = host.bounds
        overlay.card.place(in: host.bounds.size)
        guard let window = host.window else { return }
        window.makeFirstResponder(overlay.card.field)
        overlay.card.field.styleEditor()
        responderWatch = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.reclaimKeys() } }
        }
    }

    private func show(_ favorites: [Favorite], select row: Int?) {
        guard let request else { return }
        let content = NewFramePickerContent(kind: request.kind, favorites: favorites, active: request.active, home: request.home) {
            [weak self] choice in self?.finish(choice)
        }
        self.content = content
        overlay.card.header.stringValue = content.header
        overlay.card.field.hint = content.hint
        let model = PaletteModel(entries: content.entries, recency: PaletteRecency())
        model.select(min(row ?? content.selection, content.entries.count - 1))
        overlay.card.model = model
        overlay.card.place(in: host.bounds.size)
    }

    /// A digit typed into the empty field opens that favorite; anything else filters.
    private func typed(_ text: String) -> Bool {
        guard text.count == 1, let number = Int(text), let favorite = content?.favorite(number: number) else { return false }
        finish(.place(SessionPlace(worktree: favorite.worktree, repository: favorite.repository)))
        return true
    }

    /// Cmd-Backspace in the empty field unpins the highlighted favorite and keeps the list open.
    private func command(_ selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.deleteToBeginningOfLine(_:)), overlay.card.field.stringValue.isEmpty else { return false }
        guard let model = overlay.card.model, let id = model.selected?.entry.id, let favorite = content?.favorite(entry: id), let unpin
        else { return true }
        let row = model.selection
        show(unpin(favorite), select: row)
        return true
    }

    private func finish(_ choice: NewFrameChoice?) {
        guard let choose else { return }
        self.choose = nil
        unpin = nil
        request = nil
        content = nil
        responderWatch = nil
        overlay.isHidden = true
        overlay.card.model = nil
        if host.window?.firstResponder === overlay.card.field.currentEditor() { host.window?.makeFirstResponder(nil) }
        restoreFocus()
        choose(choice)
    }

    private func reclaimKeys() {
        guard isOpen, let window = host.window else { return }
        let field = overlay.card.field
        guard window.firstResponder !== field, window.firstResponder !== field.currentEditor() else { return }
        window.makeFirstResponder(field)
        field.styleEditor()
    }
}
