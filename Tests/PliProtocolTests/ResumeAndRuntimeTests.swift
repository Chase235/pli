import Foundation
import Testing
import PliProtocol

private let epoch = Epoch(UUID(uuid: (9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 1, 2, 3, 4, 5, 6)))

private func decodeAttach(_ json: String) throws -> Message {
    let payload = Array(json.utf8)
    let frame = Frame(header: FrameHeader(length: UInt32(payload.count), type: .attach, channel: 0, sequence: 1), payload: payload[...])
    return try Message(decoding: frame)
}

private func roundTrip(_ message: Message) throws -> Message {
    var encoder = FrameEncoder()
    try encoder.encode(message)
    var decoder = FrameDecoder()
    decoder.append(encoder.pending)
    let frame = try #require(try decoder.next())
    return try Message(decoding: frame)
}

@Suite struct AttachResumeTests {
    @Test func aResumePositionRoundTrips() throws {
        let attach = Attach(output: true, formats: [.vtReplay], ghosttyBuild: nil, resume: OutputPosition(epoch: epoch, offset: 4242))
        #expect(try roundTrip(.attach(attach)) == .attach(attach))
    }

    @Test func aMissingResumeReadsAsNone() throws {
        #expect(try decodeAttach(#"{"output":true}"#) == .attach(Attach(output: true, formats: [], ghosttyBuild: nil, resume: nil)))
    }

    @Test func theResumeKeyNamesTheEpochAndOffset() throws {
        let json = #"{"formats":["vt-replay"],"resume":{"epoch":"09080706-0504-0302-0100-010203040506","offset":7}}"#
        let expected = Attach(output: true, formats: [.vtReplay], ghosttyBuild: nil, resume: OutputPosition(epoch: epoch, offset: 7))
        #expect(try decodeAttach(json) == .attach(expected))
    }

    @Test(arguments: [
        #"{"resume":{"epoch":"nope","offset":7}}"#,
        #"{"resume":{"offset":7}}"#,
        #"{"resume":{"epoch":"09080706-0504-0302-0100-010203040506","offset":-1}}"#,
    ])
    func aBadResumeIsMalformed(json: String) {
        #expect(throws: MessageError.self) { try decodeAttach(json) }
    }

    @Test func refusalReasonsForABusyOrExitedSessionRoundTrip() throws {
        #expect(RefusalReason.busy.rawValue == "busy")
        #expect(RefusalReason.exited.rawValue == "exited")
        let refused = Message.refused(Refused(type: .input, sequence: 3, reason: .busy))
        #expect(try roundTrip(refused) == refused)
    }
}

@Suite struct ReleaseTests {
    @Test func theVersionMatchesTheAppBundle() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["CFBundleShortVersionString"] as? String == Release.version)
    }
}

@Suite struct RuntimeDefaultTests {
    @Test func usesTheTemporaryDirectoryFromTheEnvironment() {
        let runtime = RuntimeDirectory.default(environment: ["TMPDIR": "/var/folders/ab/cd/T/"])
        #expect(runtime.path == "/var/folders/ab/cd/T/pli")
    }

    @Test(arguments: [[:], ["TMPDIR": ""], ["TMPDIR": "relative/dir"]])
    func fallsBackToTheUserTemporaryDirectory(environment: [String: String]) {
        let runtime = RuntimeDirectory.default(environment: environment)
        #expect(runtime.path.hasPrefix("/"))
        #expect(runtime.path.hasSuffix("/pli"))
        #expect(runtime.path.count > "/pli".count)
    }
}
