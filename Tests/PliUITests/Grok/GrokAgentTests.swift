import Foundation
import PliProtocol
@testable import PliUI
import Testing

/// Agents and runs as the Cloud Agents API gives them, the bot each belongs to by its name, and the state its latest
/// run puts it in.
@Suite struct GrokAgentTests {
    private let defaults = TestDefaults()
    nonisolated static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appending(path: "Fixtures", directoryHint: .isDirectory)

    nonisolated static func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: folder.appending(path: name + ".json"))
    }

    static let fern = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000002"
    static let dory = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000003"
    static let cloud = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000004"
    static let bare = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000001"

    /// Both pages of the fixture list, in the API's order.
    static func listed() throws -> [GrokAgent] {
        let first = try GrokAgent.page(fixture("agents-1"))
        let second = try GrokAgent.page(fixture("agents-2"))
        return first.agents + second.agents
    }

    private func agent(_ name: String, run status: String? = nil) -> GrokAgent {
        let date = Date(timeIntervalSince1970: 1_797_400_000)
        let run = status.map {
            GrokRun(id: "run-1", status: $0, createdAt: date, updatedAt: date, result: nil, prURL: nil, branch: nil)
        }
        return GrokAgent(
            id: "bc-1", name: name, url: nil, repository: nil, createdAt: date, updatedAt: date, latestRunID: run?.id, run: run)
    }

    @Test func aPageDecodesItsAgentsAndTheNextCursor() throws {
        let first = try GrokAgent.page(Self.fixture("agents-1"))
        #expect(first.agents.map(\.id) == [Self.fern, Self.dory, Self.cloud])
        #expect(first.next == "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000004")
        let second = try GrokAgent.page(Self.fixture("agents-2"))
        #expect(second.agents.map(\.id) == [Self.bare])
        #expect(second.next == nil)
    }

    @Test func anAgentKeepsItsNameURLRepositoryDatesAndLatestRun() throws {
        let agents = try Self.listed()
        let fern = agents[0]
        #expect(fern.name == "Fern_Plan the spring beds")
        #expect(fern.url == URL(string: "https://cursor.com/agents/bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000002"))
        #expect(fern.repository == "garden")
        #expect(fern.latestRunID == "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000002")
        #expect(fern.run == nil, "the list carries no run")
        #expect(abs(fern.createdAt.timeIntervalSince1970 - 1_797_872_531.512) < 0.0005, "fractional seconds survive")
        #expect(agents[1].repository == "recipes", "a .git ending is dropped")
        #expect(agents[2].repository == nil, "an empty repo list is no repo")
        #expect(agents[2].updatedAt == Date(timeIntervalSince1970: 1_797_866_409), "a date with no fraction decodes")
        #expect(agents[3].repository == nil && agents[3].latestRunID == nil)
    }

    @MainActor @Test func aListWithoutReposNamesTheRepoItsRunPushedTo() throws {
        let repos = #""repos": [{ "url": "https://github.com/example/garden", "startingRef": "main" }],"#
        let text = String(decoding: try Self.fixture("agents-1"), as: UTF8.self)
        #expect(text.contains(repos))
        var fern = try #require(GrokAgent.page(Data(text.replacingOccurrences(of: repos, with: "").utf8)).agents.first)
        #expect(fern.repository == nil && fern.repositoryName == nil, "no name until its run is read")
        fern.run = try GrokRun.decode(Self.fixture("run-fern"))
        #expect(fern.run?.repository == "garden")
        #expect(fern.repositoryName == "garden")
        #expect(GrokSidebarHeader.detail(fern, state: .done(seen: true)) == "garden \u{B7} done")
        var dory = try Self.listed()[1]
        dory.run = fern.run
        #expect(dory.repositoryName == "recipes", "the list's own repo wins")
        #expect(try GrokRun.decode(Self.fixture("run-cloud")).repository == nil)
    }

    @Test func aRunTakesItsReplyAndTheFirstBranchesPR() throws {
        let finished = try GrokRun.decode(Self.fixture("run-fern"))
        #expect(finished.id == "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000002")
        #expect(finished.status == "FINISHED")
        #expect(finished.result?.hasPrefix("Planned the spring beds") == true)
        #expect(finished.prURL == URL(string: "https://github.com/example/garden/pull/12"))
        #expect(finished.branch == "cursor/plan-spring-beds-a1b2")
        let running = try GrokRun.decode(Self.fixture("run-dory"))
        #expect(running.status == "RUNNING" && running.result == nil && running.prURL == nil && running.branch == nil)
        #expect(try GrokRun.decode(Self.fixture("run-cloud")).status == "ERROR")
    }

    // MARK: Links

    static let strangeLinks = [
        "file:///etc/hosts", "javascript:alert(1)", "http://cursor.com/agents/bc-1", "https://example.com/agents/bc-1",
        "https://cursor.com.evil.example/agents/bc-1", "https://evilcursor.com/agents/bc-1", "https://cursor.com@evil.example/",
        "https://cursor.com:8443/agents/bc-1", "https://me@cursor.com/agents/bc-1", "cursor.com/agents/bc-1",
        "https://evil.com%2F.cursor.com/agents/bc-1", "https://evil.com%40.cursor.com/agents/bc-1", "https://cursor%2Ecom/agents/bc-1",
        "https://evil_host.cursor.com/agents/bc-1",
    ]

    @Test func theWebLinkIsOnlyGrokBuildsSite() {
        for link in ["https://cursor.com/agents/bc-1", "https://www.cursor.com/agents/bc-1", "https://CURSOR.com/agents/bc-1"] {
            #expect(GrokLink.web(URL(string: link)) != nil, "\(link)")
        }
        for link in Self.strangeLinks + ["https://github.com/example/garden/pull/12"] {
            #expect(GrokLink.web(URL(string: link)) == nil, "\(link)")
        }
        #expect(GrokLink.web(nil) == nil)
    }

    @Test func thePRLinkIsOnlyGitHub() {
        #expect(GrokLink.pr(URL(string: "https://github.com/example/garden/pull/12")) != nil)
        let strange = Self.strangeLinks.map { $0.replacingOccurrences(of: "cursor.com", with: "github.com") } + [
            "https://gist.github.com/example/1", "https://cursor.com/agents/bc-1", "https://github.com.evil.example/example/garden/pull/12",
        ]
        for link in strange {
            #expect(GrokLink.pr(URL(string: link)) == nil, "\(link)")
        }
    }

    @Test func theAPIsStrangeLinksReadAsNone() throws {
        let fixture = String(decoding: try Self.fixture("agents-1"), as: UTF8.self)
        let page = fixture.replacingOccurrences(of: "https://cursor.com/agents/", with: "javascript:open('/")
        #expect(try GrokAgent.page(Data(page.utf8)).agents.allSatisfy { $0.url == nil })
        let run = String(decoding: try Self.fixture("run-fern"), as: UTF8.self)
            .replacingOccurrences(of: "https://github.com/example/garden/pull/12", with: "file:///Applications/Calculator.app")
        let finished = try GrokRun.decode(Data(run.utf8))
        #expect(finished.prURL == nil && finished.branch == "cursor/plan-spring-beds-a1b2", "the branch still reads")
    }

    @Test func aStartedAgentComesWithItsFirstRun() throws {
        let agent = try GrokAgent.created(Self.fixture("start"))
        #expect(agent.id == "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000005")
        #expect(agent.repository == nil)
        #expect(agent.run?.status == "CREATING" && agent.isWorking)
    }

    @Test func aFollowUpComesWithItsRun() throws {
        let run = try GrokRun.created(Self.fixture("followup"))
        #expect(run.id == "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000006" && run.status == "CREATING" && run.isActive)
    }

    @Test func aNamesBotPrefixIgnoresCase() throws {
        let bots = GrokTestBots.bots
        let agents = try Self.listed()
        #expect(agents.map { $0.bot(in: bots)?.key } == ["fern", "dory", nil, "fern"])
        #expect(agent("FERN_shout").bot(in: bots)?.key == "fern")
        #expect(agent("Kestrel_weekly numbers").bot(in: bots)?.key == "kestrel")
        #expect(agent("Fernery_practice").bot(in: bots) == nil, "the prefix ends at the underscore")
        #expect(agent("Fern draft").bot(in: bots) == nil)
    }

    @Test func theTaskDropsThePrefixUnlessNothingIsLeft() throws {
        let bots = GrokTestBots.bots
        let agents = try Self.listed()
        #expect(agents.map { $0.task(in: bots) }
            == ["Plan the spring beds", "Scale the bread recipe", "Compare three tents", "Fern_"])
        #expect(agent("Ludo_   ").task(in: bots) == "Ludo_   ", "a blank task keeps the full name")
        #expect(agent("ludo_ Pick the board game").task(in: bots) == "Pick the board game")
        #expect(agent("").task(in: bots) == "bc-1", "an agent with no name shows its id, never an empty row")
    }

    @Test func theLatestRunSetsTheState() {
        for status in ["CREATING", "RUNNING", "WAITING_FOR_BACKGROUND_WORK"] {
            #expect(agent("a", run: status).state(seen: false) == .working)
            #expect(agent("a", run: status).isWorking)
        }
        #expect(agent("a", run: "FINISHED").state(seen: false) == .done(seen: false))
        #expect(agent("a", run: "FINISHED").state(seen: true) == .done(seen: true))
        #expect(agent("a", run: "ERROR").state(seen: false) == .error(seen: false))
        #expect(agent("a", run: "EXPIRED").state(seen: true) == .error(seen: true))
        #expect(agent("a", run: "CANCELLED").state(seen: false) == .idle)
        #expect(agent("a").state(seen: false) == .idle)
        for status in ["FINISHED", "ERROR", "EXPIRED", "CANCELLED"] {
            #expect(!agent("a", run: status).isWorking)
        }
        #expect(!agent("a").isWorking)
    }

    @Test func seenRunsOutliveTheirReader() {
        let defaults = self.defaults.defaults
        let seen = GrokSeen(defaults: defaults)
        #expect(!seen.isSeen("run-1"))
        seen.see("run-1")
        #expect(seen.isSeen("run-1") && !seen.isSeen("run-2"))
        #expect(GrokSeen(defaults: defaults).isSeen("run-1"))
        #expect(defaults.stringArray(forKey: "grokSeenRuns") == ["run-1"])
    }
}
