import Foundation
import PliProtocol

/// Holds the Grok Build agents and their latest runs. It reads every 15 seconds while the room shows and every 2
/// minutes while it does not, so a finished agent reaches the plate from another room. A failed read keeps the last
/// list and says why in `failure`. The list is kept on disk, so a launch opens with it before any read.
@MainActor
final class GrokFeed {
    typealias Timer = LiftTracker.Timer

    static let shownPeriod: TimeInterval = 15
    static let hiddenPeriod: TimeInterval = 120
    /// The most run reads in flight at once, so a long list never fires its reads all together.
    nonisolated static let runReads = 4
    /// With no list before it, a read leaves the runs of agents quiet this long unread until they change, so a first
    /// launch over a long history asks for a handful of runs, not every one.
    nonisolated static let quietAge: TimeInterval = 24 * 60 * 60
    /// How long a started agent waits on screen for a read to list it.
    static let startWait: TimeInterval = 120
    /// How far the API's clock and the Mac's may differ, and how late the API may list a send it took: a run begun this
    /// long before a send may be the send's, and only a read begun this long after it says it never landed.
    static let clockSlack: TimeInterval = 60

    private(set) var list: GrokList?
    private(set) var failure: GrokFailure?
    let seen: GrokSeen
    private(set) var isShown = false
    /// The newest read in flight, which a test awaits.
    private(set) var reading: Task<Void, Never>?
    /// The last start or follow-up, which a test awaits.
    private(set) var sending: Task<Void, Never>?

    /// The room's one client, which the dials read through as well.
    let client: GrokClient
    private let file: URL
    private let clock: Timer
    private let now: () -> Date
    private let changes = Observers<Void>()
    /// Counts reads begun, so an answer that lands after a newer read has begun is dropped.
    private var generation = 0
    private var cancelWake: (@MainActor () -> Void)?
    /// No saved list and nothing ever opened: the room's first read, whose ended runs the owner has had no way to see.
    private var firstLaunch: Bool
    /// The agents starts made that no read has listed yet, newest last, each with when it began. The list can lag a
    /// start, and a read without one would take its page from under the owner.
    private var starting: [(agent: GrokAgent, at: Date)] = []
    /// Follow-ups whose send may have landed though it failed, by agent: the latest run the agent had, when the send went,
    /// and its text. No follow-up goes to that agent until a read says whether a newer run began.
    private var unsure: [String: (run: String?, at: Date, text: String)] = [:]
    var onFoundSent: @MainActor (_ agent: String, _ text: String) -> Void = { _, _ in }

    init(
        client: GrokClient, support: URL, seen: GrokSeen, clock: @escaping Timer = LiftTracker.dispatchTimer,
        now: @escaping () -> Date = Date.init
    ) {
        self.client = client
        file = support.appending(path: "grok.json")
        self.seen = seen
        self.clock = clock
        self.now = now
        if let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(GrokList.self, from: data) {
            list = kept.checked
        }
        firstLaunch = list == nil && seen.isEmpty
    }

    func observe(_ handler: @escaping @MainActor () -> Void) -> Observation {
        changes.add { _ in handler() }
    }

    func state(of agent: GrokAgent) -> AgentState {
        agent.state(seen: agent.run.map { seen.isSeen($0.id) } ?? false)
    }

    /// The room came on screen: read now, then every 15 seconds.
    func shown() {
        guard !isShown else { return }
        isShown = true
        poll()
    }

    /// The room is out of sight: read every 2 minutes. The first call, made when the room is placed at launch, reads
    /// at once.
    func hidden() {
        isShown = false
        if polling { schedule() } else { poll() }
    }

    /// Cmd-R. It reads even over a read in flight, whose answer then never lands.
    func refreshNow() {
        read()
        if polling { schedule() }
    }

    /// What a send came back with: the agent a start made, nil for a follow-up or a send whose answer did not read, or
    /// why nothing was sent.
    typealias Sent = @MainActor (Result<GrokAgent?, GrokFailure>) -> Void

    /// Starts a cloud agent on `text` under `id` and returns whether it sent. Blank text sends nothing.
    @discardableResult
    func start(_ text: String, id: String = GrokClient.newAgentID(), then done: @escaping Sent = { _ in }) -> Bool {
        guard let text = Self.prompt(text) else { return false }
        let client = client
        sending = Task { [weak self] in
            let result = await client.start(text, id: id)
            self?.sent(result, then: done)
        }
        return true
    }

    /// Sends `text` as the agent's next run and returns whether it sent. Blank text, an agent still working, or one whose
    /// last follow-up may have landed sends nothing.
    @discardableResult
    func followUp(_ agent: GrokAgent, _ text: String, then done: @escaping Sent = { _ in }) -> Bool {
        guard let text = Self.prompt(text) else { return false }
        let current = list?.agents.first { $0.id == agent.id } ?? agent
        guard !current.isWorking, unsure[agent.id] == nil else { return false }
        let client = client, before = current.latestRunID ?? current.run?.id, at = now()
        sending = Task { [weak self] in
            let result = await client.followUp(agent: agent.id, text: text)
            if case .success(let run?) = result { self?.begun(run, on: agent.id) }
            let maybe = if case .failure(let failure) = result { failure.mayHaveSent } else { false }
            if maybe { self?.unsure[agent.id] = (before, at, text) }
            self?.sent(result.map { _ in nil }, then: done)
            if maybe { self?.refreshNow() }
        }
        return true
    }

    private var polling: Bool { cancelWake != nil }

    /// A wake that finds a read in flight leaves it be, so a slow network still lands its reads.
    private func poll() {
        if reading == nil { read() }
        schedule()
    }

    private func schedule() {
        cancelWake?()
        cancelWake = clock(isShown ? Self.shownPeriod : Self.hiddenPeriod) { [weak self] in
            self?.cancelWake = nil
            self?.poll()
        }
    }

    private func read() {
        generation += 1
        let mine = generation, client = client, previous = list?.agents, now = now()
        reading = Task { [weak self] in
            let result = await Self.fetch(client, after: previous, now: now)
            self?.finish(result, generation: mine, began: now)
        }
    }

    private func finish(_ result: Result<[GrokAgent], GrokFailure>, generation mine: Int, began: Date) {
        guard mine == generation else { return }
        reading = nil
        switch result {
        case .success(let listed):
            let now = now()
            starting.removeAll { entry in
                listed.contains { $0.id == entry.agent.id } || now.timeIntervalSince(entry.at) >= Self.startWait
            }
            let agents = starting.reversed().map(\.agent) + listed
            if firstLaunch {
                firstLaunch = false
                // Every run that ended before pli first looked would otherwise ring at once.
                seen.see(agents.compactMap(\.run).filter(\.hasEnded).map(\.id))
            }
            let fresh = GrokList(agents: agents, read: now)
            list = fresh
            failure = nil
            save(fresh)
            settle(agents, readBegan: began)
        case .failure(let failed):
            failure = failed
        }
        changes.notify(())
    }

    /// A newer run begun after an unsure follow-up went is the send's, so any read can count it as sent; one listed but not
    /// yet read waits for its read. Otherwise the send never landed, which only a read begun a slack after it can say.
    private func settle(_ agents: [GrokAgent], readBegan began: Date) {
        for (id, attempt) in unsure {
            if let agent = agents.first(where: { $0.id == id }), let latest = agent.latestRunID, latest != attempt.run {
                guard let run = agent.run, run.id == latest else { continue }
                if run.createdAt >= attempt.at.addingTimeInterval(-Self.clockSlack) {
                    unsure[id] = nil
                    onFoundSent(id, attempt.text)
                    continue
                }
            }
            if began >= attempt.at.addingTimeInterval(Self.clockSlack) { unsure[id] = nil }
        }
    }

    /// A started agent shows at once with its first run, and either send then reads the list, which carries the new run.
    /// A failed send is its sender's to say: `failure` speaks for the reads, which the sidebar shows.
    private func sent(_ result: Result<GrokAgent?, GrokFailure>, then done: Sent) {
        if case .success(let started?) = result {
            var fresh = list ?? GrokList(agents: [], read: now())
            fresh.agents.removeAll { $0.id == started.id }
            fresh.agents.insert(started, at: 0)
            list = fresh
            starting.append((started, now()))
            changes.notify(())
        }
        done(result)
        if case .success = result { refreshNow() }
    }

    /// A follow-up's run is the agent's latest from the moment the API takes it, so the field closes and the row reads
    /// working before a read says so. The agent's branch and PR stay with it until the run's own read.
    private func begun(_ run: GrokRun, on id: String) {
        guard var fresh = list, let index = fresh.agents.firstIndex(where: { $0.id == id }) else { return }
        let last = fresh.agents[index].run
        fresh.agents[index].run = GrokRun(
            id: run.id, status: run.status, createdAt: run.createdAt, updatedAt: run.updatedAt, result: run.result,
            prURL: run.prURL ?? last?.prURL, branch: run.branch ?? last?.branch, repository: run.repository ?? last?.repository)
        list = fresh
        changes.notify(())
    }

    private func save(_ list: GrokList) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        // The replies are the owner's alone, as state.json is.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
    }

    private static func prompt(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// One run to read: the agent's place in the list, its id and the run's.
    private typealias RunRead = (index: Int, agent: String, run: String)

    /// The list, then the run of every agent that may have moved, `runReads` at a time, all on one read of the key. A
    /// run that fails to read keeps the last one.
    nonisolated private static func fetch(
        _ client: GrokClient, after previous: [GrokAgent]?, now: Date
    ) async -> Result<[GrokAgent], GrokFailure> {
        let client = client.holdingKey()
        let listed: [GrokAgent]
        switch await client.agents() {
        case .success(let agents): listed = agents
        case .failure(let failed): return .failure(failed)
        }
        let kept = Dictionary((previous ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var agents = listed
        var reads: [RunRead] = []
        for (index, agent) in listed.enumerated() {
            guard let runID = agent.latestRunID else { continue }
            let old = kept[agent.id]
            agents[index].run = old?.run
            if mayHaveMoved(agent, run: runID, old: old, hadList: previous != nil, now: now) { reads.append((index, agent.id, runID)) }
        }
        await withTaskGroup(of: (Int, GrokRun?).self) { group in
            var waiting = reads.makeIterator()
            for _ in 0..<runReads {
                guard let read = waiting.next() else { break }
                group.addTask { await Self.run(read, client) }
            }
            for await (index, run) in group {
                if let run { agents[index].run = run }
                if let read = waiting.next() { group.addTask { await Self.run(read, client) } }
            }
        }
        return .success(agents)
    }

    /// One new or changed since the last read, one on a new run, or one whose run was still working. An agent quiet for
    /// a day with no run read stays unread until it changes: one the first read found with no list before it, or one
    /// left so since.
    nonisolated private static func mayHaveMoved(
        _ agent: GrokAgent, run runID: String, old: GrokAgent?, hadList: Bool, now: Date
    ) -> Bool {
        let quiet = now.timeIntervalSince(agent.updatedAt) > quietAge
        guard let old else { return hadList || !quiet }
        guard old.updatedAt == agent.updatedAt else { return true }
        guard let run = old.run else { return !quiet }
        return run.id != runID || run.isActive
    }

    nonisolated private static func run(_ read: RunRead, _ client: GrokClient) async -> (Int, GrokRun?) {
        guard case .success(let run) = await client.run(agent: read.agent, run: read.run) else { return (read.index, nil) }
        return (read.index, run)
    }
}
