import Foundation
import PliProtocol

/// `pli open <folder>`: asks the running app to open a frame in the folder (SPEC 7). The ask is a distributed notification,
/// so it reaches the app with no socket of its own, and nothing answers it.
enum OpenRequest {
    /// The folder made absolute against `workingFolder`, with no trailing slash, or nil when it is not a folder.
    static func resolve(_ folder: String, from workingFolder: String) -> String? {
        let url = folder.hasPrefix("/")
            ? URL(fileURLWithPath: folder) : URL(fileURLWithPath: workingFolder).appending(path: folder)
        let path = url.standardizedFileURL.path
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        return path
    }

    static func send(_ folder: String, from workingFolder: String) -> Int32 {
        guard let path = resolve(folder, from: workingFolder) else {
            printError("pli: \(folder) is not a folder\n")
            return 66
        }
        DistributedNotificationCenter.default().postNotificationName(
            OpenNotice.name, object: path, userInfo: nil, deliverImmediately: true)
        return 0
    }
}
