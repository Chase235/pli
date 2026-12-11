import AppKit
import PliGit
import PliState

/// The New Frame list as the flow sees it, so a test can stand in for it.
@MainActor
protocol NewFramePicking: AnyObject {
    func open(
        kind: NewLeaf, favorites: [Favorite], active: SessionPlace?, home: String, unpin: @escaping NewFramePicker.Unpin,
        choose: @escaping @MainActor (NewFrameChoice?) -> Void)
}

extension NewFramePicker: NewFramePicking {}

/// Asks the owner for a folder, in pli's appearance where the system lets it.
@MainActor
protocol FolderChoosing: AnyObject {
    func choose(in window: NSWindow?, dark: Bool, done: @escaping @MainActor (URL?) -> Void)
}

/// The system's open panel, for folders alone (SPEC 6.2). It takes the room's dark or light appearance; its colors and
/// type stay the system's.
@MainActor
final class SystemFolderPanel: FolderChoosing {
    func choose(in window: NSWindow?, dark: Bool, done: @escaping @MainActor (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.title = "Choose a Folder"
        panel.message = "Choose a Folder"
        panel.prompt = "Open"
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let finish = { (response: NSApplication.ModalResponse) in done(response == .OK ? panel.url : nil) }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { panel.begin(completionHandler: finish) }
    }
}

/// Cmd-T and Cmd-Shift-T (SPEC 6.2): the list asks where, Other asks the folder panel, and the pick opens through
/// `open`, which runs the room's step as any new frame does.
@MainActor
final class NewFrameFlow {
    private let picker: () -> (any NewFramePicking)?
    private let folders: any FolderChoosing
    private let home: String
    private let room: () -> Room?
    private let favorites: () -> [Favorite]
    private let setFavorites: ([Favorite]) -> Void
    private let active: () -> SessionPlace?
    private let dark: () -> Bool
    private let window: () -> NSWindow?
    private let repository: @Sendable (String) async -> String?
    private let open: (NewLeaf, SessionPlace?) -> Void

    init(
        picker: @escaping () -> (any NewFramePicking)?, folders: any FolderChoosing, home: String, room: @escaping () -> Room?,
        favorites: @escaping () -> [Favorite], setFavorites: @escaping ([Favorite]) -> Void, active: @escaping () -> SessionPlace?,
        dark: @escaping () -> Bool, window: @escaping () -> NSWindow?, repository: @escaping @Sendable (String) async -> String?,
        open: @escaping (NewLeaf, SessionPlace?) -> Void
    ) {
        self.picker = picker
        self.folders = folders
        self.home = home
        self.room = room
        self.favorites = favorites
        self.setFavorites = setFavorites
        self.active = active
        self.dark = dark
        self.window = window
        self.repository = repository
        self.open = open
    }

    /// With no window to hold the list, the frame opens where the active one works, as before the list. A room that
    /// holds no frames asks nothing.
    func start(_ kind: NewLeaf) {
        if let room = room(), RoomCatalog.content(of: room) != .frames { return }
        guard let picker = picker() else {
            open(kind, nil)
            return
        }
        picker.open(
            kind: kind, favorites: favorites(), active: active(), home: home,
            unpin: { [weak self] favorite in
                guard let self else { return [] }
                let left = favorites().filter { !NewFramePickerContent.same($0.worktree, favorite.worktree) }
                setFavorites(left)
                return left
            },
            choose: { [weak self] choice in
                switch choice {
                case .place(let place): self?.open(kind, place)
                case .other: self?.chooseFolder(kind)
                case nil: break
                }
            })
    }

    private func chooseFolder(_ kind: NewLeaf) {
        folders.choose(in: window(), dark: dark()) { [weak self] url in
            guard let self, let path = url?.standardizedFileURL.path else { return }
            let repository = self.repository
            Task { @MainActor [weak self] in
                let main = await repository(path)
                self?.open(kind, SessionPlace(worktree: path, repository: main ?? path))
            }
        }
    }

    /// The main checkout of the repository holding `path`, as `pli open` finds it, or nil outside one.
    nonisolated static func repository(of path: String, resolver: ToolResolver) async -> String? {
        guard let client = try? GitClient(tools: await resolver.resolve()),
              let repository = try? await client.repository(containing: path)
        else { return nil }
        return repository.main?.path
    }
}
