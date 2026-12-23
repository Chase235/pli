import Foundation
@testable import PliUI
import Testing

@Suite struct SetupGuideTests {
    static let shipped = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../Resources/setup.md").standardizedFileURL

    @Test func composeWritesTheCommandAndSwapsNamedSections() {
        let template = "## Steps\nrun {{pli}} open\n\n## Rooms\nshipped rooms\n\n## Provider\nshipped provider\n"
        let text = SetupGuide.compose(template, command: "/a/pli", sections: ["Rooms": "other rooms"])
        #expect(text.contains("run /a/pli open") && text.contains("other rooms") && !text.contains("shipped rooms"))
        #expect(text.contains("shipped provider") && text.contains("## Rooms\nother rooms"))
    }

    @Test func theRuleAndTheGuideSpellTheCommandAlike() {
        #expect(SetupGuide.command(cli: "/Applications/pli.app/Contents/Resources/bin/pli") == "/Applications/pli.app/Contents/Resources/bin/pli")
        #expect(SetupGuide.command(cli: "/Users/Ann Lee/Applications/pli.app/Contents/Resources/bin/pli")
            == "'/Users/Ann Lee/Applications/pli.app/Contents/Resources/bin/pli'")
        #expect(SetupGuide.command(cli: "/Users/Ann O'Neil/pli") == #"'/Users/Ann O'\''Neil/pli'"#)
    }

    @Test func theShippedGuideCarriesTheApprovedLinesAndItsSafeguards() throws {
        let guide = try String(contentsOf: Self.shipped, encoding: .utf8)
        for line in [
            "Setup runs on Sonnet and counts toward this account's plan. Do you sign in to one Claude account here, or two, like a personal one and a work one?",
            "I opened Claude Code in Work. Cmd-Option-1 shows it. Sign in with your work account, and Cmd-Option-2 brings you back here.",
            "Where do you keep your code? I'll look there for repositories to pin.",
            "Pinned harbor, atlas and ledger. Cmd-T lists them as 1, 2 and 3 in both rooms.",
            "I'll open each one so you can see how frames sit.",
            "Click any frame and it trades places with this one.",
            "Work can run on another provider instead of a Claude account. Want that?",
            "I need the address the provider gives for Claude Code, and a key. I opened a terminal in Work for the key, so I never see it. Cmd-Option-1 shows it. Run pli key 1 there, and Cmd-Option-2 brings you back.",
            "Work now runs on api.example.com. Its dials stay empty, since they read Claude plans.",
            "That's setup. Set Up pli in the command palette runs this again.",
            "Do you use Grok Build or Grok Bot? pli can show their cloud agents in a room of their own. No skips it.",
            "Press Cmd-T, then Return, for a terminal beside this one. Run pli grok key there and paste your Grok Build key at its prompt, so I never see it.",
            "Kept Fern as Plants, with the wedge mark.",
            "Grok is the third room once pli quits and reopens.",
            "Ask one thing at a time. Each question carries its default, so a one-word answer works.",
            "Do the step, then say what changed in one line, naming the thing: the folder, the room, the key.",
            "Name a keyboard shortcut only when the person is about to press it.",
            "Never describe the screen. The frames show themselves.",
            "No welcome, no praise, no exclamation marks.",
            "When the steps are done, stop.",
        ] { #expect(guide.contains(line), "missing: \(line)") }
        for heading in ["## Setup", "## Voice", "## Steps", "## Rooms", "## Provider", "## Grok", "## Commands"] { #expect(guide.contains(heading)) }
        #expect(guide.contains("{{pli}}") && guide.contains("revoke") && guide.contains("~/.claude-work/settings.json"))
        #expect(guide.contains("If pli answers that it brought a frame forward"), "Work's frame at ~ may be Claude Code, not a terminal")
        #expect(!guide.contains("\u{2014}") && !guide.contains("\u{2013}") && !guide.contains("\u{2192}"))
    }

    /// The Grok step comes after the room names, writes nothing on a no, and never takes the key in this conversation.
    @Test func theGrokStepAsksOnceAndNeverTakesTheKey() throws {
        let guide = try String(contentsOf: Self.shipped, encoding: .utf8)
        let steps = try #require(guide.components(separatedBy: "## Steps").last?.components(separatedBy: "## Rooms").first)
        let names = try #require(steps.range(of: "**Names.**")), grok = try #require(steps.range(of: "**Grok.**"))
        let favorites = try #require(steps.range(of: "**Favorites.**"))
        #expect(names.upperBound < grok.lowerBound && grok.upperBound < favorites.lowerBound, "right after the rooms are named")
        let section = try #require(guide.components(separatedBy: "## Grok").last?.components(separatedBy: "## Commands").first)
        #expect(section.contains("On no, go on to the next step and write nothing."))
        #expect(section.contains("Never ask for it here, and never run `pli grok key` yourself."))
        #expect(section.contains("`pli-grok-build-api-key`") && section.contains("revoke"))
        #expect(section.contains("`{{pli}} grok bot '<name>' '<role>'`") && section.contains("`{{pli}} grok bots`"))
        for mark in ["wedge", "orbit", "explore", "squares", "mast", "corner", "tab"] { #expect(section.contains("`\(mark)`")) }
        #expect(section.contains("Name every Grok Build cloud agent you start `<Name>_` followed directly by the task."))
        let commands = try #require(guide.components(separatedBy: "## Commands").last)
        #expect(commands.contains("`{{pli}} grok bot '<name>' '<role>' [--mark <mark>]`") && commands.contains("`pli grok key`"))
        #expect(!guide.contains(#"grok bot "<name>""#), "single quotes, so a name's $ or backtick stays a character")
        #expect(!guide.contains("{{pli}} grok key"), "the agent is never handed the key command to run")
    }
}
