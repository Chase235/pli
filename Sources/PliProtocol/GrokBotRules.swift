/// What a Grok Bot's name and role may hold, checked by `pli grok bot` before it sends and again by the app before it
/// writes, since any local process can post the request.
public enum GrokBotRules {
    public static let maxName = 32
    public static let maxRole = 40
    /// A character can stack any number of scalars, so the UTF-8 length has a cap too, four bytes a character.
    public static let maxNameBytes = 128
    public static let maxRoleBytes = 160

    /// An agent's name `<Name>_<task>` ends the bot's name at the first underscore, so a name cannot hold one.
    public static func nameProblem(_ name: String) -> String? {
        if name.isEmpty || name != name.trimmingCharacters(in: .whitespaces) { return "a bot's name cannot be blank or start or end with a space" }
        if name.contains("_") { return "a bot's name cannot hold an underscore" }
        if hasControl(name) { return "a bot's name cannot hold a control character" }
        if name.count > maxName { return "a bot's name is at most \(maxName) characters" }
        if name.utf8.count > maxNameBytes { return "a bot's name is at most \(maxNameBytes) bytes" }
        return nil
    }

    public static func roleProblem(_ role: String) -> String? {
        if role.trimmingCharacters(in: .whitespaces).isEmpty { return "a bot's role cannot be blank" }
        if hasControl(role) { return "a bot's role cannot hold a control character" }
        if role.count > maxRole { return "a bot's role is at most \(maxRole) characters" }
        if role.utf8.count > maxRoleBytes { return "a bot's role is at most \(maxRoleBytes) bytes" }
        return nil
    }

    /// Format characters, such as the joiner or a direction override, and line and paragraph separators count as
    /// control characters here: each draws nothing or breaks a row.
    private static func hasControl(_ text: String) -> Bool {
        text.unicodeScalars.contains { hidden.contains($0.properties.generalCategory) }
    }

    private static let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
}
