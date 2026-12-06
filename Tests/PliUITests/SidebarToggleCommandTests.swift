import AppKit
import PliState
@testable import PliUI
import Testing

/// SPEC 14: Cmd-S hides and shows the sidebar. The command is in the registry, so the View menu and the palette carry it,
/// and its title says what it will do.
@MainActor @Suite struct SidebarToggleCommandTests {
    private let defaults = TestDefaults()

    /// The app and the folder it keeps its state in, which lives as long as the rig does.
    private struct Rig {
        let app: AppController
        let test: TestRuntime
    }

    private func rig(hidden: Bool = false) throws -> Rig {
        let test = try TestRuntime()
        if hidden { try StateStore(directory: test.support).save(AppState(sidebarHidden: true)) }
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
        let app = AppController(
            environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite))
        return Rig(app: app, test: test)
    }

    private func items(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) }
    }

    @Test func theCatalogNamesItOnCommandSInTheViewMenu() throws {
        let spec = try #require(CommandCatalog.spec(.toggleSidebar))
        #expect(spec.title == "Hide Sidebar")
        #expect(spec.shortcut == KeyEquivalent("s"))
        #expect(spec.group == .sidebar && spec.group.menu == .view)
        #expect(CommandID.toggleSidebar.rawValue == "sidebar.toggle")
    }

    @Test func theAppRegistersItEnabledFromTheStart() throws {
        let commands = try rig().app.commands
        let command = try #require(commands.command(.toggleSidebar))
        #expect(command.title == "Hide Sidebar")
        #expect(command.shortcut == KeyEquivalent("s"))
        #expect(commands.isEnabled(.toggleSidebar))
    }

    @Test func runningItHidesAndShowsTheSidebarAndTheTitleSaysWhatComesNext() throws {
        let app = try rig().app
        app.manager.start()
        #expect(app.commands.perform(.toggleSidebar))
        #expect(app.manager.sidebarHidden)
        #expect(app.commands.command(.toggleSidebar)?.title == "Show Sidebar")
        #expect(app.commands.perform(.toggleSidebar))
        #expect(!app.manager.sidebarHidden)
        #expect(app.commands.command(.toggleSidebar)?.title == "Hide Sidebar")
    }

    @Test func theViewMenuLineFollowsTheTitleAndKeepsItsKey() throws {
        let app = try rig().app
        app.manager.start()
        func line() throws -> NSMenuItem {
            let menu = MainMenu.make(commands: app.commands)
            let view = try #require(menu.items.first { $0.title == "View" }?.submenu)
            return try #require(view.items.first { $0.keyEquivalent == "s" })
        }
        #expect(try line().title == "Hide Sidebar")
        #expect(try line().keyEquivalentModifierMask == [.command])
        app.commands.perform(.toggleSidebar)
        #expect(try line().title == "Show Sidebar")
        #expect(try line().keyEquivalentModifierMask == [.command])
        #expect(try line().representedObject as? String == "sidebar.toggle")
    }

    @Test func theCommandKeyReachesItThroughTheMenuBar() throws {
        _ = NSApplication.shared
        let app = try rig().app
        app.manager.start()
        let menu = MainMenu.make(commands: app.commands)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil,
                characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1))
        #expect(menu.performKeyEquivalent(with: event))
        #expect(app.manager.sidebarHidden)
    }

    @Test func aSidebarHiddenAtLastQuitReadsShowSidebarFromTheFirstLine() throws {
        let rig = try rig(hidden: true)
        let app = rig.app
        #expect(app.commands.command(.toggleSidebar)?.title == "Hide Sidebar", "nothing has loaded yet")
        app.manager.start()
        #expect(app.manager.sidebarHidden)
        #expect(app.commands.command(.toggleSidebar)?.title == "Show Sidebar")
    }

    @Test func settingsStaysReachableByCommandCommaWhileTheSidebarIsHidden() throws {
        let app = try rig().app
        app.manager.start()
        app.commands.perform(.toggleSidebar)
        #expect(app.commands.command(.settings)?.shortcut == KeyEquivalent(","))
        #expect(app.manager.sidebarHidden)
    }

    @Test func noOtherCommandTakesCommandS() throws {
        let app = try rig().app
        let holders = app.commands.commands.filter { $0.shortcut == KeyEquivalent("s") || $0.aliases.contains(KeyEquivalent("s")) }
        #expect(holders.map(\.id) == [.toggleSidebar])
    }
}
