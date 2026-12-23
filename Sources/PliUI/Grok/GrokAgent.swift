import Foundation
import PliProtocol

/// An agent's latest run. `prURL`, `branch` and `repository` come from the first branch the agent pushed, which the API
/// reports per agent rather than per run.
struct GrokRun: Codable, Equatable {
    let id: String
    let status: String
    let createdAt: Date
    let updatedAt: Date
    /// The final reply, once the run has ended.
    let result: String?
    var prURL: URL?
    let branch: String?
    var repository: String? = nil

    static let active: Set<String> = ["CREATING", "RUNNING", "WAITING_FOR_BACKGROUND_WORK"]
    static let ended: Set<String> = ["FINISHED", "ERROR", "EXPIRED", "CANCELLED"]

    var isActive: Bool { Self.active.contains(status) }
    var hasEnded: Bool { Self.ended.contains(status) }
}

/// One Grok Build cloud agent from the list, with its latest run once that has been read.
struct GrokAgent: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    var url: URL?
    /// The first repo's name, nil for an agent with no repo.
    let repository: String?
    let createdAt: Date
    let updatedAt: Date
    let latestRunID: String?
    var run: GrokRun?

    /// The repo the row names: the list's, else the one the latest run pushed to, for a list read without `repos`.
    var repositoryName: String? { repository ?? run?.repository }
}

/// The agents of the last good read, newest first, and when it landed.
struct GrokList: Codable, Equatable {
    var agents: [GrokAgent]
    var read: Date

    /// The list with its links checked again, for one read back from grok.json, which any program running as the owner
    /// can write.
    var checked: GrokList {
        var list = self
        list.agents = agents.map { agent in
            var agent = agent
            agent.url = GrokLink.web(agent.url)
            let pr = GrokLink.pr(agent.run?.prURL)
            agent.run?.prURL = pr
            return agent
        }
        return list
    }
}

/// The two links an agent's page opens: Grok Build's site for the agent and GitHub for its PR. Any other link, from the
/// API or a saved list, reads as none, so its button never shows.
enum GrokLink {
    static func web(_ url: URL?) -> URL? { allowed(url, host: "cursor.com", subdomains: true) }
    static func pr(_ url: URL?) -> URL? { allowed(url, host: "github.com", subdomains: false) }

    private static func allowed(_ url: URL?, host: String, subdomains: Bool) -> URL? {
        guard let url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port == nil,
              let name = url.host(percentEncoded: true)?.lowercased(), name.unicodeScalars.allSatisfy(hostCharacters.contains)
        else { return nil }
        return name == host || subdomains && name.hasSuffix("." + host) ? url : nil
    }

    /// A percent escape in a host could decode to a `/` or `@` that moves the browser elsewhere, so a host holds no more.
    private static let hostCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
}

extension GrokAgent {
    /// The bot whose `<Bot>_` prefix the name carries, case ignored. Any other agent is the owner's and goes to Cloud.
    func bot(in bots: [GrokBot]) -> GrokBot? {
        bots.first { prefix(of: $0) != nil }
    }

    /// The name without its bot's prefix. A name that is only the prefix keeps it whole, so no row reads empty.
    func task(in bots: [GrokBot]) -> String {
        let whole = name.isEmpty ? id : name
        guard let bot = bot(in: bots), let prefix = prefix(of: bot) else { return whole }
        let task = name[prefix.upperBound...].trimmingCharacters(in: .whitespaces)
        return task.isEmpty ? whole : task
    }

    /// pli's own states, so the marks follow `Mark(state)` as a frame's do. `seen` says whether the owner has opened
    /// the run's reply.
    func state(seen: Bool) -> AgentState {
        guard let run else { return .idle }
        if run.isActive { return .working }
        switch run.status {
        case "FINISHED": return .done(seen: seen)
        case "ERROR", "EXPIRED": return .error(seen: seen)
        default: return .idle
        }
    }

    var isWorking: Bool { run?.isActive == true }

    private func prefix(of bot: GrokBot) -> Range<String.Index>? {
        name.range(of: bot.key + "_", options: [.caseInsensitive, .anchored])
    }
}

/// The finished runs whose replies the owner has opened, kept in the defaults so a ring once cleared stays cleared.
final class GrokSeen {
    static let key = "grokSeenRuns"

    private let defaults: UserDefaults
    private var runs: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        runs = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    var isEmpty: Bool { runs.isEmpty }

    func isSeen(_ run: String) -> Bool { runs.contains(run) }

    func see(_ run: String) {
        see(CollectionOfOne(run))
    }

    func see(_ ids: some Sequence<String>) {
        let before = runs.count
        runs.formUnion(ids)
        guard runs.count != before else { return }
        defaults.set(runs.sorted(), forKey: Self.key)
    }
}

// MARK: The API's shapes

extension GrokAgent {
    /// One page of `GET /v1/agents`: its agents, newest first, and the cursor of the page after it.
    static func page(_ data: Data) throws -> (agents: [GrokAgent], next: String?) {
        let page = try GrokWire.decoder.decode(GrokWire.Page.self, from: data)
        return (page.items.map(\.agent), page.nextCursor)
    }

    /// The agent `POST /v1/agents` made, with its first run.
    static func created(_ data: Data) throws -> GrokAgent {
        let created = try GrokWire.decoder.decode(GrokWire.Created.self, from: data)
        var agent = created.agent.agent
        agent.run = created.run.run
        return agent
    }
}

extension GrokRun {
    /// The run `GET /v1/agents/{id}/runs/{runId}` gives.
    static func decode(_ data: Data) throws -> GrokRun {
        try GrokWire.decoder.decode(GrokWire.Run.self, from: data).run
    }

    /// The run `POST /v1/agents/{id}/runs` began.
    static func created(_ data: Data) throws -> GrokRun {
        try GrokWire.decoder.decode(GrokWire.CreatedRun.self, from: data).run.run
    }

    /// One page of `GET /v1/agents/{id}/runs`: its runs, newest first, and the cursor of the page after it.
    static func page(_ data: Data) throws -> (runs: [GrokRun], next: String?) {
        let page = try GrokWire.decoder.decode(GrokWire.RunPage.self, from: data)
        return (page.items.map(\.run), page.nextCursor)
    }
}

/// The Cloud Agents API's own field names, kept apart from what pli saves so the saved list needs no API to read.
private enum GrokWire {
    struct Page: Decodable {
        let items: [Agent]
        let nextCursor: String?
    }

    struct RunPage: Decodable {
        let items: [Run]
        let nextCursor: String?
    }

    struct Created: Decodable {
        let agent: Agent
        let run: Run
    }

    struct CreatedRun: Decodable { let run: Run }

    struct Agent: Decodable {
        struct Repo: Decodable { let url: String }

        let id: String
        let name: String?
        let url: String?
        let createdAt: Date
        let updatedAt: Date
        let latestRunId: String?
        // The spec types list items as AgentSummary, without repos, but the live list carries them (read 2026-12-21).
        let repos: [Repo]?

        var agent: GrokAgent {
            GrokAgent(
                id: id, name: name ?? "", url: GrokLink.web(url.flatMap(URL.init(string:))), repository: repos?.first.flatMap { GrokWire.name($0.url) },
                createdAt: createdAt, updatedAt: updatedAt, latestRunID: latestRunId)
        }
    }

    struct Run: Decodable {
        struct Git: Decodable { let branches: [Branch] }
        struct Branch: Decodable {
            let repoUrl: String?
            let branch: String?
            let prUrl: String?
        }

        let id: String
        let status: String
        let createdAt: Date
        let updatedAt: Date
        let result: String?
        let git: Git?

        var run: GrokRun {
            let first = git?.branches.first
            return GrokRun(
                id: id, status: status, createdAt: createdAt, updatedAt: updatedAt, result: result,
                prURL: GrokLink.pr(first?.prUrl.flatMap(URL.init(string:))), branch: first?.branch, repository: first?.repoUrl.flatMap(GrokWire.name))
        }
    }

    /// A repo's name from its URL, with or without a scheme or a `.git` ending.
    static func name(_ url: String) -> String? {
        var last = URL(string: url)?.lastPathComponent ?? url
        if last.hasSuffix(".git") { last.removeLast(4) }
        return last.isEmpty || last == "/" ? nil : last
    }

    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let whole = Date.ISO8601FormatStyle()

    /// The API writes fractional seconds; a date without them still reads.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = (try? fractional.parse(text)) ?? (try? whole.parse(text)) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not an ISO 8601 date"))
        }
        return decoder
    }
}
