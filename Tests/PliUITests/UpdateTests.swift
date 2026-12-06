import AppKit
@testable import PliUI
import Testing

/// Updates, per SPEC 18: only a build that carries a feed and a key checks, the pli menu lists Check for Updates in
/// such a build alone, and an update's relaunch skips the quit card.
@MainActor @Suite(.serialized) struct UpdateTests {
    @Test func onlyABuildWithAFeedAndAKeyUpdates() {
        #expect(UpdateFeed.isOn(["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "key"]))
        #expect(!UpdateFeed.isOn(["SUFeedURL": "https://example.com/appcast.xml"]))
        #expect(!UpdateFeed.isOn(["SUPublicEDKey": "key", "SUFeedURL": ""]))
        #expect(!UpdateFeed.isOn(nil))
    }

    @Test func thePliMenuListsCheckForUpdatesUnderAboutOnlyInABuildThatUpdates() throws {
        let commands = CommandRegistry()
        defer { MainMenu.updatesItem = nil }
        MainMenu.updatesItem = nil
        let plain = try #require(MainMenu.make(commands: commands).items.first?.submenu)
        #expect(!plain.items.contains { $0.title == UpdateFeed.menuTitle })
        MainMenu.updatesItem = { NSMenuItem(title: UpdateFeed.menuTitle, action: nil, keyEquivalent: "") }
        let updating = try #require(MainMenu.make(commands: commands).items.first?.submenu)
        #expect(updating.items.map(\.title).prefix(2) == ["About pli", UpdateFeed.menuTitle])
    }

    @Test func anUpdatesRelaunchQuitsWithNoCard() {
        var shown = 0
        var replies: [Bool] = []
        let environment = QuitEnvironment(reason: { .owner }, reply: { replies.append($0) }, terminate: {})
        let confirmation = QuitConfirmation(environment, canAsk: { true }, show: { shown += 1 }, hide: {})
        confirmation.skipNextAsk()
        #expect(confirmation.shouldTerminate() == .terminateNow)
        #expect(shown == 0)
    }
}
