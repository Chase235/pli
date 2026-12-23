import Foundation

/// What `pli open`, `pli favorite`, `pli room` and `pli grok bot` ask the running app. The object of the distributed notification is this
/// value as JSON, since a distributed notification carries only a string across processes.
public struct AppRequest: Codable, Hashable, Sendable {
    public static let name = Notification.Name("com.chasegobble.pli.request")
    public static let maxBytes = 64 << 10

    public enum Verb: Codable, Hashable, Sendable {
        case open(folder: String, claude: Bool, room: Int?)
        case favorite(folders: [String], remove: Bool)
        case renameRoom(number: Int, name: String)
        /// Adds the bot to `grok-bots.json`, or replaces the one of its name. A nil mark keeps the one it had.
        case grokBot(name: String, role: String, mark: String?)
        case grokBots
    }

    public var id: UUID
    public var verb: Verb

    public init(id: UUID = UUID(), verb: Verb) {
        self.id = id
        self.verb = verb
    }

    public func encoded() -> String { encodedJSON(self) }

    public init?(json: String) {
        guard let value = decodedJSON(Self.self, json) else { return nil }
        self = value
    }
}

/// The app's answer to one `AppRequest`, matched by `id`, as JSON in the object of its distributed notification.
public struct AppAnswer: Codable, Hashable, Sendable {
    public static let name = Notification.Name("com.chasegobble.pli.answer")

    public var id: UUID
    public var ok: Bool
    public var line: String

    public init(id: UUID, ok: Bool, line: String) {
        self.id = id
        self.ok = ok
        self.line = line
    }

    public func encoded() -> String { encodedJSON(self) }

    public init?(json: String) {
        guard let value = decodedJSON(Self.self, json) else { return nil }
        self = value
    }
}

private func encodedJSON(_ value: some Encodable) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
}

private func decodedJSON<Value: Decodable>(_ type: Value.Type, _ json: String) -> Value? {
    guard json.utf8.count <= AppRequest.maxBytes else { return nil }
    return try? JSONDecoder().decode(type, from: Data(json.utf8))
}
