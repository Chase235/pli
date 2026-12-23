import Foundation
import PliDesign
import PliGit
import PliProtocol
import PliState

/// What `pli open` may open. Any local process can post the notification, so only an existing folder opens, and at most
/// one a second, so a loop cannot start shells without end.
struct OpenGate {
    static let spacing: TimeInterval = 1
    private var last: Date?

    mutating func admits(_ path: String, at now: Date = Date()) -> Bool {
        var folder: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &folder), folder.boolValue,
              last.map({ now.timeIntervalSince($0) >= Self.spacing }) ?? true
        else { return false }
        last = now
        return true
    }
}

/// Favorites and renames start nothing, so they take a looser gate than opens.
struct RequestGate {
    static let spacing: TimeInterval = 0.25
    private var last: Date?

    mutating func admits(at now: Date) -> Bool {
        guard last.map({ now.timeIntervalSince($0) >= Self.spacing }) ?? true else { return false }
        last = now
        return true
    }
}

enum OpenOutcome: Equatable {
    case opened
    case broughtForward
    /// The room is hidden and asks a step of the owner before a frame opens, which only shows on screen.
    case offScreenStep
}

/// What the app does for a request. `kind` nil lets any frame in the folder count as open and opens a shell; `.claude`
/// counts only a Claude frame and opens Claude Code. `room` nil is the room on screen, or from a room that holds no
/// frames the last room of frames, which comes on screen.
@MainActor
protocol AppRequestHandler: AnyObject {
    var home: String { get }
    var shownRoom: Room { get }
    func roomName(_ room: Room) -> String
    func open(_ place: SessionPlace, kind: NewLeaf?, room: Room?) -> OpenOutcome
    /// The places newly pinned, in order.
    func pin(_ places: [SessionPlace]) -> [SessionPlace]
    /// The worktrees taken off.
    func unpin(_ worktrees: [String]) -> [String]
    /// The name the room keeps.
    func rename(_ room: Room, to name: String) -> String
    /// The bots the Grok room lists.
    func grokBots() -> [GrokBot]
    /// The bots in `grok-bots.json` once `entry` is kept there, or nil when the file did not read or could not be written.
    func keepGrokBot(_ entry: GrokBotFile.Entry) -> Result<[GrokBot], GrokBotFile.Refusal>
}

enum AnswerText {
    static func path(_ path: String, home: String) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func list(_ names: [String]) -> String {
        guard let last = names.last else { return "" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// The app's half of `pli open`, `pli favorite`, `pli room` and `pli grok bot` (SPEC 11.13). Each request comes as a distributed notification
/// whose object is its JSON, and gets one answer the same way. A frame of the room already open in the folder comes
/// forward instead of a new one. The repository is the folder's main worktree, as git reports it, so the row names it as
/// it names every frame.
@MainActor
final class AppRequests {
    static let maxFolders = 9

    private let handler: AppRequestHandler
    private let resolver: ToolResolver
    private let answerName: Notification.Name
    private var observer: (any NSObjectProtocol)?
    private var openGate = OpenGate()
    private var requestGate = RequestGate()

    init(
        handler: AppRequestHandler, requestName: Notification.Name = AppRequest.name, answerName: Notification.Name = AppAnswer.name,
        resolver: ToolResolver = ToolResolver()
    ) {
        self.handler = handler
        self.resolver = resolver
        self.answerName = answerName
        observer = DistributedNotificationCenter.default().addObserver(forName: requestName, object: nil, queue: .main) {
            [weak self] notice in
            guard let json = notice.object as? String, let request = AppRequest(json: json) else { return }
            _ = MainActor.assumeIsolated {
                Task { [weak self] in
                    guard let self, let answer = await self.answer(request) else { return }
                    DistributedNotificationCenter.default().postNotificationName(
                        self.answerName, object: answer.encoded(), userInfo: nil, deliverImmediately: true)
                }
            }
        }
    }

    isolated deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    func handle(_ request: AppRequest, now: Date = Date()) async -> AppAnswer {
        await answer(request, now: now) ?? AppAnswer(id: request.id, ok: false, line: "")
    }

    /// Nil for a request no `pli` sends, which gets no answer.
    private func answer(_ request: AppRequest, now: Date = Date()) async -> AppAnswer? {
        let yes = { (line: String) in AppAnswer(id: request.id, ok: true, line: line) }
        let no = { (line: String) in AppAnswer(id: request.id, ok: false, line: line) }
        switch request.verb {
        case .open(let folder, let claude, let number):
            var room: Room?
            if let number {
                guard let spec = Self.room(number) else { return no("there is no room \(number)") }
                guard spec.content == .frames else { return no("room \(number) holds no frames") }
                room = spec.room
            }
            guard Self.isFolder(folder) else { return no("\(path(folder)) is not a folder") }
            guard openGate.admits(folder, at: now) else { return no("pli opens one frame a second") }
            let repository = await NewFrameFlow.repository(of: folder, resolver: resolver) ?? folder
            let place = SessionPlace(worktree: folder, repository: repository)
            let outcome = handler.open(place, kind: claude ? .claude : nil, room: room)
            let landed = room ?? handler.shownRoom
            let suffix = landed == handler.shownRoom ? "" : ", in " + handler.roomName(landed)
            switch outcome {
            case .opened: return yes((claude ? "opened Claude Code in " : "opened a frame in ") + path(folder) + suffix)
            case .broughtForward: return yes("brought forward the frame in " + path(folder) + suffix)
            case .offScreenStep: return no("room \(number ?? 0) opens frames only on screen")
            }
        case .favorite(let folders, let remove):
            guard (1 ... Self.maxFolders).contains(folders.count), folders.allSatisfy({ $0.hasPrefix("/") }) else { return nil }
            if !remove, let gone = folders.first(where: { !Self.isFolder($0) }) { return no("\(path(gone)) is not a folder") }
            guard requestGate.admits(at: now) else { return no("try again in a second") }
            if remove {
                let off = handler.unpin(folders)
                return yes(off.isEmpty ? "nothing changed" : "took \(names(off)) off")
            }
            var places: [SessionPlace] = []
            for folder in folders {
                places.append(SessionPlace(worktree: folder, repository: await NewFrameFlow.repository(of: folder, resolver: resolver) ?? folder))
            }
            let pinned = handler.pin(places)
            return yes(pinned.isEmpty ? "nothing changed" : "pinned " + names(pinned.map(\.worktree)))
        case .renameRoom(let number, let name):
            guard let spec = Self.room(number) else { return no("there is no room \(number)") }
            guard requestGate.admits(at: now) else { return no("try again in a second") }
            return yes("room \(number) is now " + handler.rename(spec.room, to: name))
        case .grokBot(let name, let role, let mark):
            if let problem = GrokBotRules.nameProblem(name) ?? GrokBotRules.roleProblem(role) { return no(problem) }
            if let mark, GrokMark(rawValue: mark) == nil {
                return no("there is no mark \(mark); the marks are " + AnswerText.list(GrokMark.allCases.map(\.rawValue)))
            }
            guard requestGate.admits(at: now) else { return no("try again in a second") }
            let bots: [GrokBot]
            switch handler.keepGrokBot(GrokBotFile.Entry(name: name, role: role, mark: mark)) {
            case .success(let kept): bots = kept
            case .failure(.unread): return no("\(GrokBotFile.name) does not read as a list of bots, so pli left it as it was")
            case .failure(.full): return no("pli keeps \(GrokBotFile.maxBots) bots at most; keep one again by its name to replace it")
            case .failure(.unwritten): return no("pli could not write \(GrokBotFile.name)")
            }
            return yes("kept " + (bots.first { $0.key == name.lowercased() }.map(Self.line) ?? name))
        case .grokBots:
            let bots = handler.grokBots()
            return yes(bots.isEmpty ? "no bots" : bots.map(Self.line).joined(separator: "\n"))
        }
    }

    private static func line(_ bot: GrokBot) -> String { [bot.name, bot.role, bot.mark.rawValue].joined(separator: " \u{B7} ") }

    private func path(_ folder: String) -> String { AnswerText.path(folder, home: handler.home) }

    private func names(_ worktrees: [String]) -> String {
        AnswerText.list(worktrees.map { LaunchPlan.name(worktree: $0, home: handler.home) })
    }

    /// Rooms count from 1 in the switch's order.
    static func room(_ number: Int) -> RoomSpec? {
        RoomCatalog.rooms.indices.contains(number - 1) ? RoomCatalog.rooms[number - 1] : nil
    }

    private static func isFolder(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return path.hasPrefix("/") && FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
    }
}
