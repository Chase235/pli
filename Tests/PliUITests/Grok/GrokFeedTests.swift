import Foundation
import PliProtocol
@testable import PliUI
import Testing

/// Stands in for api.cursor.com: answers by method and path from the fixtures and records every request. Held, it
/// keeps the next list read waiting, with the answer it had when the read arrived, until the test releases it.
actor FakeGrokAPI {
    private(set) var requests: [URLRequest] = []
    /// Each list page by the cursor that asks for it, the first under nil.
    var pages: [String?: Data]
    /// Each run by its id.
    var runs: [String: Data]
    /// Each agent's usage answer by agent id.
    var usages: [String: GrokTransportResult] = [:]
    /// Each agent's pages of runs by agent id, then by the cursor that asks for the page.
    var runLists: [String: [String?: Data]] = [:]
    /// When set, every request gets this answer.
    var answer: GrokTransportResult?
    /// When set, every POST gets this answer, and the reads still answer from the fixtures.
    var sends: GrokTransportResult?
    private let started: Data
    private let followed: Data
    private var holdsNext = false
    private var held: [CheckedContinuation<Void, Never>] = []
    /// How long each run read takes, so reads in flight overlap.
    private var runPause: Duration?
    private var inFlight = 0
    /// The most requests ever in flight at once.
    private(set) var mostInFlight = 0

    init() throws {
        pages = [nil: try GrokAgentTests.fixture("agents-1"), "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000004": try GrokAgentTests.fixture("agents-2")]
        runs = [
            "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000002": try GrokAgentTests.fixture("run-fern"),
            "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000003": try GrokAgentTests.fixture("run-dory"),
            "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000004": try GrokAgentTests.fixture("run-cloud"),
        ]
        started = try GrokAgentTests.fixture("start")
        followed = try GrokAgentTests.fixture("followup")
    }

    func respond(_ request: URLRequest) async -> GrokTransportResult {
        requests.append(request)
        inFlight += 1
        mostInFlight = max(mostInFlight, inFlight)
        defer { inFlight -= 1 }
        let result = route(request)
        if let runPause, request.url?.pathComponents.count == 6 { try? await Task.sleep(for: runPause) }
        if holdsNext, Self.isList(request) {
            holdsNext = false
            await withCheckedContinuation { held.append($0) }
        }
        return result
    }

    private func route(_ request: URLRequest) -> GrokTransportResult {
        if let answer { return answer }
        if let sends, request.httpMethod == "POST" { return sends }
        guard let url = request.url else { return .status(400) }
        let parts = url.pathComponents
        switch (request.httpMethod ?? "GET", parts.count) {
        case ("GET", 3) where Self.isList(request): return pages[Self.cursor(url)].map { .ok($0) } ?? .status(404)
        case ("GET", 5) where parts[4] == "usage": return usages[parts[3]] ?? .status(404)
        case ("GET", 5) where parts[4] == "runs": return runLists[parts[3]]?[Self.cursor(url)].map { .ok($0) } ?? .status(404)
        case ("GET", 6) where parts[4] == "runs": return runs[parts[5]].map { .ok($0) } ?? .status(404)
        case ("POST", 3): return .ok(started)
        case ("POST", 5) where parts[4] == "runs": return .ok(followed)
        default: return .status(404)
        }
    }

    private static func cursor(_ url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "cursor" }?.value
    }

    private static func isList(_ request: URLRequest) -> Bool {
        request.httpMethod == "GET" && request.url?.path == "/v1/agents"
    }

    var lists: [URLRequest] { requests.filter(Self.isList) }
    /// The list reads that began a read, as opposed to a later page.
    var firstPages: Int { lists.filter { $0.url?.query?.contains("cursor=") == false }.count }
    /// The run ids read, in the order asked.
    var runReads: [String] {
        requests.compactMap { request in
            guard request.httpMethod == "GET", let parts = request.url?.pathComponents, parts.count == 6 else { return nil }
            return parts[5]
        }
    }
    /// The agents whose usage was asked for, in the order asked.
    var usageReads: [String] { reads(of: "usage").map(\.agent) }
    /// The cursor of each page of an agent's runs asked for, nil for the first.
    func runListCursors(_ agent: String) -> [String?] {
        reads(of: "runs").filter { $0.agent == agent }.map(\.cursor)
    }
    var heldCount: Int { held.count }
    var posts: Int { requests.filter { $0.httpMethod == "POST" }.count }

    func set(answer: GrokTransportResult?) { self.answer = answer }
    func set(sends: GrokTransportResult?) { self.sends = sends }
    func set(page: Data, cursor: String? = nil) { pages[cursor] = page }
    func set(run: Data?, id: String) { runs[id] = run }
    func set(usage: GrokTransportResult?, agent: String) { usages[agent] = usage }
    func set(runs page: Data, agent: String, cursor: String? = nil) { runLists[agent, default: [:]][cursor] = page }
    func set(runPause: Duration?) { self.runPause = runPause }
    func hold() { holdsNext = true }

    /// Lists Fern on a newer run, `id`, begun at `created`, as the API would once a follow-up landed.
    func set(fernRun id: String, created: Date, status: String = "RUNNING") throws {
        let page = String(decoding: try GrokAgentTests.fixture("agents-1"), as: UTF8.self).replacingOccurrences(
            of: #""latestRunId": "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000002""#, with: #""latestRunId": "\#(id)""#)
        pages[nil] = Data(page.utf8)
        let date = created.formatted(.iso8601)
        runs[id] = Data(#"{"id": "\#(id)", "agentId": "\#(GrokAgentTests.fern)", "status": "\#(status)", "createdAt": "\#(date)", "updatedAt": "\#(date)"}"#.utf8)
    }

    func release() {
        for waiting in held { waiting.resume() }
        held = []
    }

    private func reads(of kind: String) -> [(agent: String, cursor: String?)] {
        requests.compactMap { request in
            guard request.httpMethod == "GET", let url = request.url, url.pathComponents.count == 5, url.pathComponents[4] == kind
            else { return nil }
            return (url.pathComponents[3], Self.cursor(url))
        }
    }

    nonisolated var transport: GrokTransport {
        { request in await self.respond(request) }
    }
}

@MainActor @Suite struct GrokFeedTests {
    private static let ids = [GrokAgentTests.fern, GrokAgentTests.dory, GrokAgentTests.cloud, GrokAgentTests.bare]
    private static let fernRun = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000002"
    private static let doryRun = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000003"
    private static let cloudRun = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000004"
    private static let readAt = Date(timeIntervalSince1970: 1_797_900_000)

    private struct Rig {
        let feed: GrokFeed
        let api: FakeGrokAPI
        let support: URL
        let clock: ManualClock
        let seen: GrokSeen
    }

    /// Hands each rig a seen store of its own and keeps every domain until the test ends, which removes them.
    @MainActor private final class Domains {
        private var made: [TestDefaults] = []

        func make() -> UserDefaults {
            let domain = TestDefaults()
            made.append(domain)
            return domain.defaults
        }
    }

    private let domains = Domains()

    /// `seenBefore` fills the seen store before the feed opens, which turns off the first launch's seeing. `keyReads`,
    /// when given, hands out the key and counts each time it is asked.
    private func rig(
        key: String? = "test-key", keyReads: GrokKeyReads? = nil, support: URL? = nil, api: FakeGrokAPI? = nil,
        seenBefore: [String] = []
    ) throws -> Rig {
        let api = try api ?? FakeGrokAPI()
        let support = try support ?? GrokTestBots.folder()
        let clock = ManualClock()
        let seen = GrokSeen(defaults: domains.make())
        for run in seenBefore { seen.see(run) }
        let client = keyReads.map { reads in GrokClient(key: { reads.key() }, transport: api.transport) } ?? client(api, key: key)
        let feed = GrokFeed(
            client: client, support: support, seen: seen, clock: clock.timer, now: { Self.readAt.addingTimeInterval(clock.now) })
        return Rig(feed: feed, api: api, support: support, clock: clock, seen: seen)
    }

    private func client(_ api: FakeGrokAPI, key: String?) -> GrokClient {
        GrokClient(key: { key }, transport: api.transport)
    }

    private func failure<Value>(_ result: Result<Value, GrokFailure>) -> GrokFailure? {
        if case .failure(let failure) = result { failure } else { nil }
    }

    private func read(_ feed: GrokFeed) async {
        feed.refreshNow()
        await feed.reading?.value
    }

    /// One page of agents, each on a latest run, as the list gives them.
    private static func page(_ agents: [(id: String, run: String, updated: String)]) -> Data {
        let rows = agents.map { agent in
            #"{"id":"\#(agent.id)","name":"\#(agent.id)","status":"ACTIVE","createdAt":"2026-12-18T09:00:00Z","#
                + #""updatedAt":"\#(agent.updated)","latestRunId":"\#(agent.run)"}"#
        }
        return Data(#"{"items":[\#(rows.joined(separator: ","))]}"#.utf8)
    }

    private static func run(_ id: String) -> Data {
        Data(#"{"id":"\#(id)","status":"FINISHED","createdAt":"2026-12-18T09:00:01Z","updatedAt":"2026-12-18T09:05:00Z"}"#.utf8)
    }

    /// The API's error body for `code`.
    static func error(_ code: String) -> Data {
        Data(#"{"error":{"code":"\#(code)","message":"conflict"}}"#.utf8)
    }

    private func body(_ request: URLRequest) -> NSDictionary? {
        request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary }
    }

    private func failure<Value>(of result: Result<Value, GrokFailure>) -> GrokFailure? {
        guard case .failure(let failure) = result else { return nil }
        return failure
    }

    private func edited(_ fixture: String, _ old: String, _ new: String) throws -> Data {
        let text = String(decoding: try GrokAgentTests.fixture(fixture), as: UTF8.self)
        #expect(text.contains(old))
        return Data(text.replacingOccurrences(of: old, with: new).utf8)
    }

    // MARK: The client

    @Test func theListAsksForLiveAgentsAHundredAtATimeAndFollowsTheCursor() async throws {
        let rig = try rig()
        await read(rig.feed)
        let lists = await rig.api.lists
        #expect(lists.count == 2)
        for (index, request) in lists.enumerated() {
            let url = try #require(request.url)
            #expect(url.scheme == "https" && url.host() == "api.cursor.com" && url.path == "/v1/agents")
            #expect(request.httpMethod == "GET")
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
            #expect(query["limit"] == "100" && query["includeArchived"] == "false")
            #expect(query["cursor"] == (index == 0 ? nil : "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000004"))
        }
        #expect(rig.feed.list?.agents.map(\.id) == Self.ids)
        #expect(rig.feed.list?.read == Self.readAt)
        #expect(rig.feed.failure == nil)
    }

    /// An id from a saved list or a reply goes into a path only in the API's own form, so none can steer a request.
    @Test func anIDOutOfTheAPIsFormSendsNothing() async throws {
        let api = try FakeGrokAPI()
        let client = client(api, key: "test-key")
        for agent in ["bc-1/../../v1/me", "bc-1?x=1", "bc-1#x", "bc-", "run-1", "bc-1 2", "bc-\u{E9}", "../bc-1", "bc-1%2F"] {
            #expect(failure(await client.runs(agent: agent, since: Self.readAt)) == .badID, "\(agent)")
            #expect(failure(await client.usage(agent: agent)) == .badID)
            #expect(failure(await client.followUp(agent: agent, text: "Water the herbs")) == .badID)
            #expect(failure(await client.run(agent: agent, run: Self.fernRun)) == .badID)
        }
        for run in ["run-1/..", "run-", "bc-1", "run-1?x"] {
            #expect(failure(await client.run(agent: GrokAgentTests.fern, run: run)) == .badID, "\(run)")
        }
        #expect(await api.requests.isEmpty)
        #expect(GrokFailure.badID.word == "Not sent")
        #expect(GrokClient.isAgentID(GrokClient.newAgentID()) && GrokClient.isAgentID("bc-many-10") && GrokClient.isRunID("run-bc-many-10"))
    }

    @Test func everyRequestCarriesTheKey() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        rig.feed.followUp(fern, "Add the tomato seedlings")
        await rig.feed.sending?.value
        rig.feed.start("Find a picnic spot")
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        let requests = await rig.api.requests
        #expect(requests.count > 6)
        for request in requests {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        }
    }

    @Test func noKeyAsksNothing() async throws {
        for key in [nil, ""] as [String?] {
            let rig = try rig(key: key)
            await read(rig.feed)
            #expect(rig.feed.failure == .noKey)
            #expect(rig.feed.list == nil)
            let client = client(rig.api, key: key)
            #expect(await client.agents() == .failure(.noKey))
            #expect(await client.run(agent: GrokAgentTests.fern, run: Self.fernRun) == .failure(.noKey))
            #expect(await client.start("Find a picnic spot", id: GrokClient.newAgentID()) == .failure(.noKey))
            #expect(failure(of: await client.followUp(agent: GrokAgentTests.fern, text: "More")) == .noKey)
            #expect(await rig.api.requests.isEmpty)
        }
    }

    @Test func eachRefusalIsWorded() async throws {
        let answers: [(GrokTransportResult, GrokFailure)] = [
            (.status(401), .refused), (.status(403), .refused), (.status(500), .failed(500)), (.status(429), .failed(429)),
            (.offline, .offline), (.ok(Data("not json".utf8)), .failed(0)),
        ]
        for (answer, expected) in answers {
            let api = try FakeGrokAPI()
            await api.set(answer: answer)
            let client = client(api, key: "test-key")
            #expect(await client.agents() == .failure(expected))
            #expect(await client.run(agent: GrokAgentTests.fern, run: Self.fernRun) == .failure(expected))
            let started = await client.start("Find a picnic spot", id: GrokClient.newAgentID())
            let followed = failure(of: await client.followUp(agent: GrokAgentTests.fern, text: "More"))
            if case .ok = answer {
                #expect(started == .success(nil) && followed == nil, "a send the API took counts as sent, read or not")
            } else {
                #expect(started == .failure(expected) && followed == expected)
            }
        }
    }

    @Test func theKeyComesFromTheKeychainItemThroughSecurity() throws {
        #expect(GrokClient.keychainArguments == ["find-generic-password", "-a", "pli", "-s", "pli-grok-build-api-key", "-w"])
        let bin = try GrokTestBots.folder()
        let security = bin.appending(path: "security")
        func script(_ body: String) throws {
            try Data("#!/bin/sh\n\(body)".utf8).write(to: security)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: security.path)
        }
        try script("[ \"$*\" = \"find-generic-password -a pli -s pli-grok-build-api-key -w\" ] || exit 2\necho test-key\n")
        #expect(GrokClient.keychain(executable: security) == "test-key", "the trailing newline is trimmed")
        try script("echo 'security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain.' >&2\nexit 44\n")
        #expect(GrokClient.keychain(executable: security) == nil)
        try script("exit 0\n")
        #expect(GrokClient.keychain(executable: security) == nil, "an empty answer is no key")
    }

    // MARK: The feed

    @Test func aFailedReadKeepsTheLastAgentsAndSaysWhy() async throws {
        let rig = try rig()
        await read(rig.feed)
        let good = try #require(rig.feed.list)
        await rig.api.set(answer: .offline)
        await read(rig.feed)
        #expect(rig.feed.list == good, "the agents stay on screen")
        #expect(rig.feed.failure == .offline)
        await rig.api.set(answer: .status(401))
        await read(rig.feed)
        #expect(rig.feed.list == good && rig.feed.failure == .refused)
        await rig.api.set(answer: nil)
        await read(rig.feed)
        #expect(rig.feed.failure == nil)
    }

    @Test func eachAgentCarriesItsLatestRun() async throws {
        let rig = try rig(seenBefore: ["run-elsewhere"])
        await read(rig.feed)
        let agents = try #require(rig.feed.list?.agents)
        #expect(agents.map { $0.run?.status } == ["FINISHED", "RUNNING", "ERROR", nil])
        #expect(agents[0].run?.prURL == URL(string: "https://github.com/example/garden/pull/12"))
        #expect(agents.map(rig.feed.state(of:)) == [.done(seen: false), .working, .error(seen: false), .idle])
        rig.seen.see(Self.fernRun)
        rig.seen.see(Self.cloudRun)
        #expect(agents.map(rig.feed.state(of:)) == [.done(seen: true), .working, .error(seen: true), .idle])
    }

    @Test func runsAreReadOnlyForAgentsThatMayHaveMoved() async throws {
        let rig = try rig()
        await read(rig.feed)
        #expect(await rig.api.runReads.sorted() == [Self.fernRun, Self.doryRun, Self.cloudRun])

        await read(rig.feed)
        #expect(await rig.api.runReads.count == 4, "only the working agent's run is read again")
        #expect(await rig.api.runReads.last == Self.doryRun)
        #expect(rig.feed.list?.agents[0].run?.status == "FINISHED", "a run not read again stays")

        await rig.api.set(page: try edited("agents-1", "2026-12-21T17:09:48.031Z", "2026-12-21T17:30:00.000Z"))
        await read(rig.feed)
        #expect(await Array(rig.api.runReads.suffix(2)).sorted() == [Self.fernRun, Self.doryRun], "a changed agent is read")

        let next = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000007"
        await rig.api.set(page: try edited("agents-1", "\"latestRunId\": \"\(Self.cloudRun)\"", "\"latestRunId\": \"\(next)\""))
        await rig.api.set(run: try edited("run-dory", Self.doryRun, next), id: next)
        await read(rig.feed)
        let reads = await rig.api.runReads
        #expect(reads.count == 9 && Set(reads.suffix(3)) == [Self.fernRun, Self.doryRun, next], "a new run is read")
        #expect(rig.feed.list?.agents[2].run?.id == next && rig.feed.list?.agents[2].isWorking == true)

        await rig.api.set(run: nil, id: Self.doryRun)
        await read(rig.feed)
        #expect(rig.feed.list?.agents[1].run?.status == "RUNNING", "a run that fails to read keeps the last one")
        #expect(rig.feed.failure == nil)
    }

    @Test func onePollAsksForTheKeyOnce() async throws {
        let reads = GrokKeyReads()
        let rig = try rig(keyReads: reads)
        await read(rig.feed)
        #expect(await rig.api.requests.count == 5)
        #expect(reads.count == 1, "two pages and three runs, one security")
        for id in Self.ids { await rig.api.set(usage: .ok(GrokUsageTests.usage([])), agent: id) }
        let dials = await GrokUsage.fetch(client: rig.feed.client, budget: GrokUsage.Budget(tokens: 1, dollars: 1), now: Self.readAt)
        #expect(dials != .unavailable)
        #expect(await rig.api.usageReads.count == 4)
        #expect(reads.count == 2, "the dials read once too")
    }

    @Test func runsAreReadFourAtATime() async throws {
        let api = try FakeGrokAPI()
        let ids = (1...10).map { "bc-many-\($0)" }
        await api.set(page: Self.page(ids.map { ($0, "run-\($0)", "2026-12-21T17:00:00Z") }))
        for id in ids { await api.set(run: Self.run("run-\(id)"), id: "run-\(id)") }
        await api.set(runPause: .milliseconds(20))
        let rig = try rig(api: api)
        await read(rig.feed)
        #expect(await Set(api.runReads) == Set(ids.map { "run-\($0)" }))
        #expect(rig.feed.list?.agents.allSatisfy { $0.run?.status == "FINISHED" } == true)
        let most = await api.mostInFlight
        #expect(most <= GrokFeed.runReads && most > 1, "\(most) in flight")
    }

    @Test func withNoSavedListAnAgentQuietForADayIsNotRead() async throws {
        let api = try FakeGrokAPI()
        let fresh = ("bc-fresh", "run-fresh", "2026-12-21T17:00:00Z")
        await api.set(page: Self.page([fresh, ("bc-stale", "run-stale", "2026-12-20T00:39:00Z")]))
        for id in ["run-fresh", "run-stale"] { await api.set(run: Self.run(id), id: id) }
        let rig = try rig(api: api)
        await read(rig.feed)
        #expect(await api.runReads == ["run-fresh"])
        let stale = try #require(rig.feed.list?.agents.last)
        #expect(stale.run == nil && rig.feed.state(of: stale) == .idle)
        await read(rig.feed)
        #expect(await api.runReads == ["run-fresh"], "it stays unread")
        await api.set(page: Self.page([fresh, ("bc-stale", "run-stale", "2026-12-22T00:30:00Z")]))
        await read(rig.feed)
        #expect(await api.runReads == ["run-fresh", "run-stale"], "until it changes")
        #expect(rig.feed.list?.agents.last?.run?.status == "FINISHED")
    }

    @Test func startSendsThePromptWithNoRepoAndNoPR() async throws {
        let rig = try rig()
        await read(rig.feed)
        let id = "bc-00000000-0000-4000-8000-000000000009"
        rig.feed.start("  Find a picnic spot\n", id: id)
        await rig.feed.sending?.value
        let started = try #require(rig.feed.list?.agents.first)
        #expect(started.id == "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000005" && started.isWorking, "the new agent shows at once")
        #expect(rig.feed.list?.agents.count == 5)
        await rig.feed.reading?.value
        let request = try #require(await rig.api.requests.first { $0.httpMethod == "POST" })
        #expect(request.url?.absoluteString == "https://api.cursor.com/v1/agents")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(body(request) == ["prompt": ["text": "Find a picnic spot"], "agentId": id, "autoCreatePR": false] as NSDictionary)
        #expect(await rig.api.firstPages == 2, "a send reads the list again")
    }

    @Test func aMintedAgentIDTakesTheAPIsForm() {
        let ids = (0..<20).map { _ in GrokClient.newAgentID() }
        let form = /^bc-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
        #expect(ids.allSatisfy { $0.wholeMatch(of: form) != nil })
        #expect(Set(ids).count == ids.count)
    }

    @Test func aConflictOnTheDraftsOwnIDCountsAsSent() async throws {
        let rig = try rig()
        await read(rig.feed)
        let before = rig.feed.list
        var results: [Result<GrokAgent?, GrokFailure>] = []
        await rig.api.set(sends: .status(409, body: Self.error("agent_id_conflict")))
        #expect(rig.feed.start("Find a picnic spot", id: "bc-00000000-0000-4000-8000-000000000009") { results.append($0) })
        await rig.feed.sending?.value
        #expect(results == [.success(nil)], "an earlier send of this draft already started it")
        #expect(rig.feed.list == before && rig.feed.reading != nil, "and the list reads again to find it")
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 2)

        await rig.api.set(sends: .status(409, body: Self.error("agent_busy")))
        #expect(rig.feed.start("Find a picnic spot", id: "bc-00000000-0000-4000-8000-000000000009") { results.append($0) })
        await rig.feed.sending?.value
        #expect(results.last == .failure(.failed(409)), "any other conflict is not sent")
        #expect(rig.feed.reading == nil)
    }

    @Test func anUnreadableAnswerToASendCountsAsSent() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        var results: [Result<GrokAgent?, GrokFailure>] = []
        await rig.api.set(sends: .ok(Data("not json".utf8)))
        rig.feed.start("Find a picnic spot") { results.append($0) }
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        rig.feed.followUp(fern, "Add the tomato seedlings") { results.append($0) }
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        #expect(results == [.success(nil), .success(nil)])
        #expect(await rig.api.firstPages == 3, "each reads the list again")
    }

    @Test func aStartedAgentStaysUntilAReadListsItOrTwoMinutesPass() async throws {
        let rig = try rig()
        await read(rig.feed)
        let started = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000005"
        rig.feed.start("Find a picnic spot")
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        #expect(rig.feed.list?.agents.map(\.id) == [started] + Self.ids, "the list read has yet to carry it")
        rig.clock.advance(by: 119)
        await read(rig.feed)
        #expect(rig.feed.list?.agents.first?.id == started && rig.feed.list?.agents.first?.isWorking == true)
        rig.clock.advance(by: 1)
        await read(rig.feed)
        #expect(rig.feed.list?.agents.map(\.id) == Self.ids, "two minutes on, a list without it is believed")
    }

    @Test func aStartedAgentOnceListedFollowsTheList() async throws {
        let rig = try rig()
        await read(rig.feed)
        rig.feed.start("Find a picnic spot")
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        let started = "bc-4a1f2c3d-5e6f-4a7b-8c9d-000000000005"
        await rig.api.set(page: Self.page([(started, "run-started", "2026-12-21T18:00:00Z")]))
        await rig.api.set(run: Self.run("run-started"), id: "run-started")
        await read(rig.feed)
        #expect(rig.feed.list?.agents.map(\.id) == [started])
        await rig.api.set(page: try GrokAgentTests.fixture("agents-2"))
        await read(rig.feed)
        #expect(rig.feed.list?.agents.map(\.id) == [GrokAgentTests.bare], "archived since, it goes")
    }

    @Test func aFollowUpsRunIsTheAgentsAtOnce() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        await rig.api.hold()
        var heard = 0
        let observation = rig.feed.observe { heard += 1 }
        rig.feed.followUp(fern, "Add the tomato seedlings")
        await rig.feed.sending?.value
        let followed = try #require(rig.feed.list?.agents.first)
        #expect(followed.run?.id == "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000006" && followed.isWorking)
        #expect(followed.run?.prURL == fern.run?.prURL && followed.run?.branch == fern.run?.branch, "the agent's branch and PR stay")
        #expect(heard == 1)
        #expect(!rig.feed.followUp(followed, "And the herbs"), "a second follow-up waits on the run")
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.release()
        await rig.feed.reading?.value
        observation.cancel()
    }

    @Test func aFollowUpSendsOnlyThePrompt() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        rig.feed.followUp(fern, "Add the tomato seedlings")
        await rig.feed.sending?.value
        let request = try #require(await rig.api.requests.first { $0.httpMethod == "POST" })
        #expect(request.url?.absoluteString == "https://api.cursor.com/v1/agents/\(GrokAgentTests.fern)/runs")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(body(request) == ["prompt": ["text": "Add the tomato seedlings"]] as NSDictionary)
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 2, "a send reads the list again")
    }

    @Test func blankTextSendsNothing() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        let dory = try #require(rig.feed.list?.agents[1])
        let before = await rig.api.requests.count
        for text in ["", " ", "\n", " \t\n "] {
            rig.feed.start(text)
            rig.feed.followUp(fern, text)
        }
        #expect(!rig.feed.followUp(dory, "Stop and summarize"))
        #expect(!rig.feed.start(" ") && !rig.feed.followUp(fern, "\n"))
        #expect(rig.feed.sending == nil)
        #expect(await rig.api.requests.count == before, "blank text, and a follow-up to a working agent, send nothing")
    }

    @Test func runsEndedBeforeTheFirstReadAreSeen() async throws {
        let rig = try rig()
        await read(rig.feed)
        let agents = try #require(rig.feed.list?.agents)
        #expect(agents.map(rig.feed.state(of:)) == [.done(seen: true), .working, .error(seen: true), .idle])
        let next = "run-4a1f2c3d-5e6f-4a7b-8c9d-000000000007"
        await rig.api.set(page: try edited("agents-1", "\"latestRunId\": \"\(Self.cloudRun)\"", "\"latestRunId\": \"\(next)\""))
        await rig.api.set(run: try edited("run-fern", Self.fernRun, next), id: next)
        await rig.api.set(run: try edited("run-dory", "RUNNING", "FINISHED"), id: Self.doryRun)
        await read(rig.feed)
        let later = try #require(rig.feed.list?.agents)
        #expect(later.map(rig.feed.state(of:)) == [.done(seen: true), .done(seen: false), .done(seen: false), .idle],
            "a run that ends after the first read needs the owner")
    }

    @Test func aSavedListOrASeenRunTurnsOffTheFirstLaunchsSeeing() async throws {
        let support = try GrokTestBots.folder()
        await read(try rig(support: support).feed)
        let api = try FakeGrokAPI()
        await api.set(run: try edited("run-dory", "RUNNING", "FINISHED"), id: Self.doryRun)
        let reopened = try rig(support: support, api: api)
        await read(reopened.feed)
        let agents = try #require(reopened.feed.list?.agents)
        #expect(reopened.feed.state(of: agents[1]) == .done(seen: false), "a run that finished after the save needs the owner")
        #expect(!reopened.seen.isSeen(Self.fernRun) && !reopened.seen.isSeen(Self.doryRun))

        let used = try rig(seenBefore: ["run-elsewhere"])
        await read(used.feed)
        #expect(!used.seen.isSeen(Self.fernRun) && !used.seen.isSeen(Self.cloudRun))
    }

    @Test func eachFailureHasItsWord() {
        #expect(GrokFailure.noKey.word == "No key in the Keychain")
        #expect(GrokFailure.refused.word == "Key refused")
        #expect(GrokFailure.offline.word == "Offline")
        #expect(GrokFailure.failed(409).word == "Not sent")
        #expect(GrokFailure.failed(0).word == "Not sent")
    }

    @Test func aFailedSendSaysWhyToItsSenderAndNotToTheReads() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        let before = rig.feed.list
        var results: [Result<GrokAgent?, GrokFailure>] = []
        await rig.api.set(answer: .status(401))
        #expect(rig.feed.start("Find a picnic spot") { results.append($0) })
        await rig.feed.sending?.value
        await rig.api.set(answer: .status(409))
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings") { results.append($0) })
        await rig.feed.sending?.value
        #expect(results == [.failure(.refused), .failure(.failed(409))])
        #expect(rig.feed.failure == nil, "the sidebar's failure belongs to the reads")
        #expect(rig.feed.list == before && rig.feed.reading == nil, "and a failed send reads nothing again")
    }

    /// A follow-up lost to the network or a server error may still have landed and billed, so no second one goes until a
    /// read shows whether the agent began a newer run after it.
    @Test func anUnsureFollowUpWaitsOnAReadAndANewerRunCountsAsSent() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        var found: [(String, String)] = []
        rig.feed.onFoundSent = { found.append(($0, $1)) }
        await rig.api.set(sends: .offline)
        try await rig.api.set(fernRun: "run-landed", created: Self.readAt.addingTimeInterval(2))
        await rig.api.hold()
        var results: [Result<GrokAgent?, GrokFailure>] = []
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings") { results.append($0) })
        await rig.feed.sending?.value
        #expect(results == [.failure(.offline)])
        #expect(!rig.feed.followUp(fern, "Add the tomato seedlings"), "no second send until a read says")
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.release()
        await rig.feed.reading?.value
        #expect(found.map(\.0) == [GrokAgentTests.fern] && found.map(\.1) == ["Add the tomato seedlings"])
        #expect(rig.feed.list?.agents.first?.run?.id == "run-landed" && rig.feed.list?.agents.first?.isWorking == true)
        #expect(await rig.api.posts == 1 && results.count == 1)
    }

    /// The API may list a send it took a moment after the timeout, so a read begun at once that finds no newer run keeps
    /// the hold, and only one begun a clock's slack after the send lets the follow-up go again.
    @Test func aReadBegunAtOnceAfterATimeoutKeepsTheHold() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        await rig.api.set(sends: .offline)
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings"))
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        #expect(rig.feed.failure == nil && rig.feed.list?.agents.first?.run?.id == fern.run?.id, "the read found no newer run")
        #expect(!rig.feed.followUp(fern, "Add the tomato seedlings"), "and still holds")
        rig.clock.advance(by: GrokFeed.clockSlack - 1)
        await read(rig.feed)
        #expect(!rig.feed.followUp(fern, "Add the tomato seedlings"), "a second short of the slack")
        rig.clock.advance(by: 1)
        await read(rig.feed)
        await rig.api.set(sends: nil)
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings"))
        await rig.feed.sending?.value
        #expect(await rig.api.posts == 2)
    }

    @Test func anUnsureFollowUpThatNeverLandedMayGoAgain() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        var found = 0
        rig.feed.onFoundSent = { _, _ in found += 1 }
        await rig.api.set(sends: .status(503))
        await rig.api.hold()
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings"))
        await rig.feed.sending?.value
        #expect(!rig.feed.followUp(fern, "Add the tomato seedlings"), "a server error may have landed")
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.release()
        await rig.feed.reading?.value
        #expect(!rig.feed.followUp(fern, "Add the tomato seedlings"), "a read begun at once cannot say")
        rig.clock.advance(by: GrokFeed.clockSlack)
        await read(rig.feed)
        #expect(found == 0, "the same latest run: it never landed")
        await rig.api.set(sends: nil)
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings"))
        await rig.feed.sending?.value
        #expect(await rig.api.posts == 2)
    }

    @Test func aFailedReadSettlesNothingAndAnOlderRunIsSomeoneElses() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        var found = 0
        rig.feed.onFoundSent = { _, _ in found += 1 }
        await rig.api.set(answer: .offline)
        #expect(rig.feed.followUp(fern, "Add the tomato seedlings"))
        await rig.feed.sending?.value
        await rig.feed.reading?.value
        #expect(rig.feed.failure == .offline && !rig.feed.followUp(fern, "Add the tomato seedlings"), "a failed read settles nothing")
        await rig.api.set(answer: nil)
        try await rig.api.set(fernRun: "run-elsewhere", created: Self.readAt.addingTimeInterval(-600), status: "FINISHED")
        rig.clock.advance(by: GrokFeed.clockSlack)
        await read(rig.feed)
        #expect(rig.feed.list?.agents.first?.run?.id == "run-elsewhere" && found == 0, "begun before the send, so not the send's")
        let now = try #require(rig.feed.list?.agents.first)
        #expect(rig.feed.followUp(now, "Add the tomato seedlings"))
        await rig.feed.sending?.value
        #expect(await rig.api.posts == 2)
    }

    @Test func aSendTheAPITurnedAwayHoldsNothing() async throws {
        for answer in [GrokTransportResult.status(422), .status(401), .status(429)] {
            let rig = try rig()
            await read(rig.feed)
            let fern = try #require(rig.feed.list?.agents.first)
            await rig.api.set(sends: answer)
            #expect(rig.feed.followUp(fern, "Add the tomato seedlings"))
            await rig.feed.sending?.value
            #expect(rig.feed.followUp(fern, "Add the tomato seedlings"), "a refusal is sure: it did not land")
            await rig.feed.sending?.value
            #expect(await rig.api.posts == 2)
        }
    }

    @Test func aSentStartHandsBackItsAgentAndAFollowUpNone() async throws {
        let rig = try rig()
        await read(rig.feed)
        let fern = try #require(rig.feed.list?.agents.first)
        var results: [Result<GrokAgent?, GrokFailure>] = []
        rig.feed.start("Find a picnic spot") { results.append($0) }
        await rig.feed.sending?.value
        #expect(rig.feed.list?.agents.first.map { results == [.success($0)] } == true, "the start's agent is already listed")
        await rig.feed.reading?.value
        rig.feed.followUp(fern, "Add the tomato seedlings") { results.append($0) }
        await rig.feed.sending?.value
        #expect(results.last == .success(nil))
        await rig.feed.reading?.value
    }

    @Test func theSavedListOpensANewFeed() async throws {
        let support = try GrokTestBots.folder()
        let first = try rig(support: support)
        await read(first.feed)
        #expect(FileManager.default.fileExists(atPath: support.appending(path: "grok.json").path))
        let saved = String(decoding: try Data(contentsOf: support.appending(path: "grok.json")), as: UTF8.self)
        #expect(!saved.contains("test-key"), "the key is never saved")
        let mode = try FileManager.default.attributesOfItem(atPath: support.appending(path: "grok.json").path)[.posixPermissions]
        #expect(mode as? Int == 0o600, "replies are the owner's alone, as state.json is")
        let api = try FakeGrokAPI()
        let second = try rig(support: support, api: api)
        #expect(second.feed.list == first.feed.list)
        #expect(await api.requests.isEmpty)
        await read(second.feed)
        #expect(await api.runReads == [Self.doryRun], "a reloaded list reads only the working run")
    }

    @Test func aSavedListsStrangeLinksReadAsNone() throws {
        let support = try GrokTestBots.folder()
        let date = Date(timeIntervalSince1970: 1_797_400_000)
        let run = GrokRun(
            id: "run-1", status: "FINISHED", createdAt: date, updatedAt: date, result: nil,
            prURL: URL(string: "file:///Applications/Calculator.app"), branch: "main")
        let agent = GrokAgent(
            id: "bc-1", name: "Fern_Water", url: URL(string: "javascript:alert(1)"), repository: nil, createdAt: date,
            updatedAt: date, latestRunID: run.id, run: run)
        try JSONEncoder().encode(GrokList(agents: [agent], read: date)).write(to: support.appending(path: "grok.json"))
        let feed = try rig(support: support).feed
        let kept = try #require(feed.list?.agents.first)
        #expect(kept.url == nil && kept.run?.prURL == nil, "grok.json is anyone's to write, so its links are checked again")
        #expect(kept.run?.branch == "main" && kept.name == "Fern_Water")
    }

    @Test func aNewerReadWinsOverAnOlderOneStillInFlight() async throws {
        let rig = try rig()
        await rig.api.hold()
        rig.feed.refreshNow()
        let older = rig.feed.reading
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.set(page: try GrokAgentTests.fixture("agents-2"))
        await read(rig.feed)
        #expect(rig.feed.list?.agents.map(\.id) == [GrokAgentTests.bare])
        await rig.api.release()
        await older?.value
        #expect(rig.feed.list?.agents.map(\.id) == [GrokAgentTests.bare], "the older list never lands")
        #expect(rig.feed.reading == nil)
    }

    @Test func anOlderFailureNeverLandsOverANewerList() async throws {
        let rig = try rig()
        await rig.api.hold()
        await rig.api.set(answer: .offline)
        rig.feed.refreshNow()
        let older = rig.feed.reading
        while await rig.api.heldCount == 0 { await Task.yield() }
        await rig.api.set(answer: nil)
        await read(rig.feed)
        await rig.api.release()
        await older?.value
        #expect(rig.feed.failure == nil && rig.feed.list?.agents.count == 4)
    }

    @Test func itReadsEveryFifteenSecondsShownAndEveryTwoMinutesHidden() async throws {
        let rig = try rig()
        #expect(rig.clock.pending == 0, "nothing reads before the room is placed")
        rig.feed.hidden()
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 1, "the first placement reads at once")
        #expect(rig.clock.nextDelay == 120)
        rig.clock.advance(by: 119)
        #expect(rig.feed.reading == nil)
        rig.clock.advance(by: 1)
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 2)

        rig.feed.shown()
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 3, "showing the room reads at once")
        #expect(rig.clock.nextDelay == 15 && rig.clock.pending == 1)
        rig.clock.advance(by: 15)
        await rig.feed.reading?.value
        #expect(await rig.api.firstPages == 4)

        rig.feed.hidden()
        #expect(rig.feed.reading == nil, "leaving reads nothing")
        #expect(rig.clock.nextDelay == 120 && rig.clock.pending == 1)
        #expect(await rig.api.firstPages == 4)
    }

    @Test func aWakeDuringAReadStartsNoSecond() async throws {
        let rig = try rig()
        rig.feed.shown()
        await rig.feed.reading?.value
        await rig.api.hold()
        rig.clock.advance(by: 15)
        let held = rig.feed.reading
        while await rig.api.heldCount == 0 { await Task.yield() }
        rig.clock.advance(by: 15)
        #expect(rig.feed.reading == held)
        await rig.api.release()
        await held?.value
        #expect(await rig.api.firstPages == 2)
        #expect(rig.clock.pending == 1)
    }

    @Test func observersHearEachLandedRead() async throws {
        let rig = try rig()
        var heard = 0
        let observation = rig.feed.observe { heard += 1 }
        await read(rig.feed)
        await rig.api.set(answer: .offline)
        await read(rig.feed)
        #expect(heard == 2)
        observation.cancel()
    }
}
