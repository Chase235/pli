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
case .success(.open(let folder)):
    exit(OpenRequest.send(folder, from: FileManager.default.currentDirectoryPath))
case .failure(let error):
    printError("pli: \(error.message)\n\n" + CLICommand.usage)
    exit(64)
}
