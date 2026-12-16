import Foundation
import PliProtocol
import Testing

@Suite struct AppRequestTests {
    @Test(arguments: [
        AppRequest.Verb.open(folder: "/src/atlas", claude: true, room: 1),
        .open(folder: "/src/atlas", claude: false, room: nil),
        .favorite(folders: ["/src/a", "/src/b"], remove: false),
        .renameRoom(number: 2, name: "Home"),
    ])
    func roundTripsEveryVerb(verb: AppRequest.Verb) {
        let request = AppRequest(verb: verb)
        #expect(AppRequest(json: request.encoded()) == request)
    }

    @Test func refusesWhatItCannotRead() {
        #expect(AppRequest(json: "not json") == nil)
        #expect(AppRequest(json: "\"" + String(repeating: "a", count: AppRequest.maxBytes) + "\"") == nil)
    }

    @Test func answersRoundTrip() {
        let answer = AppAnswer(id: UUID(), ok: false, line: "room 4 holds no frames")
        #expect(AppAnswer(json: answer.encoded()) == answer)
        #expect(AppAnswer(json: "{}") == nil)
    }
}
