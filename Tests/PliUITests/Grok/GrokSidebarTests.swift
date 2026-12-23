import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import QuartzCore
import Testing

/// The Grok room's sidebar, from SPEC 11.16: the bots as folder rows with their marks, an open bot's agents
/// under it, then Cloud and the agents no bot started as two-line rows.
@MainActor @Suite(.serialized) struct GrokSidebarTests {
    private let defaults = TestDefaults()
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// A header frame as a 260 pt card gives it: the card's padding in from each side.
    private let frame = CGRect(x: 16, y: 16, width: 228, height: 600)
    private let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "captures/out", directoryHint: .isDirectory)

    static func agent(_ id: String, _ name: String, repository: String? = nil, status: String? = nil, minutes: Double) -> GrokAgent {
        let date = now.addingTimeInterval(-minutes * 60)
        let run = status.map {
            GrokRun(id: "run-\(id)", status: $0, createdAt: date, updatedAt: date, result: nil, prURL: nil, branch: nil)
        }
        return GrokAgent(
            id: id, name: name, url: nil, repository: repository, createdAt: date, updatedAt: date, latestRunID: run?.id, run: run)
    }

    /// Two of Fern's, one of Ludo's and three of the owner's, listed out of order.
    static let agents = [
        agent("c-old", "Sort the record shelf", repository: "shelf", status: "CANCELLED", minutes: 2 * 24 * 60),
        agent("q-1", "Fern_Plan the spring beds", repository: "garden", status: "FINISHED", minutes: 30),
        agent("c-new", "Draft a packing list", status: "FINISHED", minutes: 4),
        agent("q-2", "fern_Order seed packets", status: "RUNNING", minutes: 90),
        agent("b-1", "Ludo_Score the puzzle round", repository: "games", status: "ERROR", minutes: 600),
        agent("c-mid", "Tidy the photo folder", repository: "photos", status: "RUNNING", minutes: 12),
    ]

    private func header(_ agents: [GrokAgent]? = agents, seen: [String] = [], open: Set<String> = []) -> (GrokSidebarHeader, CALayer) {
        let store = GrokSeen(defaults: defaults.defaults)
        store.see(seen)
        let header = GrokSidebarHeader(seen: store, now: { Self.now }, bots: GrokTestBots.bots)
        header.list = agents.map { GrokList(agents: $0, read: Self.now) }
        header.open = open
        let layer = CALayer()
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        return (header, layer)
    }

    private func text(_ layer: TextLayer) -> String? {
        (layer.string as? String) ?? (layer.string as? NSAttributedString)?.string
    }

    private func titles(_ header: GrokSidebarHeader) -> [String?] { header.rows.map { text($0.title) } }

    private func row(_ header: GrokSidebarHeader, _ title: String) throws -> GrokSidebarRow {
        try #require(header.rows.first { text($0.title) == title })
    }

    // MARK: Rows

    @Test func theRowsAreBotsThenCloudNewestFirst() {
        let (header, _) = header()
        #expect(titles(header) == [
            "Bots", "Fern", "Dory", "Kestrel", "Ludo",
            "Cloud", "Draft a packing list", "Tidy the photo folder", "Sort the record shelf",
        ])
        #expect(header.open.isEmpty, "every bot starts closed")
    }

    @Test func theLabelsAreTheFramesLabels() throws {
        let (header, layer) = header()
        let tokens = Appearance.carbon.tokens
        for name in ["Bots", "Cloud"] {
            let label = try row(header, name)
            let attributed = try #require(label.title.string as? NSAttributedString)
            let font = attributed.attribute(NSAttributedString.Key(kCTFontAttributeName as String), at: 0, effectiveRange: nil) as? NSFont
            #expect(font == Fonts.label)
            #expect(label.convert(label.title.frame, to: layer).minX == 16, "\(name) at the card's padding")
        }
        let bots = try row(header, "Bots")
        #expect(bots.frame.minY == 16 && bots.convert(bots.title.frame, to: layer).midY == 25, "Bots on the Frames label's line")
        #expect(bots.pill.isHidden, "Bots counts nothing")
        let cloud = try row(header, "Cloud")
        #expect(!cloud.pill.isHidden && text(cloud.count) == "3", "Cloud counts its agents")
        #expect(cloud.pill.backgroundColor == tokens[.surfaceRaised] && cloud.count.foregroundColor == tokens[.textDim])
    }

    @Test func aBotRowIsAFolderRowWithItsMarkAndRole() throws {
        let (header, layer) = header()
        let tokens = Appearance.carbon.tokens
        let bots = header.rows.filter { row in GrokTestBots.bots.contains { $0.name == text(row.title) } }
        #expect(bots.map(\.frame.minY) == [40, 86, 132, 178], "a folder row's pitch, its tail and the group gap: 46")
        #expect(bots.allSatisfy { $0.frame.height == Metrics.Sidebar.folderRow && $0.frame.minX == 8 && $0.frame.width == 244 })
        #expect(bots.map { text($0.role) } == GrokTestBots.bots.map { " \u{B7} " + $0.role })
        for (bot, mark) in zip(bots, GrokTestBots.bots.map(\.mark)) {
            let icon = bot.convert(bot.icon.frame, to: layer)
            #expect(icon == CGRect(x: 16, y: bot.frame.minY + 9, width: 16, height: 16), "a 16 pt mark where a frame's mark starts")
            #expect(bot.icon.fillRule == .evenOdd && bot.icon.fillColor == tokens[.textDim])
            let box = try #require(bot.icon.path?.boundingBoxOfPath)
            let full = try SVGPath.path(mark.pathData).boundingBoxOfPath
            #expect(abs(box.width - full.width / 2) < 0.01 && abs(box.minX - full.minX / 2) < 0.01, "\(mark) drawn from 32 at 16")
            #expect(bot.convert(bot.title.frame, to: layer).minX == 40, "the name 8 pt past the mark")
            #expect(bot.title.font as? NSFont == Fonts.name && bot.title.foregroundColor == tokens[.text])
            #expect(bot.role.font as? NSFont == Fonts.name && bot.role.foregroundColor == tokens[.textFaint])
            #expect(bot.convert(bot.role.frame, to: layer).minX == bot.convert(bot.title.frame, to: layer).maxX)
        }
        let fern = bots[0], ludo = bots[3], dory = bots[1]
        #expect(!fern.pill.isHidden && text(fern.count) == "2" && text(ludo.count) == "1")
        #expect(fern.pill.frame.minX == fern.role.frame.maxX + Metrics.Sidebar.pillGap)
        #expect(dory.pill.isHidden && dory.mark?.isHidden != false, "a bot with no agents shows no count and no mark")
        let rolled = try #require(fern.mark)
        #expect(!rolled.isHidden && rolled.mark == .ring, "needs you outranks working")
        #expect(fern.convert(rolled.position, to: layer) == CGPoint(x: 240.5, y: fern.frame.midY), "at the right edge")
        #expect(ludo.mark?.mark == .ring, "a failed run waits on the owner")
    }

    @Test func anOpenBotListsItsAgentsIndented() throws {
        let (header, layer) = header(open: ["fern"])
        #expect(titles(header) == [
            "Bots", "Fern", "Plan the spring beds", "Order seed packets", "Dory", "Kestrel", "Ludo", "Cloud", "Draft a packing list", "Tidy the photo folder", "Sort the record shelf",
        ])
        let fern = try row(header, "Fern")
        #expect(fern.mark?.isHidden != false && text(fern.count) == "2", "open, it keeps its count and drops the mark")
        let members = [try row(header, "Plan the spring beds"), try row(header, "Order seed packets")]
        #expect(members.map(\.frame.minY) == [78, 126], "members follow their folder at once, a frame row apart")
        #expect(try row(header, "Dory").frame.minY == 182, "the next bot a group gap below the last member")
        for member in members {
            #expect(member.convert(try #require(member.mark).position, to: layer).x == 33.5, "a member's mark is indented")
            #expect(member.convert(member.title.frame, to: layer).minX == 44)
        }
        #expect(members.map { text($0.detail) } == ["garden \u{B7} needs you", "no repo \u{B7} working"])
        #expect(members.map { $0.mark?.mark } == [.ring, .filledDot])
    }

    @Test func anAgentRowIsAFrameRow() throws {
        let (header, layer) = header()
        let tokens = Appearance.carbon.tokens
        let cloud = header.rows.suffix(3)
        #expect(cloud.map(\.frame.minY) == [254, 302, 350], "a section below Ludo, then the label and its gap")
        #expect(cloud.allSatisfy { $0.frame.height == Metrics.Sidebar.leafRow })
        #expect(cloud.map { text($0.detail) } == ["no repo \u{B7} needs you", "photos \u{B7} working", "shelf \u{B7} idle"])
        #expect(cloud.map { text($0.age) } == ["4m", "12m", "2d"])
        #expect(cloud.map { $0.mark?.mark } == [.ring, .filledDot, .smallDimDot])
        for agent in cloud {
            let mark = try #require(agent.mark)
            #expect(agent.convert(mark.position, to: layer) == CGPoint(x: 19.5, y: agent.frame.minY + Metrics.Sidebar.firstLine))
            #expect(agent.convert(agent.title.frame, to: layer).minX == 30 && agent.title.font as? NSFont == Fonts.name)
            #expect(agent.detail.font as? NSFont == Fonts.data && agent.detail.foregroundColor == tokens[.textFaint])
            #expect(agent.convert(agent.age.frame, to: layer).maxX == 244, "the age at the card's padding")
            #expect(agent.age.font as? NSFont == Fonts.data && agent.age.foregroundColor == tokens[.textFaint])
            #expect(agent.fill.isHidden, "no agent is chosen")
        }
        let height: CGFloat = 350 + 46 - 16
        #expect(header.height(width: 260) == height, "down to the last agent's foot")
    }

    @Test func theStatusWordsFollowTheStates() {
        let (header, _) = header([
            Self.agent("a", "Seen", status: "FINISHED", minutes: 1),
            Self.agent("b", "Failed", status: "ERROR", minutes: 2),
            Self.agent("c", "Expired and seen", status: "EXPIRED", minutes: 3),
            Self.agent("d", "Waiting", status: "WAITING_FOR_BACKGROUND_WORK", minutes: 4),
            Self.agent("e", "Never run", minutes: 5),
        ], seen: ["run-a", "run-c"])
        #expect(header.rows.suffix(5).map { text($0.detail) } == [
            "no repo \u{B7} done", "no repo \u{B7} failed", "no repo \u{B7} failed", "no repo \u{B7} working", "no repo \u{B7} idle",
        ])
        #expect(header.rows.suffix(5).map { $0.mark?.mark } == [.smallDimDot, .ring, .smallDimDot, .filledDot, .smallDimDot])
    }

    @Test func agesCountMinutesHoursAndDays() {
        #expect(GrokSidebarHeader.age(20) == "1m", "under a minute reads as one")
        #expect(GrokSidebarHeader.age(4 * 60 + 59) == "4m")
        #expect(GrokSidebarHeader.age(59 * 60) == "59m")
        #expect(GrokSidebarHeader.age(60 * 60) == "1h")
        #expect(GrokSidebarHeader.age(23 * 3600 + 3599) == "23h")
        #expect(GrokSidebarHeader.age(2 * 86400 + 5) == "2d")
        let ran = Self.agent("r", "Ran", minutes: 120)
        var later = ran
        later.run = GrokRun(
            id: "run-r", status: "FINISHED", createdAt: ran.createdAt, updatedAt: Self.now.addingTimeInterval(-300), result: nil,
            prURL: nil, branch: nil)
        #expect(GrokSidebarHeader.age(of: ran, now: Self.now) == "2h")
        #expect(GrokSidebarHeader.age(of: later, now: Self.now) == "5m", "the latest change, the run's or the agent's")
    }

    @Test func aNameThatIsOnlyItsPrefixShowsWhole() throws {
        let (header, _) = header([Self.agent("q", "Fern_", status: "FINISHED", minutes: 1)], open: ["fern"])
        #expect(titles(header).prefix(3) == ["Bots", "Fern", "Fern_"], "it is still Fern's, and its row never reads empty")
    }

    @Test func noListShowsTheBotsAndAnEmptyCloud() throws {
        let (header, _) = header(nil)
        #expect(titles(header) == ["Bots", "Fern", "Dory", "Kestrel", "Ludo", "Cloud"])
        #expect(header.rows.allSatisfy { $0.pill.isHidden })
        let height: CGFloat = 230 + 18 - 16
        #expect(header.height(width: 260) == height, "down to the Cloud label's line")
    }

    @Test func aFailureShowsItsWordUnderCloud() throws {
        let (header, layer) = header()
        let tokens = Appearance.carbon.tokens
        for (failure, word) in [
            (GrokFailure.noKey, "No key in the Keychain"), (.refused, "Key refused"), (.offline, "Offline"), (.failed(500), "Not read"),
        ] {
            header.failure = failure
            header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
            let index = try #require(header.rows.firstIndex { text($0.title) == "Cloud" })
            let line = header.rows[index + 1]
            #expect(text(line.title) == word)
            #expect(line.title.font as? NSFont == Fonts.data && line.title.foregroundColor == tokens[.textFaint])
            #expect(line.frame.minY == 248 && line.convert(line.title.frame, to: layer).minX == 16, "a line under the label")
            #expect(header.rows[index + 2].frame.minY == 272, "the agents a label gap under it")
            #expect(header.rows.count == 10, "the last agents stay")
        }
        header.failure = nil
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        #expect(header.rows.count == 9 && header.rows[6].frame.minY == 254)
    }

    // MARK: Choosing

    @Test func choosingAnAgentGivesItTheBand() throws {
        let (header, layer) = header()
        let tokens = Appearance.carbon.tokens
        var chosen: [String?] = []
        header.onChoose = { chosen.append($0?.id) }
        let frames = header.frames(in: frame)
        #expect(header.click(at: CGPoint(x: frames[7].midX, y: frames[7].midY), in: frame))
        #expect(header.chosen == "c-mid" && chosen == ["c-mid"])
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        let row = try row(header, "Tidy the photo folder")
        #expect(!row.fill.isHidden && row.fill.backgroundColor == tokens[.surfaceRaised] && row.fill.cornerRadius == Metrics.Sidebar.rowRadius)
        #expect(row.age.foregroundColor == tokens[.accentText] && row.detail.foregroundColor == tokens[.textDim])
        #expect(header.click(at: CGPoint(x: frames[7].midX, y: frames[7].midY), in: frame))
        #expect(chosen == ["c-mid"], "the agent already shown does nothing")
        #expect(!header.click(at: CGPoint(x: frames[0].midX, y: frames[0].midY), in: frame), "a label takes no click")
    }

    @Test func clickingABotOpensAndClosesIt() {
        let (header, _) = header()
        var changes = 0
        header.onChange = { changes += 1 }
        let fern = header.frames(in: frame)[1]
        #expect(header.click(at: CGPoint(x: fern.minX + 2, y: fern.midY), in: frame), "a bot takes a click across its band")
        #expect(header.open == ["fern"] && changes == 1)
        #expect(header.click(at: CGPoint(x: fern.midX, y: fern.midY), in: frame))
        #expect(header.open.isEmpty && changes == 2)
    }

    @Test func aChosenAgentThatLeavesTheListIsLetGo() {
        let (header, _) = header()
        header.chosen = "c-mid"
        var chosen: [String?] = []
        header.onChoose = { chosen.append($0?.id) }
        header.list = GrokList(agents: Self.agents, read: Self.now.addingTimeInterval(15))
        #expect(header.chosen == "c-mid" && chosen.isEmpty)
        header.list = GrokList(agents: Self.agents.filter { $0.id != "c-mid" }, read: Self.now.addingTimeInterval(30))
        #expect(header.chosen == nil && chosen == [nil], "an archived agent's page leaves with it")
    }

    @Test func aRunSeenRedrawsItsRow() throws {
        let store = GrokSeen(defaults: defaults.defaults)
        let header = GrokSidebarHeader(seen: store, now: { Self.now }, bots: GrokTestBots.bots)
        header.list = GrokList(agents: Self.agents, read: Self.now)
        let layer = CALayer()
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        var changes = 0
        header.onChange = { changes += 1 }
        store.see("run-c-new")
        header.seenChanged()
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        let row = try row(header, "Draft a packing list")
        #expect(changes == 1 && text(row.detail) == "no repo \u{B7} done")
    }

    // MARK: VoiceOver

    @Test func theBotsAreDisclosuresAndTheAgentsButtons() throws {
        let (header, _) = header()
        header.chosen = "c-new"
        let elements = header.accessibilityElements(in: NSView()).compactMap { $0 as? NSAccessibilityElement }
        #expect(elements.count == 9)
        #expect(elements[0].accessibilityRole() == .staticText && elements[0].accessibilityValue() as? String == "Bots")
        let fern = elements[1]
        #expect(fern.accessibilityRole() == .button && fern.accessibilityLabel() == "Fern, Plants")
        #expect(fern.accessibilityValue() as? String == "2" && fern.isAccessibilityExpanded() == false)
        #expect(elements[5].accessibilityValue() as? String == "Cloud, 3")
        let agent = elements[6]
        #expect(agent.accessibilityRole() == .button && agent.accessibilityLabel() == "Draft a packing list")
        #expect(agent.accessibilityValue() as? String == "no repo \u{B7} needs you, 4m" && agent.isAccessibilitySelected())
        #expect(fern.accessibilityPerformPress() && header.open == ["fern"])
        var chosen: [String?] = []
        header.onChoose = { chosen.append($0?.id) }
        #expect(elements[7].accessibilityPerformPress() && chosen == ["c-mid"])
    }

    @Test func withNoBotsCloudStandsAlone() throws {
        let store = GrokSeen(defaults: defaults.defaults)
        let header = GrokSidebarHeader(seen: store, now: { Self.now })
        header.list = GrokList(agents: Self.agents, read: Self.now)
        let layer = CALayer()
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        #expect(titles(header) == [
            "Cloud", "Draft a packing list", "Tidy the photo folder", "Fern_Plan the spring beds", "fern_Order seed packets",
            "Ludo_Score the puzzle round", "Sort the record shelf",
        ], "with no bots named every agent is Cloud's, newest first, under its full name")
        #expect(header.rows[0].frame.minY == 16, "Cloud takes the Bots label's line")
        var changes = 0
        header.onChange = { changes += 1 }
        header.bots = GrokTestBots.bots
        header.layout(in: frame, palette: .carbon, scale: 2, into: layer)
        #expect(changes == 1 && titles(header).prefix(2) == ["Bots", "Fern"], "named bots redraw the header")
    }

    // MARK: In the sidebar

    /// A sidebar on `room` with the switch and `header` registered for Grok, as the public edition has it.
    private func stage(_ header: GrokSidebarHeader, room: Room = .grok) -> SidebarStage {
        let stage = SidebarStage([], size: CGSize(width: 260, height: 900))
        stage.fake.setRoom(room)
        let headers = RoomHeaders()
        headers.set(header, for: .grok)
        stage.view.navigator = SwitchNavigator(headers: headers)
        stage.controller.reload()
        stage.view.layoutSubtreeIfNeeded()
        return stage
    }

    private func click(_ stage: SidebarStage, _ rect: CGRect) {
        let point = CGPoint(x: rect.midX, y: rect.midY - stage.controller.scroll)
        stage.view.list.mouseDown(with: stage.mouse(.leftMouseDown, at: point))
        stage.view.list.mouseUp(with: stage.mouse(.leftMouseUp, at: point))
    }

    @Test func underTheSwitchTheSidebarRoutesClicksToTheHeader() throws {
        RoomCatalog.install(RoomCatalog.publicRooms + [GrokRoute.room])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let header = GrokSidebarHeader(seen: GrokSeen(defaults: defaults.defaults), now: { Self.now }, bots: GrokTestBots.bots)
        header.list = GrokList(agents: Self.agents, read: Self.now)
        let stage = stage(header)
        defer { stage.close() }
        let layout = stage.controller.layout
        #expect(layout.switchFrame == CGRect(x: 16, y: 16, width: 228, height: Metrics.ViewSwitch.height), "the switch stays on top")
        let content = SwitchNavigator.contentFrame(in: layout.headerFrame)
        #expect(content.minY == layout.switchFrame.maxY + Metrics.Sidebar.listGap, "the header starts where a list would")
        let closed = header.height(width: 260)
        #expect(layout.headerFrame.height == Metrics.ViewSwitch.height + Metrics.Sidebar.listGap + closed)
        #expect(header.rowHost.superlayer != nil && header.accessibility.superview === stage.view.list)
        var chosen: [String?] = []
        header.onChoose = { chosen.append($0?.id) }
        click(stage, header.frames(in: content)[1])
        #expect(header.open == ["fern"])
        let opened = SwitchNavigator.contentFrame(in: stage.controller.layout.headerFrame)
        #expect(stage.controller.layout.headerFrame.height == layout.headerFrame.height + 2 * Metrics.Sidebar.leafRowPitch)
        click(stage, header.frames(in: opened)[2])
        #expect(chosen == ["q-1"] && header.chosen == "q-1")

        let segments = SwitchNavigator.segments(in: stage.controller.layout.switchFrame, count: 3)
        click(stage, segments[0])
        #expect(stage.fake.room == .work, "the switch still switches")
        stage.view.layoutSubtreeIfNeeded()
        #expect(header.rowHost.superlayer == nil && header.accessibility.superview == nil, "another room takes the header away")
        #expect(stage.controller.layout.headerFrame.height == Metrics.ViewSwitch.height)
    }

    // MARK: Capture

    /// The header in Carbon under the switch, with Fern open and Cloud listing the agents no bot started. It writes
    /// `captures/out/grok-sidebar.png`.
    @Test func theSidebarDrawsTheBotsAndCloud() throws {
        RoomCatalog.install(RoomCatalog.publicRooms + [GrokRoute.room])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let header = GrokSidebarHeader(seen: GrokSeen(defaults: defaults.defaults), now: { Self.now }, bots: GrokTestBots.bots)
        header.list = GrokList(agents: Self.agents, read: Self.now)
        header.open = ["fern"]
        header.chosen = "c-mid"
        let host = FakeSidebarHost()
        host.setRoom(.grok)
        let view = PliUI.SidebarView(frame: CGRect(origin: .zero, size: SidebarCapture.size))
        view.palette = .carbon
        view.scaleOverride = 2
        view.connect(host: host, lifts: nil, commands: nil)
        let headers = RoomHeaders()
        headers.set(header, for: .grok)
        view.navigator = SwitchNavigator(headers: headers)
        view.layoutSubtreeIfNeeded()
        view.cardView.card.layoutIfNeeded()
        let image = try SidebarCapture.render(view)
        #expect(SidebarCapture.write(image, to: folder.appending(path: "grok-sidebar.png")))
    }
}
