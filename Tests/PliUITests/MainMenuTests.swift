import AppKit
@testable import PliUI
import Testing

@MainActor @Suite struct MainMenuTests {
    private let defaults = TestDefaults()

    private func registry() throws -> CommandRegistry {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US")
        return AppController(
            environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite)
        ).commands
    }

    private func items(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in [item] + (item.submenu.map(items) ?? []) }
    }

    private func item(_ menu: NSMenu, _ key: String, _ modifiers: NSEvent.ModifierFlags) -> NSMenuItem? {
        items(menu).first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
    }

    @Test func everyShortcutInTheKeyboardMapHasACommandAndAMenuItem() throws {
        let commands = try registry()
        let menu = MainMenu.make(commands: commands)
        let command: NSEvent.ModifierFlags = [.command]
        let shifted: NSEvent.ModifierFlags = [.command, .shift]
        var map: [(String, NSEvent.ModifierFlags)] = []
        map += ["j", "t", "n", "w", "d", "l", "s", "f", "k", "c", "v", "+", "-", "0", ",", "q"].map { ($0, command) }
        map += ["J", "L", "P", "N"].map { ($0, shifted) }
        map.append(("T", shifted))
        map += (1...9).map { (String($0), command) }
        for (key, modifiers) in map {
            #expect(item(menu, key, modifiers) != nil, "Cmd \(modifiers.rawValue) \(key)")
            #expect(commands.commands.contains { $0.shortcut == KeyEquivalent(key, modifiers) }, "a command for \(key)")
        }
    }

    @Test func noTwoCommandsShareAShortcut() throws {
        let keys = try registry().commands.flatMap { [$0.shortcut].compactMap { $0 } + $0.aliases }
        #expect(Set(keys).count == keys.count)
    }

    @Test func commandEqualsAlsoMakesTheTypeBigger() throws {
        let menu = MainMenu.make(commands: try registry())
        let bigger = try #require(item(menu, "+", [.command]))
        let alias = try #require(item(menu, "=", [.command]))
        #expect(alias.representedObject as? String == bigger.representedObject as? String)
        #expect(alias.isHidden)
        #expect(alias.allowsKeyEquivalentWhenHidden)
    }

    @Test func frameNumbersAreCommandsOfTheirOwn() throws {
        let commands = try registry()
        for number in 1...9 {
            let id = CommandID.selectFrame(number)
            #expect(commands.command(id)?.shortcut == KeyEquivalent("\(number)"))
            #expect(commands.command(id)?.title == "Frame \(number)")
            #expect(!commands.isEnabled(id), "no frame \(number) is open")
        }
    }

    @Test func pliIsLowercaseWhereverItIsNamed() throws {
        let menu = MainMenu.make(commands: try registry())
        #expect(menu.items.first?.submenu?.title == "pli")
        let titles = items(menu).map(\.title)
        #expect(titles.contains("Quit pli"))
        #expect(titles.contains("About pli"))
        #expect(!titles.contains { $0.contains("Pli") || $0.contains("PLI") })
    }

    @Test func theFrameCommandsSayFrame() throws {
        let menu = MainMenu.make(commands: try registry())
        #expect(item(menu, "t", [.command])?.title == "New Frame")
        #expect(item(menu, "w", [.command])?.title == "Close Frame")
        #expect(item(menu, "T", [.command, .shift])?.title == "New Claude Code Frame")
        #expect(item(menu, "t", [.command, .option]) == nil, "one shortcut opens a shell")
        #expect(menu.items.contains { $0.title == "Frame" })
        #expect(!items(menu).contains { $0.title.contains("Leaf") }, "frame is the interface word")
    }

    @Test func commandsNotBuiltYetAreListedAndDisabled() throws {
        let commands = try registry()
        for id: CommandID in [.newWorktree, .pinWorktree, .newFolder, .find, .clearScrollback, .switchSidebarView, .focusSidebar, .settings] {
            #expect(commands.command(id) != nil, "\(id)")
            #expect(!commands.isEnabled(id), "\(id)")
        }
    }

    @Test func theMenuTakesItsKeysFromTheCatalog() throws {
        let menu = MainMenu.make(commands: try registry())
        for spec in CommandCatalog.all where spec.shortcut != nil {
            let key = try #require(spec.shortcut)
            #expect(item(menu, key.key, key.modifiers)?.title == spec.title, "\(spec.id)")
        }
    }
}
