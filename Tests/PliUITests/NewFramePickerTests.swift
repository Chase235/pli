import AppKit
import PliState
@testable import PliUI
import Testing

/// The New Frame list (SPEC 6.2): what Cmd-T and Cmd-Shift-T offer, and what a pick opens.
@MainActor @Suite struct NewFramePickerTests {
    let home = "/Users/owner"
    let favorites = [
        Favorite(worktree: "/Users/owner/Desktop/atelier", repository: "/Users/owner/Desktop/atelier"),
        Favorite(worktree: "/Users/owner/src/core-app", repository: "/Users/owner/src/core-app"),
        Favorite(worktree: "/Users/owner/src/pli", repository: "/Users/owner/src/pli"),
    ]

    @Test func theListNamesItsKindAndOffersTheFavoritesThenOther() {
        let content = NewFramePickerContent(kind: .shell, favorites: favorites, active: nil, home: home)
        #expect(content.header == "New Frame")
        #expect(content.hint == "Search favorites")
        #expect(content.entries.map(\.title) == ["atelier", "core-app", "pli", "Other…"])
        #expect(content.entries.map(\.detail) == ["~/Desktop/atelier", "~/src/core-app", "~/src/pli", nil])
        #expect(content.entries.map(\.trailing) == ["1", "2", "3", nil])
        #expect(content.selection == 0)
        #expect(NewFramePickerContent(kind: .claude, favorites: favorites, active: nil, home: home).header == "New Claude Code Frame")
    }

    @Test func theActiveFramesFolderLeadsWhenItIsNoFavorite() {
        let here = SessionPlace(worktree: "/Users/owner/src/core-app/.claude/worktrees/fin-1234", repository: "/Users/owner/src/core-app")
        let content = NewFramePickerContent(kind: .shell, favorites: favorites, active: here, home: home)
        #expect(content.entries.first?.title == "fin-1234" && content.entries.first?.trailing == nil)
        #expect(content.entries.dropFirst().map(\.trailing) == ["1", "2", "3", nil], "the favorites keep their numbers")
        #expect(content.selection == 0, "Cmd-T then Return opens where the active frame works")
    }

    @Test func anActiveFolderThatIsAFavoriteIsHighlightedInPlace() {
        let here = SessionPlace(worktree: "/Users/owner/src/pli", repository: "/Users/owner/src/pli")
        let content = NewFramePickerContent(kind: .shell, favorites: favorites, active: here, home: home)
        #expect(content.entries.count == 4, "no second row for the same folder")
        #expect(content.selection == 2)
    }

    @Test func withNoFavoritesTheHintSaysHowToPinOne() {
        let content = NewFramePickerContent(kind: .shell, favorites: [], active: nil, home: home)
        #expect(content.hint == "Cmd-D pins a frame's folder here")
        #expect(content.entries.map(\.title) == ["Other…"])
    }

    @Test func eachRowChoosesItsPlaceAndOtherChoosesThePanel() {
        var chosen: [NewFrameChoice] = []
        let content = NewFramePickerContent(kind: .shell, favorites: favorites, active: nil, home: home) { chosen.append($0) }
        content.entries[1].run()
        content.entries[3].run()
        #expect(chosen == [.place(SessionPlace(worktree: "/Users/owner/src/core-app", repository: "/Users/owner/src/core-app")), .other])
    }

    @Test func onlyTheFirstNineFavoritesTakeANumber() {
        let many = (1...11).map { Favorite(worktree: "/Users/owner/f\($0)", repository: "/Users/owner/f\($0)") }
        let content = NewFramePickerContent(kind: .shell, favorites: many, active: nil, home: home)
        #expect(content.entries[8].trailing == "9" && content.entries[9].trailing == nil)
        #expect(content.favorite(number: 9) == many[8] && content.favorite(number: 10) == nil)
    }

    // MARK: The picker on screen

    @MainActor final class Stage {
        let window: NSWindow
        let host = WindowHost(canvas: NSView(frame: .zero))
        let commands = CommandRegistry()
        let picker: NewFramePicker
        var favorites: [Favorite]
        var chosen: [NewFrameChoice?] = []

        init(favorites: [Favorite]) {
            _ = NSApplication.shared
            self.favorites = favorites
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
            picker = NewFramePicker(
                host: host, commands: commands, appearance: AppearanceModel(system: StubSystemAppearance(.graphite)), restoreFocus: {})
        }

        func open(active: SessionPlace? = nil) {
            picker.open(
                kind: .shell, favorites: favorites, active: active, home: "/Users/owner",
                unpin: { [unowned self] favorite in
                    self.favorites.removeAll { $0 == favorite }
                    return self.favorites
                },
                choose: { [unowned self] choice in self.chosen.append(choice) })
        }

        func type(_ text: String) {
            picker.card.field.stringValue = text
            picker.card.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        }

        func send(_ selector: Selector) -> Bool {
            picker.card.control(picker.card.field, textView: NSTextView(), doCommandBy: selector)
        }
    }

    @Test func aDigitInTheEmptyFieldOpensThatFavorite() {
        let stage = Stage(favorites: favorites)
        stage.open()
        #expect(stage.picker.isOpen)
        stage.type("2")
        #expect(stage.chosen == [.place(SessionPlace(worktree: "/Users/owner/src/core-app", repository: "/Users/owner/src/core-app"))])
        #expect(!stage.picker.isOpen)
    }

    @Test func aDigitAfterOtherTextFilters() {
        let stage = Stage(favorites: favorites)
        stage.open()
        stage.type("p")
        stage.type("p2")
        #expect(stage.chosen.isEmpty && stage.picker.isOpen)
    }

    @Test func cmdBackspaceInTheEmptyFieldUnpinsTheHighlightedFavorite() {
        let stage = Stage(favorites: favorites)
        stage.open()
        #expect(stage.send(#selector(NSResponder.moveDown(_:))))
        #expect(stage.send(#selector(NSResponder.deleteToBeginningOfLine(_:))))
        #expect(stage.favorites.map(\.worktree) == ["/Users/owner/Desktop/atelier", "/Users/owner/src/pli"])
        #expect(stage.picker.card.model?.rows.map(\.entry.title) == ["atelier", "pli", "Other…"])
        #expect(stage.picker.isOpen, "the list stays open")
        #expect(stage.chosen.isEmpty)
    }

    @Test func cmdBackspaceOnOtherOrTheActiveFolderUnpinsNothing() {
        let stage = Stage(favorites: favorites)
        stage.open(active: SessionPlace(worktree: "/Users/owner/elsewhere", repository: "/Users/owner/elsewhere"))
        #expect(stage.send(#selector(NSResponder.deleteToBeginningOfLine(_:))))
        #expect(stage.favorites.count == 3)
    }

    @Test func escapeAndAnyCommandChooseNothing() {
        let stage = Stage(favorites: favorites)
        stage.open()
        #expect(stage.send(#selector(NSResponder.cancelOperation(_:))))
        #expect(stage.chosen == [nil] && !stage.picker.isOpen)
        stage.open()
        stage.commands.register(Command("test.other", title: "Other", group: .settings) {})
        _ = stage.commands.perform("test.other")
        #expect(stage.chosen == [nil, nil] && !stage.picker.isOpen)
    }

    @Test func returnOpensTheHighlightedRow() {
        let stage = Stage(favorites: favorites)
        stage.open(active: SessionPlace(worktree: "/Users/owner/src/pli", repository: "/Users/owner/src/pli"))
        #expect(stage.send(#selector(NSResponder.insertNewline(_:))))
        #expect(stage.chosen == [.place(SessionPlace(worktree: "/Users/owner/src/pli", repository: "/Users/owner/src/pli"))])
    }
}
