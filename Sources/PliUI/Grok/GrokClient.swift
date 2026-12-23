import Foundation

/// What one request came back with: a 2xx body, any other status with the body that says why, or no answer at all.
enum GrokTransportResult: Sendable {
    case ok(Data)
    case status(Int, body: Data = Data())
    case offline
}

/// Sends one request, so a test can answer from fixtures in place of the network.
typealias GrokTransport = @Sendable (URLRequest) async -> GrokTransportResult

enum GrokFailure: Error, Equatable {
    case noKey
    /// A 401 or 403: the key is there and the API turned it away.
    case refused
    case offline
    /// Any other status, or 0 for an answer pli could not read.
    case failed(Int)
    case badID

    var word: String {
        switch self {
        case .noKey: "No key in the Keychain"
        case .refused: "Key refused"
        case .offline: "Offline"
        case .failed, .badID: "Not sent"
        }
    }

    /// Whether a send that failed this way may still have reached the API and billed.
    var mayHaveSent: Bool {
        switch self {
        case .offline: true
        case .failed(let status): status == 0 || status >= 500
        case .noKey, .refused, .badID: false
        }
    }
}

/// Grok Build's Cloud Agents API. The key is asked for on every call, or once for a whole poll through `holdingKey()`, so
/// a key put in the Keychain later needs no relaunch, and it goes only into the Authorization header.
struct GrokClient: Sendable {
    static let base = URL(string: "https://api.cursor.com")!
    /// More pages than anyone keeps agents for, so a cursor that never ends cannot hold a read open.
    static let pages = 20

    private let key: @Sendable () -> String?
    private let transport: GrokTransport

    init(key: @escaping @Sendable () -> String?, transport: @escaping GrokTransport) {
        self.key = key
        self.transport = transport
    }

    /// This client with the key read once, now, for every request it sends: a poll spawns one `security` however many
    /// requests it makes.
    func holdingKey() -> GrokClient {
        let key = currentKey()
        return GrokClient(key: { key }, transport: transport)
    }

    /// Every agent, newest first, without runs. Archived ones come only when asked for.
    func agents(archived: Bool = false) async -> Result<[GrokAgent], GrokFailure> {
        await pages("v1/agents", query: [URLQueryItem(name: "includeArchived", value: String(archived))], read: { try GrokAgent.page($0) })
    }

    func run(agent: String, run: String) async -> Result<GrokRun, GrokFailure> {
        guard Self.isAgentID(agent), Self.isRunID(run) else { return .failure(.badID) }
        guard let key = currentKey() else { return .failure(.noKey) }
        return await send(request("v1/agents/\(agent)/runs/\(run)"), key: key, read: GrokRun.decode)
    }

    /// The agent's runs, newest first, as far back as the first page that reaches before `since`.
    func runs(agent: String, since: Date) async -> Result<[GrokRun], GrokFailure> {
        guard Self.isAgentID(agent) else { return .failure(.badID) }
        return await pages("v1/agents/\(agent)/runs", read: { try GrokRun.page($0) }) { page in page.last.map { $0.createdAt < since } ?? true }
    }

    /// The agent's token use and raw cost, run by run. Early access: an account without it is refused.
    func usage(agent: String) async -> Result<[GrokUsage.Run], GrokFailure> {
        guard Self.isAgentID(agent) else { return .failure(.badID) }
        guard let key = currentKey() else { return .failure(.noKey) }
        return await send(request("v1/agents/\(agent)/usage"), key: key, read: GrokUsage.runs)
    }

    /// The API's id forms, `bc-` for an agent and `run-` for a run, then letters, digits and hyphens. An id from a saved
    /// list or a reply goes into a path only in that form, so no `/`, `?` or `%` in one can steer a request.
    static func isAgentID(_ id: String) -> Bool { isID(id, prefix: "bc-") }
    static func isRunID(_ id: String) -> Bool { isID(id, prefix: "run-") }

    private static func isID(_ id: String, prefix: String) -> Bool {
        id.count > prefix.count && id.hasPrefix(prefix) && id.unicodeScalars.allSatisfy(idCharacters.contains)
    }

    private static let idCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")

    /// A new agent id in the API's `bc-<uuid>` form, for a draft to keep through its retries.
    static func newAgentID() -> String {
        "bc-" + UUID().uuidString.lowercased()
    }

    /// Starts an agent with no repo and no PR under `id`. The owner's own text is their yes to the run it bills. A retry
    /// under the same id that the API already took answers 409 `agent_id_conflict` and starts nothing, so it counts as
    /// sent, with no agent to hand back.
    func start(_ text: String, id: String) async -> Result<GrokAgent?, GrokFailure> {
        guard let key = currentKey() else { return .failure(.noKey) }
        let body = StartBody(prompt: Prompt(text: text), agentId: id, autoCreatePR: false)
        return await post(request("v1/agents", body: body), key: key, taken: "agent_id_conflict", read: GrokAgent.created)
    }

    /// Sends `text` as the agent's next run and hands back the run it began, nil when the answer did not read.
    func followUp(agent: String, text: String) async -> Result<GrokRun?, GrokFailure> {
        guard Self.isAgentID(agent) else { return .failure(.badID) }
        guard let key = currentKey() else { return .failure(.noKey) }
        let body = FollowUpBody(prompt: Prompt(text: text))
        return await post(request("v1/agents/\(agent)/runs", body: body), key: key, read: GrokRun.created)
    }

    /// Reads page after page until one has no cursor, `done` says the last page was enough, or `pages` run out.
    private func pages<Item>(
        _ path: String, query: [URLQueryItem] = [], read: (Data) throws -> ([Item], String?), done: ([Item]) -> Bool = { _ in false }
    ) async -> Result<[Item], GrokFailure> {
        guard let key = currentKey() else { return .failure(.noKey) }
        var items: [Item] = []
        var cursor: String?
        for _ in 0..<Self.pages {
            var asked = [URLQueryItem(name: "limit", value: "100")] + query
            if let cursor { asked.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page: ([Item], String?)
            switch await send(request(path, query: asked), key: key, read: read) {
            case .success(let read): page = read
            case .failure(let failure): return .failure(failure)
            }
            items += page.0
            guard let next = page.1, !done(page.0) else { break }
            cursor = next
        }
        return .success(items)
    }

    private func currentKey() -> String? {
        guard let key = key(), !key.isEmpty else { return nil }
        return key
    }

    private func request(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var url = Self.base.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "GET"
        return request
    }

    private func request(_ path: String, body: some Encodable) -> URLRequest {
        var request = request(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? Self.encoder.encode(body)
        return request
    }

    private func send<Value>(
        _ request: URLRequest, key: String, read: (Data) throws -> Value
    ) async -> Result<Value, GrokFailure> {
        let answer = await answer(request, key: key)
        guard case .ok(let data) = answer else { return .failure(Self.failure(answer)) }
        guard let value = try? read(data) else { return .failure(.failed(0)) }
        return .success(value)
    }

    /// A send the API took counts as sent even when its answer will not read, so the field never offers it twice. So
    /// does the conflict `taken` names, which says an earlier try already landed.
    private func post<Value>(
        _ request: URLRequest, key: String, taken: String? = nil, read: (Data) throws -> Value
    ) async -> Result<Value?, GrokFailure> {
        let answer = await answer(request, key: key)
        switch answer {
        case .ok(let data): return .success(try? read(data))
        case .status(409, let body) where taken != nil && Self.code(body) == taken: return .success(nil)
        default: return .failure(Self.failure(answer))
        }
    }

    private func answer(_ request: URLRequest, key: String) async -> GrokTransportResult {
        var request = request
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return await transport(request)
    }

    private static func failure(_ answer: GrokTransportResult) -> GrokFailure {
        switch answer {
        case .ok: .failed(0)
        case .status(401, _), .status(403, _): .refused
        case .status(let status, _): .failed(status)
        case .offline: .offline
        }
    }

    /// The code of the API's error body, nil for a body without one.
    private static func code(_ body: Data) -> String? {
        try? JSONDecoder().decode(ErrorBody.self, from: body).error.code
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
    }

    private struct Prompt: Encodable { let text: String }

    private struct StartBody: Encodable {
        let prompt: Prompt
        let agentId: String
        let autoCreatePR: Bool
    }

    private struct FollowUpBody: Encodable { let prompt: Prompt }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}

extension GrokClient {
    /// The login Keychain item `pli grok key` writes.
    static let service = "pli-grok-build-api-key"
    static let account = "pli"
    static let keychainArguments = ["find-generic-password", "-a", account, "-s", service, "-w"]

    /// The key, read through `security`, which hands it back on its output, so it never enters an argument, a log or a
    /// file.
    static func keychain(executable: URL = KeychainItem.security) -> String? {
        KeychainItem.read(executable: executable, arguments: keychainArguments)
    }

    /// An ephemeral session keeps no cache, cookie or credential on disk, so the key is written nowhere and a reply only
    /// to grok.json, at 0600. Any error without a status is the network's, and reads as offline.
    static let network: GrokTransport = { request in
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (200..<300).contains(status) ? .ok(data) : .status(status, body: data)
        } catch {
            return .offline
        }
    }

    private static let session = URLSession(configuration: .ephemeral)
}
