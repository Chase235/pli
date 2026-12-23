import AppKit
import PliDesign
import PliProtocol
import PliState

/// Puts the Grok room on the canvas. Its page shows in place of frames while the room shows, and the feed reads at the
/// shown pace only then. Each read reaches the sidebar's header and the page, and the agent the header chooses goes on
/// the page. The page's field follows up on that agent, or with none starts one, and each keeps its own draft. Opening
/// an ended run's page sees it, and so does a run that ends while its page is in front of the owner. The room navigator
/// reads the working count and the most urgent mark here. While the room shows, the dials ask again whenever a read finds a
/// run ended and on Cmd-R, and the app asks them when the room shows.
@MainActor
final class GrokPresenter: RoomContentPresenter {
    /// Whom a draft is for: one agent's follow-up, or the new task.
    private enum Draft: Hashable {
        case newTask
        case followUp(String)
    }

    /// A section any room's page may take in View, since only the shown room's keys show.
    static let menu = MenuGroup(.view, section: 16)
    static let refreshAgents: CommandID = "grok.refresh"
    static let newCloudTask: CommandID = "grok.new"

    let feed: GrokFeed
    let header: GrokSidebarHeader
    let view: GrokAgentView
    let seen: GrokSeen
    private(set) var isShown = false
    /// Asks the room's dials again, which the install points at the app.
    var dialsChanged: () -> Void = {}
    private let isKey: () -> Bool
    private let bots: @MainActor () -> [GrokBot]
    private let isWatched: () -> Bool
    private var observation: Observation?
    /// Each agent's run as the last list had it, nil before there was a list to compare with.
    private var lastRuns: [String: GrokRun]?
    /// Whom the field's text is for, and every other target's draft, kept while the owner looks elsewhere.
    private var drafting: Draft = .newTask
    private var drafts: [Draft: String] = [:]
    /// The id the new-task draft starts its agent under. It holds through the draft's retries, so a retry of a start
    /// whose answer was lost finds that agent rather than starting and billing a second, and a sent draft mints anew.
    private var draftID = GrokClient.newAgentID()

    /// `isKey` says whether the owner is in the window, the window's own key state when nil. `isWatched` says whether
    /// they can see it at all, the app active with the window on screen when nil. `bots` is asked again on `botsChanged()`.
    init(
        feed: GrokFeed, header: GrokSidebarHeader, view: GrokAgentView, seen: GrokSeen, isKey: (() -> Bool)? = nil,
        isWatched: (() -> Bool)? = nil, bots: @escaping @MainActor () -> [GrokBot] = { [] }
    ) {
        self.bots = bots
        self.feed = feed
        self.header = header
        self.view = view
        self.seen = seen
        self.isKey = isKey ?? { [weak view] in view?.window?.isKeyWindow ?? false }
        self.isWatched = isWatched ?? { [weak view] in
            NSApplication.shared.isActive && view?.window?.occlusionState.contains(.visible) == true
        }
        header.bots = bots()
        header.onChoose = { [weak self] _ in self?.chose() }
        view.onSend = { [weak self] text in self?.send(text) }
        feed.onFoundSent = { [weak self] id, text in self?.foundSent(.followUp(id), text) }
        view.onBecameKey = { [weak self] in if self?.isShown == true { self?.seeChosen() } }
        view.onWatchChanged = { [weak self] in self?.paceChanged() }
        observation = feed.observe { [weak self] in self?.received() }
        received()
    }

    var contentView: NSView { view }

    /// Hands the room to the app: its page for the canvas whenever Grok shows, its keys, its dials' ask, and its header
    /// with what it adds to the counts and marks.
    func install(into controller: AppController) {
        let defaults = controller.defaults
        GrokRoute.dialSource = { [weak self] in self?.usage(defaults: defaults, now: Date()) ?? { .unavailable } }
        dialsChanged = { [weak controller] in controller?.dialsChanged(in: .grok) }
        controller.setPresenter(self, for: .grok)
        controller.setCommands(commands, for: .grok)
        controller.roomHeaders.set(
            header, for: .grok, running: { [weak self] in self?.running ?? [:] }, waiting: { [weak self] in self?.waiting ?? [:] })
    }

    /// The dials' ask: the week before `now`, read through the room's client, against the budgets in `defaults`.
    func usage(defaults: UserDefaults, now: Date) -> UsageMonitor.Fetch {
        let client = feed.client, budget = GrokUsage.Budget(defaults)
        return { await GrokUsage.fetch(client: client, budget: budget, now: now) }
    }

    func shown() {
        guard !isShown else { return }
        isShown = true
        paceChanged()
        if isKey() { seeChosen() }
    }

    func hidden() {
        guard isShown else { return }
        isShown = false
        paceChanged()
    }

    /// The feed keeps the shown pace only while the room is in front of the owner. With the app in the back or the
    /// window out of sight it reads at the hidden pace, and their return reads at once.
    private func paceChanged() {
        if isShown, isWatched() { feed.shown() } else if feed.isShown { feed.hidden() }
    }

    /// Cmd-R reads the agents and the dials now. New Cloud Task, from the palette only, clears the choice and puts the
    /// caret in the field.
    var commands: [Command] {
        [
            Command(Self.refreshAgents, title: "Refresh Agents", shortcut: KeyEquivalent("r"), group: Self.menu) { [weak self] in
                self?.feed.refreshNow()
                self?.dialsChanged()
            },
            Command(Self.newCloudTask, title: "New Cloud Task", group: .paletteOnly) { [weak self] in self?.newCloudTask() },
        ]
    }

    /// How many agents work now, for a navigator that counts each room's work.
    var running: [Room: Int] {
        [.grok: (feed.list?.agents ?? []).filter(\.isWorking).count]
    }

    /// The most urgent of the agents' marks, which the navigator shows while another room is on screen.
    var waiting: [Room: Mark] {
        guard let mark = FramesList.rollUp((feed.list?.agents ?? []).map { Mark(feed.state(of: $0)) }) else { return [:] }
        return [.grok: mark]
    }

    private var chosen: GrokAgent? {
        header.chosen.flatMap { id in feed.list?.agents.first { $0.id == id } }
    }

    /// The person named a bot since the room was made.
    func botsChanged() {
        header.bots = bots()
        showChosen()
    }

    private func newCloudTask() {
        header.chosen = nil
        showChosen()
        view.focusField()
    }

    private func chose() {
        showChosen()
        seeChosen()
    }

    /// The sidebar takes the read first, so a choice the read archived is gone before the page asks for it.
    private func received() {
        header.list = feed.list
        header.failure = feed.failure
        showChosen()
        if isShown, isKey() { seeChosen() }
        noteEndedRuns()
    }

    /// A run ended since the last list, or begun and ended between two reads, has spent what it will, so the dials ask
    /// if they show. Hidden, they wait for the room's return, when the app asks them anyway.
    private func noteEndedRuns() {
        guard let agents = feed.list?.agents else { return }
        let runs = Dictionary(agents.compactMap { agent in agent.run.map { (agent.id, $0) } }, uniquingKeysWith: { first, _ in first })
        defer { lastRuns = runs }
        guard let lastRuns else { return }
        let ended = runs.contains { id, run in
            guard run.hasEnded else { return false }
            guard let before = lastRuns[id] else { return true }
            return before.id != run.id || !before.hasEnded
        }
        if ended, isShown { dialsChanged() }
    }

    private func showChosen() {
        let agent = chosen
        draft(for: agent.map { .followUp($0.id) } ?? .newTask)
        view.show(agent, bot: agent?.bot(in: header.bots), state: agent.map(feed.state(of:)) ?? .idle)
    }

    /// The field takes `target`'s draft and keeps the one it held under its own target, so text written to one agent
    /// never goes to another, nor out as a start when its agent leaves the list. Why a send failed belongs to its draft.
    private func draft(for target: Draft) {
        guard target != drafting else { return }
        let text = view.draft
        drafts[drafting] = text.isEmpty ? nil : text
        drafting = target
        view.sendWord = nil
        view.draft = drafts.removeValue(forKey: target) ?? ""
    }

    /// The chosen agent's ended run is in front of the owner, so its ring clears in the row, on the plate and on the page.
    private func seeChosen() {
        guard let run = chosen?.run, run.hasEnded, !seen.isSeen(run.id) else { return }
        seen.see(run.id)
        header.seenChanged()
        showChosen()
    }

    /// The field holds its text until the answer comes: a sent one clears it, a failed one keeps it and says why. A
    /// started agent's page takes the canvas.
    /// A send the feed holds back keeps the word of the try before it, so the field still says why.
    private func send(_ text: String) {
        let target = drafting
        let done: GrokFeed.Sent = { [weak self] result in self?.sent(result, from: target) }
        let went: Bool
        switch target {
        case .newTask:
            went = feed.start(text, id: draftID, then: done)
        case .followUp(let id):
            guard let agent = feed.list?.agents.first(where: { $0.id == id }) else { return }
            went = feed.followUp(agent, text, then: done)
        }
        if went { view.sendWord = nil }
        view.sending = went
    }

    /// A follow-up whose send failed but a read found landed. Its draft clears only if it still holds what was sent, so
    /// nothing typed since is lost.
    private func foundSent(_ target: Draft, _ text: String) {
        if target == drafting {
            guard view.draft == text else { return }
            view.draft = ""
            view.sendWord = nil
        } else if drafts[target] == text {
            drafts[target] = nil
        }
    }

    /// The owner may have moved on while the send was out, so the answer goes to the draft that sent.
    private func sent(_ result: Result<GrokAgent?, GrokFailure>, from target: Draft) {
        view.sending = false
        switch result {
        case .success(let started):
            if target == .newTask { draftID = GrokClient.newAgentID() }
            if target == drafting { view.draft = "" } else { drafts[target] = nil }
            if let started { header.choose(.agent(started.id)) }
        case .failure(let failure):
            if target == drafting { view.sendWord = failure.word }
        }
    }
}
