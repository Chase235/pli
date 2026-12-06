import Darwin
import Foundation
import PliDesign
import PliProtocol
@testable import PliUI
import Testing

@Suite struct HelperLinkTests {
    private let queue = DispatchQueue(label: "pli.test.links")

    private func link(_ role: Role = .interactive, output: Bool = true, highWater: Int = 4 << 20, into recorder: Recorder<HelperLink.Update>) -> HelperLink {
        var options = HelperLink.Options(role: role, attach: Attach(output: output), build: "test")
        options.highWater = highWater
        options.lowWater = highWater / 4
        return HelperLink(queue: queue, options: options) { recorder.append($0) }
    }

    private func messages(_ updates: [HelperLink.Update]) -> [Inbound] {
        updates.flatMap { update -> [Inbound] in
            if case .received(let messages, _) = update { return messages }
            return []
        }
    }

    private func output(_ updates: [HelperLink.Update]) -> [UInt8] {
        messages(updates).flatMap { message -> [UInt8] in
            if case .output(_, let bytes) = message { return bytes }
            return []
        }
    }

    private func outputCount(_ updates: [HelperLink.Update]) -> Int {
        messages(updates).reduce(0) { total, message in
            if case .output(_, let bytes) = message { total + bytes.count } else { total }
        }
    }

    @Test func attachingSaysHelloAndGetsStateThenTheScreen() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp", screen: "hello$ ")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { messages(updates.all).contains { if case .snapshot = $0 { true } else { false } } })
        #expect(fake.log.contains(.hello(1, .interactive)))
        #expect(fake.log.contains(.attach(1, Attach(output: true))))
        let received = messages(updates.all)
        guard case .hello = received.first else { Issue.record("hello comes first"); return }
        guard case .state(let state)? = received.dropFirst().first else { Issue.record("then state"); return }
        #expect(state.session == fake.session)
        #expect(received.contains(.snapshot(SnapshotPiece(format: .vtReplay, offset: 7, index: 0, isLast: true, data: Array("hello$ ".utf8)))))
        link.close()
    }

    @Test func colorsGivenAtTheStartGoOutAfterHelloAndAttach() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        var options = HelperLink.Options(role: .interactive, attach: Attach(output: true), build: "test")
        options.colors = Appearance.day.terminalColors
        let link = HelperLink(queue: queue, options: options) { _ in }
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { fake.log.contains { if case .appearance = $0 { true } else { false } } })
        #expect(fake.log.contains(.appearance(1, Appearance.day.terminalColors)))
        link.close()
    }

    @Test func colorsSentBeforeTheLinkOpensReplaceTheOnesItStartedWith() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        var options = HelperLink.Options(role: .events, attach: Attach(output: false), build: "test")
        options.colors = Appearance.graphite.terminalColors
        let link = HelperLink(queue: queue, options: options) { _ in }
        link.send(colors: Appearance.day.terminalColors)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { fake.log.contains { if case .appearance = $0 { true } else { false } } })
        let sent = fake.log.compactMap { entry -> TerminalColors? in
            if case .appearance(_, let colors) = entry { colors } else { nil }
        }
        #expect(sent == [Appearance.day.terminalColors])
        link.close()
    }

    @Test func colorsSentOnAnOpenLinkGoOutAtOnce() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { fake.log.contains(.attach(1, Attach(output: true))) })
        link.send(colors: Appearance.day.terminalColors)
        #expect(await eventually { fake.log.contains(.appearance(1, Appearance.day.terminalColors)) })
        link.close()
    }

    private func key(_ text: String) -> InputItem {
        .key(KeyInput(sequence: 0, key: 0, action: .press, text: text))
    }

    private func typed(_ fake: FakeHelper) -> [String] {
        fake.log.compactMap { entry in
            switch entry {
            case .key(_, let key): "key \(key.sequence) \(key.text)"
            case .paste(_, let paste): "paste \(paste.sequence) \(paste.text)\(paste.allowUnsafe ? " allowed" : "")"
            case .focus(_, let focused): "focus \(focused)"
            case .input(_, let sequence, let bytes): "input \(sequence) \(bytes.count)"
            case .refused(_, let type, let reason): "refused \(type) \(reason.rawValue)"
            default: nil
            }
        }
    }

    @Test func inputContinuesTheHelpersCountAndComesBackAsOutput() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.send(input: key("early"))
        link.open(socketPath: fake.socketPath)
        link.send(input: .paste(text: "ls\r", source: .clipboard))
        link.send(input: .focus(true))
        #expect(await eventually { String(decoding: output(updates.all), as: UTF8.self) == "earlyls\r" })
        #expect(await eventually { typed(fake) == ["key 1 early", "paste 2 ls\r", "focus true", "input 3 0"] })
        #expect(!messages(updates.all).contains { if case .inputAck = $0 { true } else { false } })
        link.close()
    }

    @Test func aBusyRefusalSendsTheSameInputAgainAndNothingOvertakesIt() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp", screen: "")
        fake.refuseAsBusy(next: 1)
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        for text in ["a", "b", "c"] { link.send(input: key(text)) }
        #expect(await eventually { String(decoding: output(updates.all), as: UTF8.self) == "abc" })
        #expect(typed(fake) == ["refused Key busy", "input 2 0", "key 3 a", "key 4 b", "key 5 c"])
        #expect(!messages(updates.all).contains { if case .refused = $0 { true } else { false } })
        link.close()
    }

    @Test func anUnsafePasteWaitsForTheAnswerAndWhatFollowsWaitsWithIt() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp", screen: "")
        fake.refuseUnsafePastes()
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        link.send(input: .paste(text: "make all\n", source: .clipboard))
        link.send(input: key("y"))
        #expect(await eventually { updates.all.contains(.unsafePaste) })
        try await Task.sleep(for: .milliseconds(50))
        #expect(typed(fake) == ["refused Paste unsafe-paste"])
        link.answerPaste(allow: true)
        #expect(await eventually { String(decoding: output(updates.all), as: UTF8.self) == "make all\ny" })
        #expect(typed(fake) == ["refused Paste unsafe-paste", "paste 2 make all\n allowed", "key 3 y"])

        link.send(input: .paste(text: "rm -r build\n", source: .clipboard))
        link.send(input: key("z"))
        #expect(await eventually { updates.all.filter { $0 == .unsafePaste }.count == 2 })
        link.answerPaste(allow: false)
        #expect(await eventually { String(decoding: output(updates.all), as: UTF8.self) == "make all\nyz" })
        link.close()
    }

    @Test func retiringSendsWhatWaitsAtOnceThenCloses() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp", screen: "")
        fake.holdAcknowledgments()
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        for text in ["a", "b", "c"] { link.send(input: key(text)) }
        #expect(await eventually { typed(fake) == ["key 1 a"] })
        link.send(input: .focus(false))
        link.retire()
        #expect(await eventually { fake.log.contains(.disconnected(1)) })
        #expect(typed(fake) == ["key 1 a", "key 2 b", "key 3 c", "focus false"])
        #expect(!updates.all.contains { if case .ended = $0 { true } else { false } })
    }

    @Test func aPasteLargerThanTheSendLimitGoesOutWholeAtTheHelpersPace() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp", screen: "")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { messages(updates.all).contains { if case .snapshot = $0 { true } else { false } } })
        let paste = [UInt8](repeating: 0x61, count: 9 << 20)
        link.send(input: .paste(text: String(decoding: paste, as: UTF8.self), source: .clipboard))
        var credited = 0
        let ended = { updates.all.contains { if case .ended = $0 { true } else { false } } }
        #expect(await eventually(timeout: .seconds(20)) {
            let delivered = outputCount(updates.all)
            if delivered > credited {
                link.consumed(delivered - credited)
                credited = delivered
            }
            return delivered == paste.count || ended()
        })
        #expect(!ended())
        #expect(outputCount(updates.all) == paste.count)
        let parts = fake.log.compactMap { if case .paste(_, let paste) = $0 { paste } else { nil } }
        #expect(parts.map(\.sequence) == parts.indices.map { UInt64($0) + 1 })
        #expect(parts.count == 10)
        #expect(parts.allSatisfy { InputPacer.jsonBytes($0.text) <= InputPacer.partBudget })
        link.close()
    }

    @Test func anEventsLinkSendsNoInputAndGetsNoScreen() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(.events, output: false, into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { messages(updates.all).contains { if case .state = $0 { true } else { false } } })
        fake.push(agent: .working)
        #expect(await eventually { messages(updates.all).contains { if case .event = $0 { true } else { false } } })
        #expect(!messages(updates.all).contains { if case .snapshot = $0 { true } else { false } })
        link.close()
    }

    @Test func aMissingSocketEndsTheLinkWithTheReason() async throws {
        let test = try TestRuntime()
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: test.runtime.path + "/00000000.sock")
        #expect(await eventually { !updates.all.isEmpty })
        #expect(updates.all == [.ended(.failed(.connect(ENOENT)))])
    }

    @Test func aPathTooLongForASocketIsRefused() async throws {
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: "/" + String(repeating: "x", count: 200))
        #expect(await eventually { !updates.all.isEmpty })
        #expect(updates.all == [.ended(.failed(.pathTooLong))])
    }

    @Test func aHelperThatDiesEndsTheLink() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { !messages(updates.all).isEmpty })
        fake.kill()
        #expect(await eventually { updates.all.last == .ended(.closedByPeer) })
    }

    @Test func closingDisconnectsAndDeliversNothingMore() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { !messages(updates.all).isEmpty })
        link.close()
        #expect(await eventually { fake.log.contains(.disconnected(1)) })
        let seen = updates.all.count
        fake.emit("after")
        try await Task.sleep(for: .milliseconds(50))
        #expect(updates.all.count == seen)
    }

    @Test func finishingWritesTheLastMessageThenCloses() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(into: updates)
        link.open(socketPath: fake.socketPath)
        link.finish(with: .close)
        #expect(await eventually { fake.log.contains(.close(1)) })
        #expect(fake.log.firstIndex(of: .hello(1, .interactive)) ?? 9 < fake.log.firstIndex(of: .close(1)) ?? 0)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!updates.all.contains { if case .ended = $0 { true } else { false } })
    }

    @Test func aFinishThatReportsItsEndHearsTheHelperHangUpAndNothingElse() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        let updates = Recorder<HelperLink.Update>()
        let link = link(.events, output: false, into: updates)
        link.open(socketPath: fake.socketPath)
        // The helper answers as soon as the link is open, and a finish made at once can land after that answer was
        // read. Only what comes after the finish is promised to be nothing, so the answer is let in first.
        #expect(await eventually { messages(updates.all).contains { if case .state = $0 { true } else { false } } })
        let heard = updates.all.count
        link.finish(with: .close, reportingEnd: true)
        #expect(await eventually { updates.all.count > heard })
        #expect(fake.log.contains(.close(1)))
        try await Task.sleep(for: .milliseconds(50))
        #expect(Array(updates.all.dropFirst(heard)) == [.ended(.closedByPeer)])
    }

    @Test func aFinishThatReportsItsEndHearsWhenNothingAnswers() async throws {
        let test = try TestRuntime()
        let updates = Recorder<HelperLink.Update>()
        let link = link(.events, output: false, into: updates)
        link.finish(with: .close, reportingEnd: true)
        link.open(socketPath: test.runtime.path + "/00000000.sock")
        #expect(await eventually { !updates.all.isEmpty })
        #expect(updates.all == [.ended(.failed(.connect(ENOENT)))])
    }

    @Test func outputStopsBeingReadUntilTheMainThreadReturnsCredit() async throws {
        let test = try TestRuntime()
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp", screen: "")
        let updates = Recorder<HelperLink.Update>()
        let link = link(highWater: 64 << 10, into: updates)
        link.open(socketPath: fake.socketPath)
        #expect(await eventually { messages(updates.all).contains { if case .snapshot = $0 { true } else { false } } })
        let total = 2 << 20
        let writer = Task.detached { fake.emit(String(repeating: "x", count: total)) }
        try await Task.sleep(for: .milliseconds(200))
        let early = output(updates.all).count
        #expect(early > 0)
        #expect(early < total / 2)
        var credited = 0
        #expect(await eventually(timeout: .seconds(10)) {
            let delivered = output(updates.all).count
            if delivered > credited {
                link.consumed(delivered - credited)
                credited = delivered
            }
            return delivered == total
        })
        _ = await writer.value
        link.close()
    }
}

extension HelperLink.Update: Equatable {
    public static func == (lhs: HelperLink.Update, rhs: HelperLink.Update) -> Bool {
        switch (lhs, rhs) {
        case (.received(let a, let x), .received(let b, let y)): a == b && x == y
        case (.unsafePaste, .unsafePaste): true
        case (.ended(let a), .ended(let b)): a == b
        default: false
        }
    }
}
