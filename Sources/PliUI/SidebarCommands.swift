import AppKit
import PliState

extension CommandID {
    public static let moveToFolder: CommandID = "folder.move"
    public static let renameFolder: CommandID = "folder.rename"
    public static let renameFrame: CommandID = "frame.rename"
    public static let renameRoom: CommandID = "room.rename"
    public static let ungroupFolder: CommandID = "folder.ungroup"
}

/// The commands the sidebar owns (SPEC 11.2, 11.3 and 14). The app lists several of them disabled until the sidebar
/// arrives, and registering under the same ID takes each one's place in the menus.
@MainActor
enum SidebarCommands {
    static func register(in registry: CommandRegistry, sidebar: SidebarView) {
        let shifted: NSEvent.ModifierFlags = [.command, .shift]
        func add(
            _ id: CommandID, _ title: String, _ shortcut: KeyEquivalent?, _ group: MenuGroup,
            enabled: @escaping @MainActor () -> Bool = { true }, _ action: @escaping @MainActor () -> Void
        ) {
            registry.register(Command(id, title: title, shortcut: shortcut, group: group, isEnabled: enabled, action: action))
        }
        weak let weakSidebar = sidebar
        func controller() -> SidebarController? { weakSidebar?.controller }
        func shown() -> Bool { controller().map { !$0.host.sidebarHidden } ?? false }
        func onFrames() -> Bool { shown() }
        add(.newFolder, "New Folder", KeyEquivalent("N", shifted), .folders, enabled: { onFrames() && controller()?.canMakeFolder == true }) {
            controller()?.newFolder()
        }
        add(.moveToFolder, "Move to Folder", nil, .paletteOnly, enabled: { onFrames() && controller()?.canMoveToFolder == true }) {
            controller()?.moveToFolder()
        }
        add(.renameFolder, "Rename Folder", nil, .paletteOnly, enabled: { onFrames() && controller()?.subjectFolder != nil }) {
            if let folder = controller()?.subjectFolder { controller()?.beginRename(folder) }
        }
        add(.renameFrame, "Rename Frame", nil, .paletteOnly, enabled: { onFrames() && controller()?.canRenameFrame == true }) {
            controller()?.renameFrame()
        }
        add(.renameRoom, "Rename Room", nil, .paletteOnly, enabled: { controller()?.canRenameRoom == true }) {
            controller()?.renameRoom()
        }
        add(.ungroupFolder, "Ungroup", nil, .paletteOnly, enabled: { onFrames() && controller()?.subjectFolder != nil }) {
            if let folder = controller()?.subjectFolder { controller()?.ungroup(folder) }
        }
        // The room switches with the sidebar hidden too, since the canvas is the room (SPEC 11.13).
        add(.switchSidebarView, "Switch Room", KeyEquivalent("L", shifted), .sidebar, enabled: { controller() != nil }) {
            controller()?.toggleChoice()
        }
        add(.focusSidebar, "Focus Sidebar", KeyEquivalent("l"), .sidebar, enabled: shown) { weakSidebar?.focusList() }
        registerRooms(in: registry, sidebar: sidebar)
        add(.pinWorktree, "Pin Worktree", KeyEquivalent("d"), .worktrees, enabled: { onFrames() && controller()?.pinSubject != nil }) {
            if let place = controller()?.pinSubject { controller()?.togglePin(place) }
        }
    }

    /// Each room's key, titled with the room's name as the owner has it. Like Switch Room, it works with the sidebar
    /// hidden. The sidebar registers them again when a name changes, and each takes its own place back.
    static func registerRooms(in registry: CommandRegistry, sidebar: SidebarView) {
        weak let weakSidebar = sidebar
        for (spec, room) in zip(CommandCatalog.rooms, RoomCatalog.rooms.map(\.room)) {
            let title = sidebar.controller?.host.roomName(room) ?? spec.title
            registry.register(Command(
                spec.id, title: title, shortcut: spec.shortcut, group: spec.group, isEnabled: { weakSidebar?.controller != nil }
            ) { weakSidebar?.controller?.setChoice(room) })
        }
    }
}
