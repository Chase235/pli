import Foundation
import PliProtocol

enum FolderPath {
    /// The folder made absolute against `workingFolder`, with no trailing slash, or nil when it is not a folder.
    static func resolve(_ folder: String, from workingFolder: String) -> String? {
        let path = absolute(folder, from: workingFolder)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        return path
    }

    /// The path made absolute and standardized, whether or not anything is there, for taking a gone folder off favorites.
    static func absolute(_ folder: String, from workingFolder: String) -> String {
        let url = folder.hasPrefix("/")
            ? URL(fileURLWithPath: folder) : URL(fileURLWithPath: workingFolder).appending(path: folder)
        return url.standardizedFileURL.path
    }
}

/// Carries one request to the running app and brings back its answer.
protocol AppMailbox {
    func exchange(_ request: AppRequest, timeout: Duration) -> AppAnswer?
}

/// A distributed notification reaches the app with no socket of its own, as SPEC 11.13 has it, and the answer comes back
/// the same way, matched by the request's id.
struct DistributedMailbox: AppMailbox {
    var requestName = AppRequest.name
    var answerName = AppAnswer.name

    init(requestName: Notification.Name = AppRequest.name, answerName: Notification.Name = AppAnswer.name) {
        self.requestName = requestName
        self.answerName = answerName
    }

    func exchange(_ request: AppRequest, timeout: Duration) -> AppAnswer? {
        final class Reply: @unchecked Sendable { var answer: AppAnswer? }
        let reply = Reply()
        let center = DistributedNotificationCenter.default()
        // Observing before posting, so an answer that comes at once is not missed.
        let observer = center.addObserver(forName: answerName, object: nil, queue: nil) { notice in
            guard let json = notice.object as? String, let answer = AppAnswer(json: json), answer.id == request.id else { return }
            reply.answer = answer
        }
        defer { center.removeObserver(observer) }
        center.postNotificationName(requestName, object: request.encoded(), userInfo: nil, deliverImmediately: true)
        let deadline = ContinuousClock.now + timeout
        while reply.answer == nil, ContinuousClock.now < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
        return reply.answer
    }
}

enum AppRequestSender {
    /// 0 when the app did it, printing its line; 1 when it refused or never answered.
    static func send(_ request: AppRequest, via mailbox: some AppMailbox, timeout: Duration = .seconds(2)) -> Int32 {
        guard let answer = mailbox.exchange(request, timeout: timeout) else {
            printError("pli: pli did not answer")
            return 1
        }
        guard answer.ok else {
            printError("pli: " + answer.line)
            return 1
        }
        print(answer.line)
        return 0
    }
}
