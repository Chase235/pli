import Foundation
import PliDesign
import PliProtocol

/// One Grok Bot. Its agents carry its name as a prefix, which is how an agent finds its bot.
struct GrokBot: Equatable {
    let key: String
    let name: String
    let role: String
    let mark: GrokMark

    init(name: String, role: String, mark: GrokMark) {
        key = name.lowercased()
        self.name = name
        self.role = role
        self.mark = mark
    }
}

/// The bots a person names for the Grok room, in Grok Bot's order, kept in pli's state folder. Grok Bot has no API that
/// lists its bots, so `pli grok bot` writes this file, one bot at a time.
enum GrokBotFile {
    static let name = "grok-bots.json"
    static let maxBytes = 64 * 1024
    static let maxBots = 32

    enum Refusal: Error, Equatable { case unread, full, unwritten }

    struct Entry: Codable, Equatable {
        var name: String
        var role: String
        var mark: String?
    }

    static func url(in support: URL) -> URL { support.appending(path: name) }

    /// None for a missing file, nil for one that does not read as a list of bots or runs past 64 KiB.
    static func entries(in support: URL) -> [Entry]? {
        guard let handle = try? FileHandle(forReadingFrom: url(in: support)) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes + 1) ?? Data(), data.count <= maxBytes else { return nil }
        return try? JSONDecoder().decode([Entry].self, from: data)
    }

    /// A malformed file lists no bots, so the room shows Cloud alone rather than a guess.
    static func bots(in support: URL) -> [GrokBot] { bots(from: entries(in: support) ?? []) }

    /// Entries with a name or role pli refuses drop out, and a name that comes twice keeps its first place. A bot that
    /// names no mark, or one pli does not draw, takes the marks no other bot names, in their order, and once those run
    /// out every mark again.
    static func bots(from entries: [Entry]) -> [GrokBot] {
        var keys: Set<String> = []
        let kept = entries.filter { entry in
            nameProblem(entry.name) == nil && roleProblem(entry.role) == nil && keys.insert(entry.name.lowercased()).inserted
        }.prefix(maxBots)
        let named = kept.map { $0.mark.flatMap(GrokMark.init(rawValue:)) }
        let free = GrokMark.allCases.filter { !named.contains($0) }
        let pool = free.isEmpty ? GrokMark.allCases : free
        var next = 0
        return zip(kept, named).map { entry, mark in
            let drawn = mark ?? pool[next % pool.count]
            if mark == nil { next += 1 }
            return GrokBot(name: entry.name, role: entry.role, mark: drawn)
        }
    }

    static func nameProblem(_ name: String) -> String? { GrokBotRules.nameProblem(name) }
    static func roleProblem(_ role: String) -> String? { GrokBotRules.roleProblem(role) }

    /// Puts `entry` in place of the bot of the same name, case ignored, or adds it last. A replacement that names no mark
    /// keeps the one before it, and a full list takes only replacements. Returns the list written.
    static func keep(_ entry: Entry, in support: URL) -> Result<[Entry], Refusal> {
        guard var entries = entries(in: support) else { return .failure(.unread) }
        if let index = entries.firstIndex(where: { $0.name.lowercased() == entry.name.lowercased() }) {
            entries[index] = Entry(name: entry.name, role: entry.role, mark: entry.mark ?? entries[index].mark)
        } else if entries.count < maxBots {
            entries.append(entry)
        } else {
            return .failure(.full)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            let file = url(in: support)
            try encoder.encode(entries).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
        } catch {
            return .failure(.unwritten)
        }
        return .success(entries)
    }
}
