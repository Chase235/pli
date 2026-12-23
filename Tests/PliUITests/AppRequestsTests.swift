import Foundation
import PliProtocol
@testable import PliUI
import PliState
import Testing

@MainActor @Suite(.serialized) struct AppRequestsTests {
    /// Names no running pli listens on, so a test never answers a real `pli`.
    private static let requestName = Notification.Name("com.chasegobble.pli.test.request." + UUID().uuidString)
    private static let answerName = Notification.Name("com.chasegobble.pli.test.answer." + UUID().uuidString)

    final class Handler: AppRequestHandler {
        let home = NSHomeDirectory()
        let shownRoom = Room.personal
        var outcome = OpenOutcome.opened
        private(set) var opened: [(SessionPlace, NewLeaf?, Room?)] = []
        func roomName(_ room: Room) -> String { RoomCatalog.name(of: room) }
        private(set) var pinned: [SessionPlace] = []
        private(set) var renamed: [(Room, String)] = []
        func open(_ place: SessionPlace, kind: NewLeaf?, room: Room?) -> OpenOutcome { opened.append((place, kind, room)); return outcome }
        func pin(_ places: [SessionPlace]) -> [SessionPlace] { let new = places.filter { p in !pinned.contains(p) }; pinned += new; return new }
        func unpin(_ worktrees: [String]) -> [String] { worktrees }
        func rename(_ room: Room, to name: String) -> String { renamed.append((room, name)); return name }
        var bots: [GrokBotFile.Entry]? = []
        func grokBots() -> [GrokBot] { GrokBotFile.bots(from: bots ?? []) }
        var refusal: GrokBotFile.Refusal?
        func keepGrokBot(_ entry: GrokBotFile.Entry) -> Result<[GrokBot], GrokBotFile.Refusal> {
            if let refusal { return .failure(refusal) }
            guard var kept = bots else { return .failure(.unread) }
            kept.removeAll { $0.name.lowercased() == entry.name.lowercased() }
            kept.append(entry)
            bots = kept
            return .success(GrokBotFile.bots(from: kept))
        }
    }

    @Test func opensInTheNumberedRoomAndSaysWhere() async throws {
        let handler = Handler()
        let requests = AppRequests(handler: handler, requestName: Self.requestName, answerName: Self.answerName)
        let answer = await requests.handle(AppRequest(verb: .open(folder: handler.home, claude: true, room: 1)))
        #expect(answer.ok && handler.opened.first?.2 == .work && handler.opened.first?.1 == .claude)
        #expect(answer.line == "opened Claude Code in ~, in Work")
    }

    @Test func refusesRoomsTheBuildDoesNotOffer() async {
        let answer = await AppRequests(handler: Handler()).handle(AppRequest(verb: .open(folder: "/tmp", claude: false, room: 5)))
        #expect(!answer.ok && answer.line == "there is no room 5")
    }

    @Test func refusesAFolderThatIsGoneAndASecondOpenTooSoon() async {
        let handler = Handler()
        let requests = AppRequests(handler: handler, requestName: Self.requestName, answerName: Self.answerName)
        let now = Date()
        let gone = await requests.handle(AppRequest(verb: .open(folder: handler.home + "/pli-gone-\(UUID().uuidString)", claude: false, room: nil)), now: now)
        #expect(!gone.ok && gone.line.hasPrefix("~/pli-gone-") && gone.line.hasSuffix(" is not a folder"))
        let first = await requests.handle(AppRequest(verb: .open(folder: handler.home, claude: false, room: nil)), now: now)
        let second = await requests.handle(AppRequest(verb: .open(folder: handler.home, claude: false, room: nil)), now: now.addingTimeInterval(0.5))
        #expect(first.line == "opened a frame in ~" && !second.ok && second.line == "pli opens one frame a second")
    }

    @Test func pinsSeveralInOneRequestAndNamesThem() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "pli-pin-\(UUID().uuidString)")
        let folders = ["atlas", "harbor", "ledger"].map { base.appending(path: $0).path }
        for folder in folders { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: base) }
        let handler = Handler()
        let requests = AppRequests(handler: handler, requestName: Self.requestName, answerName: Self.answerName)
        let first = await requests.handle(AppRequest(verb: .favorite(folders: folders, remove: false)))
        #expect(first.line == "pinned atlas, harbor and ledger")
        let again = await requests.handle(AppRequest(verb: .favorite(folders: folders, remove: false)), now: Date().addingTimeInterval(1))
        #expect(again.line == "nothing changed")
    }

    @Test func aGrokBotIsKeptAndListedWithTheMarkItDraws() async {
        let handler = Handler()
        let requests = AppRequests(handler: handler, requestName: Self.requestName, answerName: Self.answerName)
        let now = Date()
        let none = await requests.handle(AppRequest(verb: .grokBots), now: now)
        #expect(none.ok && none.line == "no bots")
        let fern = await requests.handle(AppRequest(verb: .grokBot(name: "Fern", role: "Plants", mark: nil)), now: now)
        #expect(fern.ok && fern.line == "kept Fern \u{B7} Plants \u{B7} wedge")
        let ludo = await requests.handle(
            AppRequest(verb: .grokBot(name: "Ludo", role: "Games", mark: "tab")), now: now.addingTimeInterval(1))
        #expect(ludo.line == "kept Ludo \u{B7} Games \u{B7} tab")
        let list = await requests.handle(AppRequest(verb: .grokBots), now: now.addingTimeInterval(1))
        #expect(list.line == "Fern \u{B7} Plants \u{B7} wedge\nLudo \u{B7} Games \u{B7} tab")
    }

    @Test func aGrokBotTheRoomCannotTakeIsRefused() async {
        let handler = Handler()
        let requests = AppRequests(handler: handler, requestName: Self.requestName, answerName: Self.answerName)
        let now = Date()
        let underscore = await requests.handle(AppRequest(verb: .grokBot(name: "Fe_rn", role: "Plants", mark: nil)), now: now)
        #expect(!underscore.ok && underscore.line == "a bot's name cannot hold an underscore")
        let long = await requests.handle(AppRequest(verb: .grokBot(name: "Fern", role: String(repeating: "r", count: 41), mark: nil)), now: now)
        #expect(!long.ok && long.line == "a bot's role is at most 40 characters")
        let star = await requests.handle(AppRequest(verb: .grokBot(name: "Fern", role: "Plants", mark: "star")), now: now)
        #expect(!star.ok && star.line == "there is no mark star; the marks are wedge, orbit, explore, squares, mast, corner and tab")
        #expect(handler.bots == [], "nothing refused is written")
        let first = await requests.handle(AppRequest(verb: .grokBot(name: "Fern", role: "Plants", mark: nil)), now: now)
        let soon = await requests.handle(AppRequest(verb: .grokBot(name: "Dory", role: "Recipes", mark: nil)), now: now.addingTimeInterval(0.1))
        #expect(first.ok && !soon.ok && soon.line == "try again in a second")
        handler.bots = nil
        let broken = await requests.handle(AppRequest(verb: .grokBot(name: "Dory", role: "Recipes", mark: nil)), now: now.addingTimeInterval(1))
        #expect(!broken.ok && broken.line == "grok-bots.json does not read as a list of bots, so pli left it as it was")
        handler.refusal = .full
        let full = await requests.handle(AppRequest(verb: .grokBot(name: "Dory", role: "Recipes", mark: nil)), now: now.addingTimeInterval(2))
        #expect(!full.ok && full.line == "pli keeps 32 bots at most; keep one again by its name to replace it")
        handler.refusal = .unwritten
        let stuck = await requests.handle(AppRequest(verb: .grokBot(name: "Dory", role: "Recipes", mark: nil)), now: now.addingTimeInterval(3))
        #expect(!stuck.ok && stuck.line == "pli could not write grok-bots.json")
    }

    @Test func aBurstOfRenamesIsHeld() async {
        let requests = AppRequests(handler: Handler())
        let now = Date()
        let first = await requests.handle(AppRequest(verb: .renameRoom(number: 1, name: "Studio")), now: now)
        let second = await requests.handle(AppRequest(verb: .renameRoom(number: 1, name: "Shop")), now: now.addingTimeInterval(0.1))
        #expect(first.line == "room 1 is now Studio" && second.line == "try again in a second" && !second.ok)
    }

    @Test func aHiddenRoomOpensThereWithoutSwitching() throws {
        let harness = try Harness()
        harness.manager.start()
        #expect(harness.manager.room == .personal, "a fresh state opens in Personal")
        #expect(harness.manager.openRequested(SessionPlace(worktree: "/tmp", repository: "/tmp"), kind: .claude, room: .work) == .opened)
        #expect(harness.manager.room == .personal && harness.manager.canvas.leaves.isEmpty)
        #expect(harness.manager.openRequested(SessionPlace(worktree: "/tmp", repository: "/tmp"), kind: .claude, room: .work) == .broughtForward)
        #expect(harness.manager.openRequested(SessionPlace(worktree: "/tmp", repository: "/tmp"), kind: .claude, room: .personal) == .opened)
        #expect(harness.manager.canvas.leaves.count == 1, "on screen it opens in the room shown")
    }

    @Test func listsReadAsSpoken() {
        #expect(AnswerText.list(["atlas"]) == "atlas")
        #expect(AnswerText.list(["atlas", "harbor"]) == "atlas and harbor")
        #expect(AnswerText.list(["atlas", "harbor", "ledger"]) == "atlas, harbor and ledger")
        #expect(AnswerText.path("/Users/a/src", home: "/Users/a") == "~/src")
        #expect(AnswerText.path("/Users/a", home: "/Users/a") == "~")
        #expect(AnswerText.path("/Users/ab", home: "/Users/a") == "/Users/ab")
    }
}
