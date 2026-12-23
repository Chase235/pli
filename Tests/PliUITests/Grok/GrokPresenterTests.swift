import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import QuartzCore
import Testing

/// Counts the key reads a client asks for, from whatever task the client runs on.
final class GrokKeyReads: @unchecked Sendable {
    // @unchecked: `count` is read and written only under `lock`.
    private let lock = NSLock()
    private var reads = 0

    var count: Int { lock.withLock { reads } }

    func key() -> String? {
        lock.withLock { reads += 1 }
        return "test-key"
    }
}

/// The Grok room on the canvas, from SPEC 11.16: the presenter shows and hides the feed with the room, a
/// chosen agent's page carries its reply and its actions, the field follows up or starts and says why a send failed, a
/// run that ends on screen is seen, the switch marks the room while an agent needs the owner, and only a live app reads.
@MainActor @Suite(.serialized) struct GrokPresenterTests {
    private let defaults = TestDefaults()
    private static let fernRun = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000002"
    private static let doryRun = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000003"
    private static let cloudRun = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000004"
    private static let now = ISO8601DateFormatter().date(from: "2026-12-21T17:40:00Z")!
    private static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "captures/out", directoryHint: .isDirectory)

    /// Runs `body` with a Grok client that asks neither the Keychain nor the network, for a test that installs the room
    /// into an app that counts as live. The install takes the client then, so the hooks go back before anything waits.
    static func withoutGrok<Value>(_ body: () throws -> Value) rethrows -> Value {
        let key = GrokRoute.key, transport = GrokRoute.transport, dials = GrokRoute.dialSource
        GrokRoute.key = { nil }
        GrokRoute.transport = { _ in .offline }
        defer {
            GrokRoute.key = key
            GrokRoute.transport = transport
            GrokRoute.dialSource = dials
        }
        return try body()
    }

    @MainActor final class Rig {
        var presenter: GrokPresenter!
        let api: FakeGrokAPI
        let seen: GrokSeen
        let clock = ManualClock()
        /// How far past `now` the feed's clock reads, for a read that must begin well after a send.
        var later: TimeInterval = 0
        var isKey = true
        var isWatched = true
        var opened: [URL] = []
        /// How many times the presenter asked the dials again.
        var dials = 0
        var feed: GrokFeed { presenter.feed }
        var header: GrokSidebarHeader { presenter.header }
        var view: GrokAgentView { presenter.view }

        init(api: FakeGrokAPI, seen: GrokSeen) {
            self.api = api
            self.seen = seen
        }
    }

    private func rig() async throws -> Rig { try await Self.rig(defaults) }

    /// The presenter put together as the route puts it, on the fixture API and the test bots, with the list read once. A
    /// seen run from before turns off the first launch's seeing, so the finished and failed runs still need the owner.
    static func rig(_ defaults: TestDefaults) async throws -> Rig {
        let api = try FakeGrokAPI()
        let seen = GrokSeen(defaults: defaults.defaults)
        seen.see("run-elsewhere")
        let rig = Rig(api: api, seen: seen)
        let feed = GrokFeed(
            client: GrokClient(key: { "test-key" }, transport: api.transport), support: try GrokTestBots.folder(), seen: seen,
            clock: rig.clock.timer, now: { [weak rig] in Self.now.addingTimeInterval(rig?.later ?? 0) })
        let header = GrokSidebarHeader(seen: seen, now: { Self.now })
        let view = GrokAgentView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800))
        view.now = { Self.now }
        view.onOpen = { [weak rig] in rig?.opened.append($0) }
        rig.presenter = GrokPresenter(
            feed: feed, header: header, view: view, seen: seen, isKey: { [weak rig] in rig?.isKey ?? false },
            isWatched: { [weak rig] in rig?.isWatched ?? false }, bots: { GrokTestBots.bots })
        rig.presenter.dialsChanged = { [weak rig] in rig?.dials += 1 }
        feed.refreshNow()
        await feed.reading?.value
        return rig
    }

    private static func text(_ layer: TextLayer) -> String {
        (layer.string as? String) ?? (layer.string as? NSAttributedString)?.string ?? ""
    }

    private static func agent(_ rig: Rig, _ id: String) throws -> GrokAgent {
        try #require(rig.feed.list?.agents.first { $0.id == id })
    }

    private static func commandReturn(_ window: NSWindow?, repeating: Bool = false) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window?.windowNumber ?? 0, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: repeating, keyCode: 36)!
    }

    /// The agent id each start asked for, in order.
    private static func startedIDs(_ rig: Rig) async -> [String] {
        await rig.api.requests.filter { $0.httpMethod == "POST" && $0.url?.path == "/v1/agents" }.compactMap { request in
            request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["agentId"] as? String
        }
    }

    // MARK: Showing and leaving

    @Test func theRoomShowingRunsTheFeedAtItsShownPace() async throws {
        let rig = try await rig()
        #expect(rig.presenter.contentView === rig.view)
        #expect(!rig.feed.isShown)
        rig.presenter.shown()
        #expect(rig.feed.isShown && rig.presenter.isShown)
        rig.presenter.hidden()
        #expect(!rig.feed.isShown && !rig.presenter.isShown)
    }

    @Test func unseenTheRoomKeepsTheHiddenPace() async throws {
        let rig = try await rig()
        rig.feed.hidden()
        await rig.feed.reading?.value
        rig.isWatched = false
        rig.presenter.shown()
        #expect(rig.presenter.isShown && !rig.feed.isShown, "Grok is the room, but the app is in the back")
        #expect(rig.clock.nextDelay == 120 && rig.feed.reading == nil)
        rig.isWatched = true
        rig.view.onWatchChanged()
        #expect(rig.feed.isShown && rig.clock.nextDelay == 15, "the owner is back, so it reads now and every 15 seconds")
        await rig.feed.reading?.value
        rig.isWatched = false
        rig.view.onWatchChanged()
        #expect(!rig.feed.isShown && rig.clock.nextDelay == 120 && rig.clock.pending == 1)
        rig.presenter.hidden()
        rig.isWatched = true
        rig.view.onWatchChanged()
        #expect(!rig.feed.isShown, "another room's window coming back reads at the hidden pace")
    }

    @Test func eachReadReachesTheSidebar() async throws {
        let rig = try await rig()
        #expect(rig.header.list == rig.feed.list && rig.header.list?.agents.count == 4)
        await rig.api.set(answer: .offline)
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.header.failure == .offline && rig.header.list?.agents.count == 4, "a failed read keeps the agents")
    }

    // MARK: The page

    @Test func withNoAgentThePageAsksForANewCloudTask() async throws {
        let rig = try await rig()
        let view = rig.view
        #expect(view.agent == nil)
        #expect(Self.text(view.empty) == "No agent chosen" && !view.empty.isHidden)
        #expect(Self.text(view.placeholder) == "New cloud task" && !view.placeholder.isHidden)
        #expect(view.title.isHidden && view.meta.isHidden && view.shownActions.isEmpty && view.replyScroll.isHidden)
        view.field.string = "Find a picnic spot"
        view.textDidChange(Notification(name: NSText.didChangeNotification, object: view.field))
        #expect(view.empty.isHidden && view.placeholder.isHidden, "typing clears the page for the task")
    }

    @Test func choosingAnAgentPutsItOnThePageAndSeesItsRun() async throws {
        let rig = try await rig()
        let fern = try Self.agent(rig, GrokAgentTests.fern)
        #expect(rig.header.state(of: fern) == .done(seen: false))
        var changes = 0
        rig.header.onChange = { changes += 1 }
        rig.header.choose(.agent(GrokAgentTests.fern))
        let view = rig.view
        #expect(view.agent?.id == GrokAgentTests.fern && view.bot?.key == "fern")
        #expect(rig.seen.isSeen(Self.fernRun) && rig.header.state(of: fern) == .done(seen: true))
        #expect(changes == 2, "the choice redraws the row, then its seen run redraws it again")
        #expect(Self.text(view.title) == "Plan the spring beds" && !view.title.isHidden)
        #expect(Self.text(view.meta) == "Fern \u{B7} done \u{B7} 30m" && !view.markLayer.isHidden)
        #expect(view.reply.string.hasPrefix("Planned the spring beds in garden/2026-12-22.md"))
        #expect(!view.reply.isEditable && view.reply.isSelectable && !view.replyScroll.isHidden && view.replyScroll.hasVerticalScroller)
        #expect(Self.text(view.branch) == "cursor/plan-spring-beds-a1b2 \u{B7} github.com/example/garden/pull/12")
        #expect(view.shownActions == [.web, .pr])
        #expect(view.empty.isHidden && Self.text(view.placeholder) == "Follow up")
        #expect(view.field.isEditable && view.sendEnabled)
        let elements = try #require(view.accessibilityChildren())
        let buttons = elements.compactMap { $0 as? NSAccessibilityElement }.filter { $0.accessibilityRole() == .button }
        #expect(buttons.map { $0.accessibilityLabel() } == ["Open on the web", "Open PR"])
        #expect(elements.contains { $0 as? NSScrollView === view.replyScroll } && elements.contains { $0 as? NSScrollView === view.fieldScroll })
    }

    @Test func aCloudAgentReadsCloudAndHasNoMark() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.cloud))
        let view = rig.view
        #expect(view.bot == nil && view.markLayer.isHidden)
        #expect(Self.text(view.meta).hasPrefix("Cloud \u{B7} failed \u{B7} "))
        #expect(rig.seen.isSeen(Self.cloudRun), "a failed run is seen once opened")
        #expect(view.shownActions == [.web], "no PR, no Open PR")
        #expect(view.branch.isHidden)
    }

    @Test func aStrangeLinkGetsNoButton() async throws {
        let rig = try await rig()
        let date = Self.now
        let run = GrokRun(
            id: "run-strange", status: "FINISHED", createdAt: date, updatedAt: date, result: "Done.",
            prURL: URL(string: "https://github.com.evil.example/example/garden/pull/12"), branch: nil)
        rig.view.agent = GrokAgent(
            id: "bc-strange", name: "Fern_Water", url: URL(string: "http://cursor.com/agents/bc-strange"), repository: nil,
            createdAt: date, updatedAt: date, latestRunID: run.id, run: run)
        #expect(rig.view.shownActions.isEmpty)
        rig.view.open(.web)
        rig.view.open(.pr)
        #expect(rig.opened.isEmpty, "nothing opens a link the page would not show")
    }

    @Test func theActionsOpenTheAgentAndItsPR() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.fern))
        rig.view.open(.web)
        rig.view.open(.pr)
        #expect(rig.opened == [
            URL(string: "https://cursor.com/agents/bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000002")!,
            URL(string: "https://github.com/example/garden/pull/12")!,
        ])
        let rect = try #require(rig.view.actionRects[.web])
        let window = NSWindow(contentRect: rig.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = rig.view
        func click(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: rig.view.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        rig.view.mouseDown(with: click(.leftMouseDown))
        rig.view.mouseUp(with: click(.leftMouseUp))
        #expect(rig.opened.count == 3 && rig.opened.last == rig.view.agent?.url, "a click on Open on the web opens the agent")
    }

    // MARK: Sending

    @Test func cmdReturnFollowsUpOnTheAgentShown() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.fern))
        let field = rig.view.field
        field.string = "Add the tomato seedlings"
        field.keyDown(with: Self.commandReturn(nil))
        #expect(!field.isEditable, "the field holds still while the send is out")
        await rig.feed.sending?.value
        let request = try #require(await rig.api.requests.first { $0.httpMethod == "POST" })
        #expect(request.url?.absoluteString == "https://api.cursor.com/v1/agents/\(GrokAgentTests.fern)/runs")
        #expect(field.string.isEmpty, "a sent follow-up leaves the field empty")
        #expect(!field.isEditable, "and closed while its run works")
        #expect(Self.text(rig.view.word).isEmpty && rig.view.word.isHidden)
        await rig.feed.reading?.value
    }

    @Test func withNoAgentCmdReturnStartsOneAndShowsIt() async throws {
        let rig = try await rig()
        rig.view.field.string = "Find a picnic spot"
        #expect(rig.view.send())
        await rig.feed.sending?.value
        let request = try #require(await rig.api.requests.first { $0.httpMethod == "POST" })
        #expect(request.url?.absoluteString == "https://api.cursor.com/v1/agents")
        #expect(rig.view.field.string.isEmpty)
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 2, "the list has been read again, and it lags the start")
        let started = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000005"
        #expect(rig.header.chosen == started && rig.view.agent?.id == started, "the new agent's page shows")
        #expect(!rig.view.sendEnabled && !rig.view.field.isEditable, "and it works, so the field waits")
    }

    @Test func aFollowUpShowsItsRunAtOnce() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.fern))
        await rig.api.hold()
        rig.view.field.string = "Add the tomato seedlings"
        #expect(rig.view.send())
        await rig.feed.sending?.value
        let fern = try Self.agent(rig, GrokAgentTests.fern)
        #expect(fern.run?.id == "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000006" && fern.isWorking, "before the list is read again")
        #expect(rig.header.state(of: fern) == .working && Self.text(rig.view.meta).hasPrefix("Fern \u{B7} working"))
        #expect(!rig.view.sendEnabled && !rig.view.field.isEditable, "the field waits on the new run")
        #expect(rig.view.shownActions == [.web, .pr], "the agent's PR stays with it")
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.release()
        await rig.feed.reading?.value
    }

    @Test func aNewTaskKeepsItsAgentIDUntilItIsSent() async throws {
        let rig = try await rig()
        let view = rig.view
        await rig.api.set(sends: .offline)
        view.field.string = "Find a picnic spot"
        #expect(view.send())
        await rig.feed.sending?.value
        #expect(view.field.string == "Find a picnic spot" && Self.text(view.word) == "Offline")
        await rig.api.set(sends: nil)
        #expect(view.send())
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        try #require(rig.presenter.commands.first { $0.id == GrokPresenter.newCloudTask }).action()
        view.field.string = "Compare three tents"
        #expect(view.send())
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        let ids = await Self.startedIDs(rig)
        #expect(ids.count == 3)
        #expect(ids[0] == ids[1], "a retry of one draft asks for the agent the first try may have started")
        #expect(ids[2] != ids[0], "a new draft mints its own")
    }

    @Test func aConflictOnTheDraftsIDClearsTheField() async throws {
        let rig = try await rig()
        let view = rig.view
        let pages = await rig.api.firstPages
        await rig.api.set(sends: .status(409, body: GrokFeedTests.error("agent_id_conflict")))
        view.field.string = "Find a picnic spot"
        #expect(view.send())
        await rig.feed.sending?.value
        #expect(view.field.string.isEmpty && view.word.isHidden, "the first try landed, so this one counts as sent")
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == pages + 1)
    }

    @Test func anUnreadableAnswerClearsTheFieldAndReadsAgain() async throws {
        let rig = try await rig()
        let view = rig.view
        await rig.api.set(sends: .ok(Data("not json".utf8)))
        for agent in [nil, GrokAgentTests.fern] as [String?] {
            if let agent { rig.header.choose(.agent(agent)) }
            let pages = await rig.api.firstPages
            view.field.string = "Add the tomato seedlings"
            #expect(view.send())
            await rig.feed.sending?.value
            #expect(view.field.string.isEmpty && view.word.isHidden)
            await rig.feed.reading?.value
            #expect(await rig.api.firstPages == pages + 1)
        }
        #expect(await rig.api.posts == 2)
    }

    @Test func aHeldCmdReturnNeverSendsAgain() async throws {
        let rig = try await rig()
        let window = NSWindow(contentRect: rig.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = rig.view
        #expect(window.makeFirstResponder(rig.view.field))
        let field = rig.view.field
        field.string = "Find a picnic spot"
        field.keyDown(with: Self.commandReturn(window, repeating: true))
        #expect(field.performKeyEquivalent(with: Self.commandReturn(window, repeating: true)), "the repeat is taken, not typed")
        #expect(rig.feed.sending == nil && field.string == "Find a picnic spot")
        #expect(await rig.api.posts == 0)
    }

    @Test func switchingAgentsSwapsTheirDrafts() async throws {
        let rig = try await rig()
        let field = rig.view.field
        let newTask = try #require(rig.presenter.commands.first { $0.id == GrokPresenter.newCloudTask })
        field.string = "Compare three tents"
        rig.header.choose(.agent(GrokAgentTests.fern))
        #expect(field.string.isEmpty, "Fern has no draft yet")
        field.string = "Add the tomato seedlings"
        rig.header.choose(.agent(GrokAgentTests.cloud))
        #expect(field.string.isEmpty)
        field.string = "Try the walnut one"
        rig.header.choose(.agent(GrokAgentTests.fern))
        #expect(field.string == "Add the tomato seedlings")
        newTask.action()
        #expect(field.string == "Compare three tents")
        rig.header.choose(.agent(GrokAgentTests.cloud))
        #expect(field.string == "Try the walnut one")

        rig.header.choose(.agent(GrokAgentTests.fern))
        #expect(rig.view.send())
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        let request = try #require(await rig.api.requests.first { $0.httpMethod == "POST" })
        #expect(request.url?.path == "/v1/agents/\(GrokAgentTests.fern)/runs")
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("Add the tomato seedlings"))
        #expect(field.string.isEmpty, "a sent draft is gone")
        rig.header.choose(.agent(GrokAgentTests.cloud))
        #expect(field.string == "Try the walnut one", "and only that one")
    }

    @Test func aFollowUpWhoseAgentIsArchivedNeverStartsAnAgent() async throws {
        let rig = try await rig()
        let field = rig.view.field
        rig.header.choose(.agent(GrokAgentTests.cloud))
        field.string = "Try the walnut one"
        let listed = String(decoding: try GrokAgentTests.fixture("agents-1"), as: UTF8.self)
        await rig.api.set(page: Data(listed.replacingOccurrences(of: "\"id\": \"\(GrokAgentTests.cloud)\"", with: "\"id\": \"bc-gone\"").utf8))
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.header.chosen == nil && rig.view.agent == nil)
        #expect(field.string.isEmpty && Self.text(rig.view.placeholder) == "New cloud task", "the field holds the new task's draft")
        #expect(!rig.view.send())
        field.keyDown(with: Self.commandReturn(nil))
        #expect(rig.feed.sending == nil)
        #expect(await rig.api.posts == 0)

        await rig.api.set(page: Data(listed.utf8))
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        rig.header.choose(.agent(GrokAgentTests.cloud))
        #expect(field.string == "Try the walnut one", "its draft waits under its own id")
    }

    @Test func returnAloneStartsANewLine() async throws {
        let rig = try await rig()
        let field = rig.view.field
        field.string = "First line"
        field.setSelectedRange(NSRange(location: 10, length: 0))
        field.insertNewline(nil)
        field.insertText("second", replacementRange: field.selectedRange())
        #expect(field.string == "First line\nsecond")
        #expect(await rig.api.posts == 0)
        #expect(rig.view.fieldLines == 2, "the field grows a line")
    }

    @Test func aFollowUpHeldBackKeepsItsWordAndClearsWhenAReadFindsItSent() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.fern))
        let view = rig.view
        await rig.api.set(sends: .offline)
        try await rig.api.set(fernRun: "run-landed", created: Self.now.addingTimeInterval(1))
        await rig.api.hold()
        view.field.string = "Add the tomato seedlings"
        #expect(view.send())
        await rig.feed.sending?.value
        #expect(Self.text(view.word) == "Offline" && view.field.string == "Add the tomato seedlings")
        #expect(view.send())
        #expect(Self.text(view.word) == "Offline" && !view.word.isHidden, "held back, it still says why")
        #expect(await rig.api.posts == 1)
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.release()
        await rig.feed.reading?.value
        #expect(view.field.string.isEmpty && view.word.isHidden, "the read found it sent")
        #expect(await rig.api.posts == 1)
    }

    @Test func aBlankFieldSendsNothing() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.fern))
        let before = await rig.api.requests.count
        for text in ["", " ", "\n\n", " \t\n "] {
            rig.view.field.string = text
            #expect(!rig.view.send())
            rig.view.field.keyDown(with: Self.commandReturn(nil))
        }
        #expect(rig.feed.sending == nil && rig.view.field.isEditable)
        #expect(await rig.api.requests.count == before)
    }

    @Test func noFollowUpWhileTheAgentWorks() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.dory))
        let view = rig.view
        #expect(view.agent?.isWorking == true)
        #expect(!view.sendEnabled && !view.field.isEditable)
        #expect(Self.text(view.meta).hasPrefix("Dory \u{B7} working \u{B7} "))
        view.field.string = "Stop and summarize"
        #expect(!view.send())
        #expect(rig.feed.sending == nil)
        #expect(await rig.api.posts == 0)
    }

    @Test func aFailedSendSaysWhyBesideTheFieldAndKeepsTheText() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.fern))
        let view = rig.view
        for (answer, word) in [(GrokTransportResult.status(409), "Not sent"), (.status(401), "Key refused"), (.offline, "Offline")] {
            await rig.api.set(sends: answer)
            view.field.string = "Add the tomato seedlings"
            #expect(view.send())
            await rig.feed.sending?.value
            #expect(view.field.string == "Add the tomato seedlings", "nothing typed is lost")
            #expect(Self.text(view.word) == word && !view.word.isHidden)
            #expect(view.field.isEditable)
            #expect(rig.feed.failure == nil && rig.header.failure == nil, "the sidebar keeps to the reads")
            let box = view.fieldBox.frame
            #expect(view.word.frame.maxX <= box.maxX && view.word.frame.minX >= view.fieldScroll.frame.maxX, "beside the text")
        }
        await rig.api.set(sends: nil)
        await rig.feed.reading?.value
        rig.later = GrokFeed.clockSlack
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(view.send(), "an offline send waits on a read begun a slack after it, which finds no newer run")
        await rig.feed.sending?.value
        #expect(view.word.isHidden && view.field.string.isEmpty)
        await rig.feed.reading?.value
    }

    // MARK: Seen

    @Test func aRunThatEndsOnScreenIsSeenOnlyWhileTheWindowIsKey() async throws {
        let rig = try await rig()
        rig.presenter.shown()
        await rig.feed.reading?.value
        rig.header.choose(.agent(GrokAgentTests.dory))
        let finished = String(decoding: try GrokAgentTests.fixture("run-dory"), as: UTF8.self).replacingOccurrences(of: "RUNNING", with: "FINISHED")
        await rig.api.set(run: Data(finished.utf8), id: Self.doryRun)
        rig.isKey = false
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.feed.list?.agents[1].run?.status == "FINISHED")
        #expect(!rig.seen.isSeen(Self.doryRun), "the owner was not looking")
        #expect(rig.header.state(of: try Self.agent(rig, GrokAgentTests.dory)) == .done(seen: false))
        rig.isKey = true
        rig.view.onBecameKey()
        #expect(rig.seen.isSeen(Self.doryRun), "he comes back to the window with it on screen")
        #expect(Self.text(rig.view.meta).hasPrefix("Dory \u{B7} done"))
        rig.presenter.hidden()
    }

    @Test func aRunThatEndsWhileTheOwnerReadsIsSeen() async throws {
        let rig = try await rig()
        rig.presenter.shown()
        await rig.feed.reading?.value
        rig.header.choose(.agent(GrokAgentTests.dory))
        let finished = String(decoding: try GrokAgentTests.fixture("run-dory"), as: UTF8.self).replacingOccurrences(of: "RUNNING", with: "FINISHED")
        await rig.api.set(run: Data(finished.utf8), id: Self.doryRun)
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.seen.isSeen(Self.doryRun))
        #expect(rig.view.field.isEditable, "the field opens once the run ends")
        rig.presenter.hidden()
    }

    @Test func aRunThatEndsWithTheRoomHiddenStillNeedsTheOwner() async throws {
        let rig = try await rig()
        rig.presenter.shown()
        await rig.feed.reading?.value
        rig.header.choose(.agent(GrokAgentTests.dory))
        rig.presenter.hidden()
        let finished = String(decoding: try GrokAgentTests.fixture("run-dory"), as: UTF8.self).replacingOccurrences(of: "RUNNING", with: "FINISHED")
        await rig.api.set(run: Data(finished.utf8), id: Self.doryRun)
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(!rig.seen.isSeen(Self.doryRun))
        rig.presenter.shown()
        #expect(rig.seen.isSeen(Self.doryRun), "the room comes back with its page on screen")
        await rig.feed.reading?.value
        rig.presenter.hidden()
    }

    // MARK: Commands

    @Test func theRoomBringsRefreshAndNewCloudTask() async throws {
        let rig = try await rig()
        let commands = rig.presenter.commands
        let refresh = try #require(commands.first { $0.id == GrokPresenter.refreshAgents })
        #expect(refresh.title == "Refresh Agents" && refresh.shortcut == KeyEquivalent("r") && refresh.group.menu == .view)
        let new = try #require(commands.first { $0.id == GrokPresenter.newCloudTask })
        #expect(new.title == "New Cloud Task" && new.shortcut == nil && new.group == .paletteOnly)

        let pages = await rig.api.firstPages
        refresh.action()
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == pages + 1)
        #expect(rig.dials == 1, "and asks the dials again")

        let window = NSWindow(contentRect: rig.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = rig.view
        rig.header.choose(.agent(GrokAgentTests.fern))
        new.action()
        #expect(rig.header.chosen == nil && rig.view.agent == nil)
        #expect(Self.text(rig.view.placeholder) == "New cloud task")
        #expect(window.firstResponder === rig.view.field)
    }

    @Test func anAgentArchivedElsewhereTakesItsPageWithIt() async throws {
        let rig = try await rig()
        rig.header.choose(.agent(GrokAgentTests.cloud))
        let gone = String(decoding: try GrokAgentTests.fixture("agents-1"), as: UTF8.self)
            .replacingOccurrences(of: "\"id\": \"\(GrokAgentTests.cloud)\"", with: "\"id\": \"bc-gone\"")
        await rig.api.set(page: Data(gone.utf8))
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.feed.failure == nil && rig.feed.list?.agents.contains { $0.id == "bc-gone" } == true)
        #expect(rig.header.chosen == nil && rig.view.agent == nil)
        #expect(Self.text(rig.view.empty) == "No agent chosen")
    }

    // MARK: Dials

    @Test func aRunThatReachesItsEndAsksTheDialsAgain() async throws {
        let rig = try await rig()
        #expect(rig.dials == 0, "the first read only learns where the runs stand")
        rig.presenter.shown()
        await rig.feed.reading?.value
        #expect(rig.dials == 0, "nothing ended")
        let finished = String(decoding: try GrokAgentTests.fixture("run-dory"), as: UTF8.self).replacingOccurrences(of: "RUNNING", with: "FINISHED")
        await rig.api.set(run: Data(finished.utf8), id: Self.doryRun)
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.dials == 1)
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.dials == 1, "an ended run asks once")
        rig.presenter.hidden()
    }

    @Test func aRunThatEndsWithGrokHiddenLeavesTheDialsBe() async throws {
        let rig = try await rig()
        let finished = String(decoding: try GrokAgentTests.fixture("run-dory"), as: UTF8.self).replacingOccurrences(of: "RUNNING", with: "FINISHED")
        await rig.api.set(run: Data(finished.utf8), id: Self.doryRun)
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.feed.list?.agents[1].run?.status == "FINISHED")
        #expect(rig.dials == 0, "another room's gauges show, and Grok's ask when it does")
    }

    @Test func aRunBegunAndEndedBetweenReadsAsksTheDialsToo() async throws {
        let rig = try await rig()
        let moved = String(decoding: try GrokAgentTests.fixture("agents-1"), as: UTF8.self)
            .replacingOccurrences(of: "\"latestRunId\": \"\(Self.fernRun)\"", with: "\"latestRunId\": \"run-quick\"")
            .replacingOccurrences(of: "2026-12-21T17:09:48.031Z", with: "2026-12-21T17:30:00.000Z")
        let quick = String(decoding: try GrokAgentTests.fixture("run-fern"), as: UTF8.self)
            .replacingOccurrences(of: "\"id\": \"\(Self.fernRun)\"", with: "\"id\": \"run-quick\"")
        rig.presenter.shown()
        await rig.feed.reading?.value
        await rig.api.set(page: Data(moved.utf8))
        await rig.api.set(run: Data(quick.utf8), id: "run-quick")
        rig.feed.refreshNow()
        await rig.feed.reading?.value
        #expect(rig.feed.list?.agents.first?.run?.id == "run-quick")
        #expect(rig.dials == 1)
        rig.presenter.hidden()
    }

    @Test func theDialsReadThroughTheRoomsOwnClient() async throws {
        let rig = try await rig()
        let ids = [GrokAgentTests.fern, GrokAgentTests.dory, GrokAgentTests.cloud, GrokAgentTests.bare]
        let spent: [(Int, Double)] = [(1_000_000, 100), (500_000, 50), (0, 0), (0, 0)]
        for (id, (tokens, cents)) in zip(ids, spent) {
            await rig.api.set(usage: .ok(GrokUsageTests.usage(tokens == 0 ? [] : [("run-\(id)", tokens, cents)])), agent: id)
        }
        guard case .reading(let reading) = await rig.presenter.usage(defaults: defaults.defaults, now: Self.now)() else {
            Issue.record("no reading")
            return
        }
        #expect(reading.week?.numeral == "1.5M" && reading.fable?.numeral == "$1.50")
        #expect(abs((reading.fable?.used ?? 0) - 1.5 / GrokUsage.defaultCostBudget) < 1e-9)
        let asked = await rig.api.requests
        #expect(asked.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer test-key" })
    }

    // MARK: The switch

    @Test func theRoomCountsItsWorkingAgentsAndRollsUpItsMarks() async throws {
        let rig = try await rig()
        #expect(rig.presenter.running == [.grok: 1])
        #expect(rig.presenter.waiting == [.grok: .ring], "a finished run and a failed one need the owner")
        rig.header.choose(.agent(GrokAgentTests.fern))
        rig.header.choose(.agent(GrokAgentTests.cloud))
        #expect(rig.presenter.waiting == [.grok: .filledDot], "once both are read, the working agent leads")
    }

    /// A sidebar in `room` with the switch reading the presenter, as the public edition wires it.
    private func stage(_ rig: Rig, room: Room) -> (SidebarStage, SwitchNavigator) {
        let stage = SidebarStage([], size: CGSize(width: 260, height: 900))
        stage.fake.setRoom(room)
        let headers = RoomHeaders()
        headers.set(
            rig.header, for: .grok, running: { [weak presenter = rig.presenter] in presenter?.running ?? [:] },
            waiting: { [weak presenter = rig.presenter] in presenter?.waiting ?? [:] })
        let navigator = SwitchNavigator(headers: headers)
        stage.view.navigator = navigator
        stage.controller.reload()
        stage.view.layoutSubtreeIfNeeded()
        return (stage, navigator)
    }

    @Test func theSwitchMarksGrokWhileAnAgentNeedsTheOwner() async throws {
        let rig = try await rig()
        RoomCatalog.install(RoomCatalog.publicRooms + [GrokRoute.room])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let (stage, navigator) = stage(rig, room: .personal)
        defer { stage.close() }
        let mark = try #require(navigator.roomMarks[.grok])
        #expect(!mark.isHidden && mark.mark == .ring, "Personal on screen, an agent needs the owner")
        rig.header.choose(.agent(GrokAgentTests.fern))
        rig.header.choose(.agent(GrokAgentTests.cloud))
        stage.view.layoutSubtreeIfNeeded()
        #expect(mark.mark == .filledDot, "seeing both leaves the working agent's mark")

        stage.controller.setChoice(.grok)
        stage.view.layoutSubtreeIfNeeded()
        #expect(mark.isHidden, "with Grok on screen its segment carries no mark")
    }

    @Test func theFieldKeepsItsKeysWhenTheCanvasHandsThemOut() throws {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
        let canvas = CanvasView(
            manager: SessionManager(environment: environment), driver: nil, appearance: AppearanceModel(system: StubSystemAppearance(.graphite)))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = canvas
        let view = GrokAgentView(frame: .zero)
        canvas.showRoomContent(view)
        #expect(window.firstResponder === view, "the page takes the room's keys")
        #expect(window.makeFirstResponder(view.field))
        canvas.focusActiveLeaf()
        #expect(window.firstResponder === view.field, "and a field on it keeps them through a relayout or the window's return")
    }

    // MARK: The route

    @Test func theRoomComesOnlyWithItsKey() {
        let exists = GrokRoute.keyExists
        defer {
            GrokRoute.keyExists = exists
            RoomCatalog.install(RoomCatalog.publicRooms)
        }
        var asked = 0
        RoomCatalog.install(RoomCatalog.publicRooms)
        GrokRoute.keyExists = {
            asked += 1
            return false
        }
        GrokRoute.prepare()
        #expect(RoomCatalog.rooms.map(\.room) == [.work, .personal] && asked == 1, "no key, no trace of the room")
        GrokRoute.keyExists = {
            asked += 1
            return true
        }
        GrokRoute.prepare()
        GrokRoute.prepare()
        #expect(RoomCatalog.rooms.map(\.name) == ["Work", "Personal", "Grok"], "the third room, once")
        #expect(asked == 2, "a catalog that lists it asks the Keychain no more")
        let grok = RoomCatalog.rooms[2]
        #expect(grok.room == .grok && grok.appearance == .carbon && grok.content == .grok)
        #expect(grok.dials.titles == ("Tokens", "Cost") && grok.dials.period == nil)
        let key = CommandCatalog.rooms.last
        #expect(key?.title == "Grok" && key?.id == .selectRoom(3) && key?.shortcut == KeyEquivalent("3", [.command, .option]))
        #expect(RoomCatalog.next(after: .personal) == .grok && RoomCatalog.next(after: .grok) == .work)
    }

    @Test func onlyALiveAppReadsAndItBeginsAtInstall() async throws {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
        try FileManager.default.createDirectory(at: test.support, withIntermediateDirectories: true)
        let bots = #"[{"name": "Fern", "role": "Plants"}, {"name": "Dory", "role": "Recipes", "mark": "corner"}]"#
        try Data(bots.utf8).write(to: test.support.appending(path: "grok-bots.json"))
        let api = try FakeGrokAPI()
        let reads = GrokKeyReads()
        /// Installs the room into a catalog that lists it, on the fixtures' clock, hands back the dials' source the install
        /// set, and puts every hook back before anything waits, since other suites read them too.
        func install(_ app: AppController) -> @MainActor () -> UsageMonitor.Fetch {
            let key = GrokRoute.key, transport = GrokRoute.transport, dials = GrokRoute.dialSource
            let bots = GrokRoute.bots, now = GrokRoute.now
            GrokRoute.key = { reads.key() }
            GrokRoute.transport = api.transport
            GrokRoute.bots = { GrokBotFile.bots(in: $0) }
            GrokRoute.now = { Self.now }
            RoomCatalog.install(RoomCatalog.publicRooms + [GrokRoute.room])
            GrokRoute.install(into: app)
            RoomCatalog.install(RoomCatalog.publicRooms)
            let installed = GrokRoute.dialSource
            GrokRoute.key = key
            GrokRoute.transport = transport
            GrokRoute.dialSource = dials
            GrokRoute.bots = bots
            GrokRoute.now = now
            return installed
        }

        let without = AppController(
            environment: environment, defaults: defaults.defaults, capturePath: test.base.appending(path: "capture.png").path,
            system: StubSystemAppearance(.graphite))
        RoomCatalog.install(RoomCatalog.publicRooms)
        let before = GrokRoute.presenter
        GrokRoute.install(into: without)
        #expect(GrokRoute.presenter === before && without.roomHeaders[.grok] == nil, "a catalog without the room installs nothing")

        let capture = AppController(
            environment: environment, defaults: defaults.defaults, capturePath: test.base.appending(path: "capture.png").path,
            system: StubSystemAppearance(.graphite))
        let quietDials = install(capture)
        let quiet = try #require(GrokRoute.presenter?.feed)
        #expect(quiet.reading == nil, "a capture reads nothing at install")
        quiet.refreshNow()
        await quiet.reading?.value
        #expect(await quietDials()() == .unavailable, "its dials read nothing")
        let asked = await api.requests
        #expect(reads.count == 0 && asked.isEmpty, "nor asks the Keychain or the network when it shows")

        let live = AppController(
            environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite))
        let liveDials = install(live)
        let presenter = try #require(GrokRoute.presenter)
        #expect(presenter.header.bots.map(\.name) == ["Fern", "Dory"] && presenter.header.bots.map(\.mark) == [.wedge, .corner])
        let real = presenter.feed
        #expect(real.reading != nil && !real.isShown, "a live app reads at once, with the room hidden")
        await real.reading?.value
        #expect(await api.firstPages == 1 && reads.count > 0)
        _ = await liveDials()()
        let archived = await api.lists.last.flatMap { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems }
        #expect(archived?.contains(URLQueryItem(name: "includeArchived", value: "true")) == true, "the dials ask through the room's client")
        #expect(presenter.header.list?.agents.count == 4)
        #expect(presenter.header.seen === real.seen && presenter.seen === real.seen, "one seen store for the room")
        #expect(live.roomHeaders[.grok] === presenter.header)
        #expect(live.roomHeaders.running == [.grok: 1], "the working agent counts on the switch")
    }

    @Test func aBotKeptThroughTheAppReachesItsRoomAndItsFile() throws {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US", saveDelay: .milliseconds(20))
        let app = AppController(
            environment: environment, defaults: defaults.defaults, capturePath: test.base.appending(path: "capture.png").path,
            system: StubSystemAppearance(.graphite))
        RoomCatalog.install(RoomCatalog.publicRooms + [GrokRoute.room])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let bots = GrokRoute.bots
        GrokRoute.bots = { GrokBotFile.bots(in: $0) }
        defer { GrokRoute.bots = bots }
        GrokRoute.install(into: app)
        let presenter = try #require(GrokRoute.presenter)
        #expect(app.grokBots().isEmpty && presenter.header.bots.isEmpty)
        let kept = try app.keepGrokBot(GrokBotFile.Entry(name: "Ludo", role: "Games", mark: "squares")).get()
        #expect(kept == [GrokBot(name: "Ludo", role: "Games", mark: .squares)])
        #expect(GrokBotFile.entries(in: test.support) == [GrokBotFile.Entry(name: "Ludo", role: "Games", mark: "squares")])
        #expect(presenter.header.bots == kept && app.grokBots() == kept, "the room redraws with the bot")
    }

    @Test func aBotNamedLaterReachesTheRoom() async throws {
        let rig = try await rig()
        let support = try GrokTestBots.folder()
        let presenter = GrokPresenter(
            feed: rig.feed, header: GrokSidebarHeader(seen: rig.seen), view: GrokAgentView(frame: .zero), seen: rig.seen,
            bots: { GrokBotFile.bots(in: support) })
        #expect(presenter.header.bots.isEmpty)
        _ = GrokBotFile.keep(GrokBotFile.Entry(name: "Fern", role: "Plants"), in: support)
        presenter.botsChanged()
        #expect(presenter.header.bots == [GrokBot(name: "Fern", role: "Plants", mark: .wedge)])
        presenter.header.choose(.agent(GrokAgentTests.fern))
        #expect(presenter.view.bot?.key == "fern" && Self.text(presenter.view.title) == "Plan the spring beds")
    }

    // MARK: Capture

    /// The page in Carbon with Fern's finished plan: a reply of three paragraphs and a PR. It writes
    /// `captures/out/grok-page.png`.
    @Test func thePageDrawsAnAgentsReply() throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let size = CGSize(width: 1200, height: 800)
        let date = Self.now.addingTimeInterval(-42 * 60)
        let reply = """
            Planned the spring beds in garden/2026-12-22.md. It holds three beds, two open questions and the week's \
            watering, in the order the garden notes keep.

            The beds: tomatoes along the south fence, beans on the trellis by the shed, and the herbs in the raised box \
            nearest the kitchen door, where the morning sun reaches first.

            The open questions: whether the squash fits beside the beans, and whether to sow the carrots before the frost \
            date. Both are at the top of the plan, with what each choice needs.
            """
        let run = GrokRun(
            id: "run-capture", status: "FINISHED", createdAt: date, updatedAt: date, result: reply,
            prURL: URL(string: "https://github.com/example/garden/pull/12"), branch: "cursor/plan-spring-beds-a1b2")
        let agent = GrokAgent(
            id: "bc-capture", name: "Fern_Plan the spring beds", url: URL(string: "https://cursor.com/agents/bc-capture"),
            repository: "garden", createdAt: date, updatedAt: date, latestRunID: run.id, run: run)
        let view = GrokAgentView(frame: CGRect(origin: .zero, size: size))
        view.now = { Self.now }
        // The page sits on the canvas as it does in the app, so AppKit flips its text views as it does there.
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSView(frame: CGRect(origin: .zero, size: size))
        window.contentView = host
        host.addSubview(view)
        view.contentsScale = 2
        view.show(agent, bot: GrokTestBots.bots[0], state: .done(seen: true))
        #expect(Self.text(view.meta) == "Fern \u{B7} done \u{B7} 42m")
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        // The renderer reads its scene top down, and AppKit's own layers bottom up, so one more flip stands them upright.
        let upright = CALayer()
        upright.isGeometryFlipped = true
        upright.frame = CGRect(origin: .zero, size: size)
        upright.addSublayer(try #require(host.layer))
        let image = try CaptureRenderer.image(of: upright, size: size, scale: 2, ground: Appearance.carbon.tokens[.bg])
        #expect(image.width == 2400 && image.height == 1600)
        #expect(SidebarCapture.write(image, to: Self.folder.appending(path: "grok-page.png")))
    }
}
