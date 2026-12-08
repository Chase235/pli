import Foundation

/// A Claude login pli runs, each a room with its own canvas, frame list, palette and gauges (SPEC 11.13). A session
/// belongs to the room it opened in for its whole life. Which rooms a build offers, and what each is called, is the
/// room catalog's; a room is only its id, so a record keeps a room this build does not offer.
public struct Room: Hashable, Codable, Sendable, CustomStringConvertible {
    public let id: String

    public init(_ id: String) { self.id = id }

    public static let work = Room("work")
    public static let personal = Room("personal")

    public var description: String { id }

    /// The defaults key naming Work's login folder, under the home folder or absolute.
    public static let workLoginFolderKey = "workLoginFolder"

    /// Work's config folder: `~/.claude-work` until the setting names another.
    public static func workLoginFolder(_ defaults: UserDefaults = .standard) -> String {
        let set = defaults.string(forKey: workLoginFolderKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return set.isEmpty ? ".claude-work" : set
    }

    /// A folder as a path: one given absolute stays as it is, and the rest sit under `home`.
    public static func directory(_ folder: String, home: String) -> String {
        folder.hasPrefix("/") ? folder : home + "/" + folder
    }

    /// A value an earlier build saved under another name reads through the decoder's aliases.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard !raw.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "empty room"))
        }
        let aliases = decoder.userInfo[.roomAliases] as? [String: String]
        id = aliases?[raw] ?? Self.retired[raw] ?? raw
    }

    /// Rooms pli once offered and no longer does, read as the room that took their frames.
    static let retired = ["scraps": "personal"]

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

extension CodingUserInfoKey {
    /// Old room value to new, from the owner's settings (`roomAliases`).
    public static let roomAliases = CodingUserInfoKey(rawValue: "pli.roomAliases")!
}
