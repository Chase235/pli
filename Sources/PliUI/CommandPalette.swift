import AppKit
import PliProtocol
import PliState

/// The command palette (SPEC 13): `Cmd-Shift-P` opens an overlay card at the overlay depth over the canvas, a New York
/// header over a field over the ranked rows. It opens, filters and closes with no animation, so nothing runs while
/// it is closed and nothing animates while it is open. Return runs the selected row, Escape or a click outside
/// closes it, and a command run from anywhere else closes it first.
@MainActor
final class CommandPalette {
    typealias TargetSource = @MainActor () -> [PaletteEntry]

    /// More targets than frames and folders, such as the worktrees and favorites the sidebar knows.
    var targetSources: [TargetSource] = []
    private let overlay = PaletteOverlay(frame: .zero)
    private let host: WindowHost
    private let commands: CommandRegistry
    private let sessions: SessionsModel
    private let appearance: AppearanceModel
    private let uses: () -> [String: PaletteUse]
    private let remember: ([String: PaletteUse]) -> Void
    private let activate: (SessionID) -> Void
    private let restoreFocus: () -> Void
    private let now: () -> Date
    private var model: PaletteModel?
    private var responderWatch: NSKeyValueObservation?
    private var observations: [Observation] = []

    init(
        host: WindowHost, commands: CommandRegistry, sessions: SessionsModel, appearance: AppearanceModel,
        uses: @escaping () -> [String: PaletteUse], remember: @escaping ([String: PaletteUse]) -> Void,
        activate: @escaping (SessionID) -> Void, restoreFocus: @escaping () -> Void,
        now: @escaping () -> Date = Date.init
    ) {
        self.host = host
        self.commands = commands
        self.sessions = sessions
        self.appearance = appearance
        self.uses = uses
        self.remember = remember
        self.activate = activate
        self.restoreFocus = restoreFocus
        self.now = now
        overlay.card.palette = appearance.appearance
        host.addOverlay(overlay)
        overlay.onClose = { [weak self] in self?.close() }
        overlay.card.onRun = { [weak self] entry in self?.run(entry) }
        observations = [
            appearance.observe { [weak self] palette in self?.overlay.card.palette = palette },
            commands.observePerforms { [weak self] id in
                if id != .commandPalette { self?.close() }
            },
        ]
    }

    var isOpen: Bool { !overlay.isHidden }
    var card: PaletteCardView { overlay.card }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard !isOpen else { return }
        let model = PaletteModel(entries: entries(), recency: PaletteRecency(uses()), now: now)
        self.model = model
        overlay.card.model = model
        overlay.card.field.stringValue = ""
        overlay.isHidden = false
        overlay.frame = host.bounds
        overlay.card.place(in: host.bounds.size)
        guard let window = host.window else { return }
        window.makeFirstResponder(overlay.card.field)
        overlay.card.field.styleEditor()
        // A relayout of the canvas may hand the keys back to a frame while the palette shows, so the field takes them again.
        responderWatch = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.reclaimKeys() } }
        }
    }

    func close() {
        guard isOpen else { return }
        responderWatch = nil
        overlay.isHidden = true
        overlay.card.model = nil
        model = nil
        if host.window?.firstResponder === overlay.card.field.currentEditor() { host.window?.makeFirstResponder(nil) }
        restoreFocus()
    }

    private func reclaimKeys() {
        guard isOpen, let window = host.window else { return }
        let field = overlay.card.field
        guard window.firstResponder !== field, window.firstResponder !== field.currentEditor() else { return }
        window.makeFirstResponder(overlay.card.field)
        overlay.card.field.styleEditor()
    }

    /// The use is kept first, then the palette closes and focus returns to the frame, and only then does the action
    /// run, so a new frame takes the keys it asks for.
    private func run(_ entry: PaletteEntry) {
        if let recency = model?.recency { remember(recency.stored) }
        close()
        entry.run()
    }

    /// Every enabled command with its shortcut, then the places to go: frames, folders and what other parts add.
    func entries() -> [PaletteEntry] {
        var entries: [PaletteEntry] = commands.commands.filter { command in
            command.id != .commandPalette && !command.id.rawValue.hasPrefix("frame.select.") && command.isEnabled()
        }.map { command in
            PaletteEntry(
                id: "command.\(command.id)", kind: .command, title: command.title.replacingOccurrences(of: "…", with: ""),
                shortcut: command.shortcut, run: { [commands] in commands.perform(command.id) })
        }
        entries += sessions.sessions.map { summary in
            PaletteEntry(
                id: "frame.\(summary.id)", kind: .frame, title: "Frame \(summary.number)",
                detail: "\(summary.repository) / \(summary.worktree)",
                shortcut: (1...9).contains(summary.number) ? KeyEquivalent("\(summary.number)") : nil,
                run: { [activate] in activate(summary.id) })
        }
        entries += sessions.folders.compactMap { folder in
            let members = folder.members.compactMap { sessions[$0] }
            guard let first = members.first(where: \.isOnCanvas) ?? members.first else { return nil }
            return PaletteEntry(
                id: "folder.\(folder.id)", kind: .folder, title: folder.name,
                detail: members.count == 1 ? "1 frame" : "\(members.count) frames", run: { [activate] in activate(first.id) })
        }
        for source in targetSources { entries += source() }
        return entries
    }
}
