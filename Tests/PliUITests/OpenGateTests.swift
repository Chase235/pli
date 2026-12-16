import Foundation
@testable import PliUI
import Testing

/// `pli open` arrives as a distributed notification any local process can post, so the app admits only an existing
/// folder, and at most one a second.
@Suite struct OpenGateTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func onlyAnExistingFolderOpens() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-open-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "f")
        try Data().write(to: file)
        var gate = OpenGate()
        let admitted1 = gate.admits(folder.path, at: start)
        #expect(admitted1)
        let admitted2 = gate.admits(file.path, at: start.addingTimeInterval(5))
        #expect(!admitted2, "a file is not a folder")
        let admitted3 = gate.admits(folder.path + "-missing", at: start.addingTimeInterval(10))
        #expect(!admitted3)
        let admitted4 = gate.admits("relative/path", at: start.addingTimeInterval(15))
        #expect(!admitted4)
    }

    @Test func aBurstOpensOneASecond() throws {
        let folder = FileManager.default.temporaryDirectory
        var gate = OpenGate()
        let admitted5 = gate.admits(folder.path, at: start)
        #expect(admitted5)
        let admitted6 = gate.admits(folder.path, at: start.addingTimeInterval(0.5))
        #expect(!admitted6)
        let admitted7 = gate.admits(folder.path, at: start.addingTimeInterval(1.0))
        #expect(admitted7)
    }

    @Test func aBurstOfRequestsTakesFourASecond() {
        var gate = RequestGate()
        let admitted = (0 ..< 8).map { gate.admits(at: start.addingTimeInterval(Double($0) * 0.125)) }
        #expect(admitted == [true, false, true, false, true, false, true, false])
    }
}
