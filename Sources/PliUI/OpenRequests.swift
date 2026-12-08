import Foundation
import PliGit
import PliProtocol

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

/// The app's half of `pli open <folder>` (SPEC 7): a frame opens in the folder, in the room on screen, and a frame of that
/// room already open there comes forward instead. The repository is the folder's main worktree, as git reports it, so the
/// row names it as it names every frame.
@MainActor
final class OpenRequests {
    private var observer: (any NSObjectProtocol)?
    private let resolver = ToolResolver()
    private var gate = OpenGate()
    private let open: (SessionPlace) -> Void

    init(open: @escaping (SessionPlace) -> Void) {
        self.open = open
        observer = DistributedNotificationCenter.default().addObserver(forName: OpenNotice.name, object: nil, queue: .main) {
            [weak self] notice in
            guard let path = notice.object as? String else { return }
            MainActor.assumeIsolated {
                guard let self, self.gate.admits(path) else { return }
                self.answer(path)
            }
        }
    }

    isolated deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    private func answer(_ path: String) {
        let resolver = self.resolver
        Task { [weak self] in
            let repository = await NewFrameFlow.repository(of: path, resolver: resolver)
            self?.open(SessionPlace(worktree: path, repository: repository ?? path))
        }
    }
}
