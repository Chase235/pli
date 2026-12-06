import Foundation

/// The two Claude logins pli runs, each a room with its own canvas, frame list, palette and gauges (SPEC 11.13).
/// A session belongs to the room it opened in for its whole life. The owner may rename either; these are the names
/// until he does.
public enum Room: String, Codable, Hashable, Sendable, CaseIterable {
    case work
    case personal

    public var name: String {
        switch self {
        case .work: "Work"
        case .personal: "Personal"
        }
    }

    /// The defaults key naming Work's login folder, under the home folder or absolute.
    public static let workLoginFolderKey = "workLoginFolder"

    /// The config folder Claude Code takes this room's login, settings and history from, or nil for its default,
    /// `~/.claude`. Work's is `~/.claude-work` until the setting names another.
    public func loginFolder(_ defaults: UserDefaults = .standard) -> String? {
        switch self {
        case .personal: return nil
        case .work:
            let set = defaults.string(forKey: Self.workLoginFolderKey)?.trimmingCharacters(in: .whitespaces) ?? ""
            return set.isEmpty ? ".claude-work" : set
        }
    }

    /// The login folder as a path: one the setting gives absolute stays as it is, and the rest sit under `home`.
    public func loginDirectory(home: String, _ defaults: UserDefaults = .standard) -> String? {
        loginFolder(defaults).map { $0.hasPrefix("/") ? $0 : home + "/" + $0 }
    }

    /// A value this build does not name reads through the decoder's aliases, which carry rooms an earlier build saved
    /// under other names.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        let aliases = decoder.userInfo[.roomAliases] as? [String: String]
        guard let room = Room(rawValue: raw) ?? aliases?[raw].flatMap(Room.init(rawValue:)) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown room"))
        }
        self = room
    }
}

extension CodingUserInfoKey {
    /// Old room value to new, from the owner's settings (`roomAliases`).
    public static let roomAliases = CodingUserInfoKey(rawValue: "pli.roomAliases")!
}
