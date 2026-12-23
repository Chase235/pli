import Foundation
import PliDesign
import PliState

extension Room {
    static let grok = Room("grok")
}

extension RoomContent {
    static let grok = RoomContent("grok")
}

/// The Grok room (SPEC 11.16): Grok Build's cloud agents under the Grok Bots
/// that started them. It holds no frames. The public build lists it after its own rooms only once a Grok Build key is
/// in the Keychain; a build that lists it itself puts its own bots in `bots`.
@MainActor
public enum GrokRoute {
    static let room = RoomSpec(room: .grok, name: "Grok", appearance: .carbon, content: .grok, dials: dials)

    static var dialSource: @MainActor () -> UsageMonitor.Fetch = { { .unavailable } }
    /// Grok Build's tokens and cost over the last 7 days, from `dialSource`, which reads nothing until the room is wired.
    /// They ask when Grok shows, after a run ends, and on Cmd-R, never on a timer, and a minute apart at most, so Cmd-R
    /// answers soon while a burst of ended runs asks once.
    static let dials = DialSpec(titles: ("Tokens", "Cost"), fetch: { _ in { await dialSource()() } }, period: nil, spacing: .seconds(60))

    /// Where a live app's client finds its key and sends its requests, how launch learns the key is there, and the
    /// room's clock. A test puts stand-ins here.
    static var key: @Sendable () -> String? = { GrokClient.keychain() }
    static var transport: GrokTransport = GrokClient.network
    static var keyExists: () -> Bool = { KeychainItem.exists(service: GrokClient.service, account: GrokClient.account) }
    static var bots: @MainActor (_ support: URL) -> [GrokBot] = { GrokBotFile.bots(in: $0) }
    static var now: () -> Date = Date.init
    private(set) static var presenter: GrokPresenter?

    /// Asked before the app reads its saved state, so a key stored since the last launch brings the room.
    public static func prepare() {
        guard RoomCatalog.spec(.grok) == nil, keyExists() else { return }
        RoomCatalog.install(RoomCatalog.rooms + [room])
    }

    public static func install(into controller: AppController) {
        guard RoomCatalog.spec(.grok) != nil else { return }
        let made = presenter(for: controller)
        presenter = made
        made.install(into: controller)
    }

    static func botsChanged() { presenter?.botsChanged() }

    /// The feed keeps its list beside the app's state and one seen store serves the feed, the header and the page. A live
    /// app reads at once and then every 2 minutes from any room, so the switch finds an agent that needs the owner. A
    /// smoke run or a capture asks neither the Keychain nor the network, and reads nothing until the room shows.
    static func presenter(for controller: AppController) -> GrokPresenter {
        let live = controller.isLive
        let noKey: @Sendable () -> String? = { nil }
        let offline: GrokTransport = { _ in .offline }
        let client = GrokClient(key: live ? key : noKey, transport: live ? transport : offline)
        let seen = GrokSeen(defaults: controller.defaults)
        let support = controller.manager.environment.stateDirectory
        let clock = now
        let feed = GrokFeed(client: client, support: support, seen: seen, now: clock)
        let source = bots
        let view = GrokAgentView(frame: .zero)
        view.now = clock
        let presenter = GrokPresenter(
            feed: feed, header: GrokSidebarHeader(seen: seen, now: clock), view: view, seen: seen, bots: { source(support) })
        if live { feed.hidden() }
        return presenter
    }
}
