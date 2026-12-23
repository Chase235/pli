import Foundation
import PliProtocol
import Testing

@Suite struct AppRequestTests {
    @Test(arguments: [
        AppRequest.Verb.open(folder: "/src/atlas", claude: true, room: 1),
        .open(folder: "/src/atlas", claude: false, room: nil),
        .favorite(folders: ["/src/a", "/src/b"], remove: false),
        .renameRoom(number: 2, name: "Home"),
        .grokBot(name: "Fern", role: "Plants", mark: "wedge"),
        .grokBot(name: "Dory", role: "Recipes", mark: nil),
        .grokBots,
    ])
    func roundTripsEveryVerb(verb: AppRequest.Verb) {
        let request = AppRequest(verb: verb)
        #expect(AppRequest(json: request.encoded()) == request)
    }

    @Test func refusesWhatItCannotRead() {
        #expect(AppRequest(json: "not json") == nil)
        #expect(AppRequest(json: "\"" + String(repeating: "a", count: AppRequest.maxBytes) + "\"") == nil)
    }

    @Test func aBotsNameAndRoleHaveLimits() {
        #expect(GrokBotRules.nameProblem("Fern") == nil && GrokBotRules.nameProblem(String(repeating: "a", count: 32)) == nil)
        #expect(GrokBotRules.nameProblem(String(repeating: "a", count: 33)) == "a bot's name is at most 32 characters")
        #expect(GrokBotRules.nameProblem("Fern_2") == "a bot's name cannot hold an underscore")
        #expect(GrokBotRules.nameProblem("Sc\u{7}out") == "a bot's name cannot hold a control character")
        #expect(GrokBotRules.nameProblem("") == "a bot's name cannot be blank or start or end with a space")
        #expect(GrokBotRules.nameProblem("Fern ") == "a bot's name cannot be blank or start or end with a space")
        #expect(GrokBotRules.roleProblem("Games") == nil && GrokBotRules.roleProblem(String(repeating: "r", count: 40)) == nil)
        #expect(GrokBotRules.roleProblem(String(repeating: "r", count: 41)) == "a bot's role is at most 40 characters")
        #expect(GrokBotRules.roleProblem("Line\nbreak") == "a bot's role cannot hold a control character")
        #expect(GrokBotRules.roleProblem(" ") == "a bot's role cannot be blank")
    }

    /// A grapheme can hold any number of scalars, so the byte count has a cap of its own.
    @Test func aBotsNameAndRoleHaveByteCaps() {
        let heavy = "e" + String(repeating: "\u{301}", count: 5)
        #expect(GrokBotRules.nameProblem(String(repeating: "\u{E9}", count: 32)) == nil, "two bytes a character fits")
        #expect(GrokBotRules.nameProblem(String(repeating: heavy, count: 12)) == "a bot's name is at most 128 bytes")
        #expect(GrokBotRules.roleProblem(String(repeating: "\u{1F44D}\u{1F3FD}", count: 20)) == nil)
        #expect(GrokBotRules.roleProblem(String(repeating: "\u{1F44D}\u{1F3FD}", count: 21)) == "a bot's role is at most 160 bytes")
    }

    /// Format characters and line and paragraph separators draw nothing or break a row, as a control character does.
    @Test func aBotsNameAndRoleHoldNothingInvisible() {
        for name in ["Fern\u{200D}", "Fe\u{202E}rn", "\u{FEFF}Fern", "Fe\u{AD}rn", "Fern\u{2028}Two", "Fern\u{2029}Two", "Fe\u{85}rn"] {
            #expect(GrokBotRules.nameProblem(name) == "a bot's name cannot hold a control character", "\(name.unicodeScalars.map(\.value))")
            #expect(GrokBotRules.roleProblem(name) == "a bot's role cannot hold a control character")
        }
        #expect(GrokBotRules.nameProblem("Fern\u{A0}Two") == nil && GrokBotRules.roleProblem("Caf\u{E9} plants") == nil)
    }

    @Test func answersRoundTrip() {
        let answer = AppAnswer(id: UUID(), ok: false, line: "room 4 holds no frames")
        #expect(AppAnswer(json: answer.encoded()) == answer)
        #expect(AppAnswer(json: "{}") == nil)
    }
}
