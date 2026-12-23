import Darwin
import Foundation
import PliProtocol

// A descriptor left closed would be the next one opened, so the helper's socket could become standard input.
for fd in STDIN_FILENO ... STDERR_FILENO where fcntl(fd, F_GETFD) < 0 {
    let null = open("/dev/null", O_RDWR)
    if null >= 0, null != fd {
        dup2(null, fd)
        close(null)
    }
}
let environment = ProcessInfo.processInfo.environment
let runtime = RuntimeDirectory.default(environment: environment)
switch CLICommand.parse(Array(CommandLine.arguments.dropFirst())) {
case .success(.help):
    print(CLICommand.usage)
case .success(.version):
    print("pli \(Release.version), protocol \(Wire.major)")
case .success(.list):
    exit(Listing.run(runtime))
case .success(.attach(let id, let write)):
    exit(AttachSession.run(id: id, write: write, runtime: runtime))
case .success(.open(let folder, let claude, let room)):
    guard let path = FolderPath.resolve(folder, from: FileManager.default.currentDirectoryPath) else {
        printError("pli: \(folder) is not a folder")
        exit(66)
    }
    exit(AppRequestSender.send(AppRequest(verb: .open(folder: path, claude: claude, room: room)), via: DistributedMailbox()))
case .success(.favorite(let folders, let remove)):
    let here = FileManager.default.currentDirectoryPath
    var paths: [String] = []
    for folder in folders {
        // A favorite whose folder is gone still comes off.
        guard let path = remove ? FolderPath.absolute(folder, from: here) : FolderPath.resolve(folder, from: here) else {
            printError("pli: \(folder) is not a folder")
            exit(66)
        }
        paths.append(path)
    }
    exit(AppRequestSender.send(AppRequest(verb: .favorite(folders: paths, remove: remove)), via: DistributedMailbox()))
case .success(.room(let number, let name)):
    exit(AppRequestSender.send(AppRequest(verb: .renameRoom(number: number, name: name)), via: DistributedMailbox()))
case .success(.key(let room)):
    exit(KeyCommand.run(
        room: room, insideClaudeCode: environment["CLAUDECODE"] != nil, read: { KeyCommand.target(room: room).flatMap(KeyCommand.readHidden) },
        store: KeyCommand.storeWithSecurity, kept: KeyCommand.keptBySecurity))
case .success(.grokKey):
    exit(KeyCommand.runGrok(
        insideClaudeCode: environment["CLAUDECODE"] != nil, read: KeyCommand.readGrok, store: KeyCommand.storeWithSecurity,
        kept: KeyCommand.keptBySecurity))
case .success(.grokBot(let name, let role, let mark)):
    exit(AppRequestSender.send(AppRequest(verb: .grokBot(name: name, role: role, mark: mark)), via: DistributedMailbox()))
case .success(.grokBots):
    exit(AppRequestSender.send(AppRequest(verb: .grokBots), via: DistributedMailbox()))
case .failure(let error):
    printError("pli: \(error.message)\n\n" + CLICommand.usage)
    exit(64)
}
