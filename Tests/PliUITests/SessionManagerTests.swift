import Darwin
import Foundation
import PliProtocol
import PliState
import PliTerminal
@testable import PliUI
import Testing

@MainActor
final class ObserverLog: SessionObserver {
    var canvasChanges = 0
    var mirrorChanges: [SessionID] = []
    var updates: [SessionID] = []
    var holds: [(SessionID, Bool)] = []
    var pasteQuestions: [SessionID] = []
    var sessionChanges: [SessionID] = []
    var onCanvasChange: (() -> Void)?

    func canvasDidChange() {
        canvasChanges += 1
        onCanvasChange?()
    }
    func sessionDidChange(_ id: SessionID) { sessionChanges.append(id) }
    func mirrorDidChange(_ id: SessionID) { mirrorChanges.append(id) }
    func mirrorDidUpdate(_ id: SessionID) { updates.append(id) }
    func mirror(_ id: SessionID, didHoldRendering held: Bool) { holds.append((id, held)) }
    func sessionAsksAboutUnsafePaste(_ id: SessionID) { pasteQuestions.append(id) }
}

@MainActor
final class Harness {
    let test: TestRuntime
    let manager: SessionManager
    let observer = ObserverLog()

    // A save already queued would otherwise land after the test folder is gone and bring it back.
    isolated deinit {
        manager.waitForSaves()
    }

    init(
        test: TestRuntime? = nil, helper: URL? = nil, home: String = "/tmp", extraEnvironment: [String: String] = [:],
        loginShell: String? = nil, claudeSessions: ClaudeSessions = ClaudeSessions()
    ) throws {
        let test = try test ?? TestRuntime()
        self.test = test
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: helper, build: "pli test",
            processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": home].merging(extraEnvironment) { $1 },
            home: home, locale: "en_US", loginShell: loginShell, saveDelay: .milliseconds(20))
        manager = SessionManager(environment: environment, claudeSessions: claudeSessions)
        manager.observer = observer
    }

    var store: StateStore { StateStore(directory: test.support) }

    func screen(_ id: SessionID) -> String? { try? manager.terminal(for: id)?.screenText() }
}

private func record(_ id: SessionID, kind: SessionKind = .shell, name: String = "work") -> SessionRecord {
    SessionRecord(id: id, kind: kind, worktree: "/tmp", repository: "/tmp", name: name, created: Timestamp(milliseconds: 1))
}

private func leafSize() throws -> TerminalSize { try gridSize(40, 10, cell: (16, 31)) }

private func failed(_ status: SessionStatus?) -> Bool {
    if case .failed? = status { true } else { false }
}

private func heardClose(_ fake: FakeHelper) -> Bool {
    fake.log.contains { if case .close = $0 { true } else { false } }
}

@MainActor @Suite struct SessionManagerTests {
    @Test func aRoomThisBuildDoesNotOfferKeepsItsFramesAndFields() throws {
        let harness = try Harness()
        let mine = SessionID(), elsewhere = SessionID()
        var kept = record(elsewhere)
        kept.room = Room("elsewhere")
        kept.extras = ["chosen": .object(["id": .string("m"), "name": .string("M")])]
        try harness.store.save(AppState(canvas: [mine, elsewhere], sessions: [record(mine), kept], parked: []))
        harness.manager.start()
        #expect(harness.manager.canvas.leaves == [mine], "a room this build does not offer never comes on screen")
        #expect(harness.manager.record(for: elsewhere) == nil)
        harness.manager.saveNow()
        harness.manager.waitForSaves()
        guard case .loaded(let state) = try harness.store.load() else {
            Issue.record("the state did not load")
            return
        }
        #expect(state.sessions.first { $0.id == elsewhere } == kept, "written back as it was read")
        #expect(state.canvas.contains(elsewhere))
    }

    @Test func aFileFromBeforeKeptRoomsShowsItsFramesInPersonal() throws {
        let harness = try Harness()
        let old = SessionID()
        var frame = record(old)
        frame.room = Room("old-work")
        var object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppState(room: Room("old-work"), canvas: [old], sessions: [frame])))
                as? [String: Any])
        object["format"] = nil
        try FileManager.default.createDirectory(at: harness.test.support, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: harness.test.support.appending(path: "state.json"))
        harness.manager.start()
        #expect(harness.manager.room == .personal)
        #expect(harness.manager.canvas.leaves == [old], "a frame 0.5.1 showed in Personal still shows there")
    }

    @Test func roomNamesComeBackAtLaunch() throws {
        let harness = try Harness()
        try harness.store.save(AppState(roomNames: [.work: "Studio"]))
        harness.manager.start()
        #expect(harness.manager.roomName(.work) == "Studio")
    }

    @Test func aLiveHelperIsReattachedAndItsScreenRebuilt() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "fake$ ")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == [fake.session])
        #expect(await eventually { harness.screen(fake.session) == "fake$" })
        #expect(harness.manager.status(for: fake.session) == .live)
        #expect(fake.log.contains(.hello(1, .interactive)))
        #expect(harness.observer.mirrorChanges.contains(fake.session))
    }

    @Test func sessionsWithoutAHelperComeBackWhereTheyWereAndOnlyTheParkedOnesWait() throws {
        let harness = try Harness()
        let a = SessionID(), b = SessionID(), c = SessionID()
        try harness.store.save(AppState(
            canvas: [a, b], sessions: [record(a), record(b, kind: .claude(session: UUID())), record(c)], parked: [c]))
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == [a, b], "after a reboot the saved canvas comes back in its order")
        #expect(harness.manager.canvas.parkedFrames == [c])
        #expect(harness.manager.status(for: a) != .dormant, "a frame on screen starts at once")
        #expect(harness.manager.status(for: b) != .dormant)
        #expect(harness.manager.status(for: c) == .dormant, "a parked frame starts when it comes on canvas")
    }

    @Test func aLiveHelperMissingFromTheStateIsAdopted() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, kind: .claude(session: UUID()), worktree: "/tmp/adopted")
        harness.manager.start()
        #expect(harness.manager.canvas.onCanvas == [fake.session])
        #expect(harness.manager.record(for: fake.session)?.name == "adopted")
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
    }

    @Test func anAdoptedSessionIsSavedWithoutWaitingForAnotherChange() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, kind: .claude(session: UUID()), worktree: "/tmp/adopted")
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        #expect(await eventually { (try? harness.store.load().state.sessions.map(\.id)) == [fake.session] },
                "a crash before the next structural change must not lose the adopted record")
        #expect((try? harness.store.load().state.canvas) == [fake.session])
    }

    @Test func goingOffCanvasDropsTheMirrorAndKeepsOnlyEvents() async throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "one$ ")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "two$ ")
        try harness.store.save(AppState(canvas: [one.session, two.session], sessions: [record(one.session), record(two.session)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(two.session) == "two$" })
        harness.manager.setCap(1)
        #expect(harness.manager.canvas.onCanvas == [one.session])
        #expect(harness.manager.terminal(for: two.session) == nil)
        #expect(await eventually { two.log.contains(.disconnected(1)) && two.log.contains(.attach(2, Attach(output: false, formats: []))) })
        #expect(two.log.contains(.hello(2, .events)))
        two.push(agent: .working)
        #expect(await eventually { harness.manager.record(for: two.session)?.agent == .working })
        #expect(harness.manager.terminal(for: two.session) == nil)
    }

    @Test func comingBackReattachesWithAFreshSnapshot() async throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "one$ ")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "two$ ")
        try harness.store.save(AppState(canvas: [one.session, two.session], sessions: [record(one.session), record(two.session)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(two.session) == "two$" })
        harness.manager.setCap(1)
        #expect(await eventually { two.log.contains(.hello(2, .events)) })
        two.emit("while away")
        harness.manager.activate(two.session)
        #expect(harness.manager.canvas.onCanvas == [two.session])
        #expect(harness.manager.canvas.offCanvas.first == one.session)
        #expect(await eventually { harness.screen(two.session) == "two$ while away" })
        #expect(two.log.contains(.hello(3, .interactive)))
        #expect(await eventually { one.log.contains(.hello(2, .events)) })
        #expect(harness.manager.terminal(for: one.session) == nil)
    }

    @Test func typingGoesOutAsKeysAndTheEchoDraws() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "$ ")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(fake.session) == "$" })
        let drawn = harness.observer.updates.count
        harness.manager.send(.key(KeyInput(sequence: 0, key: Key.l.rawValue, action: .press, text: "l")), to: fake.session)
        harness.manager.send(.key(KeyInput(sequence: 0, key: Key.s.rawValue, action: .press, text: "s")), to: fake.session)
        #expect(await eventually { harness.screen(fake.session) == "$ ls" })
        #expect(fake.log.contains(.key(1, KeyInput(sequence: 2, key: Key.s.rawValue, action: .press, text: "s"))))
        #expect(harness.observer.updates.count > drawn)
    }

    @Test func anUnsafePasteAsksTheObserverAndTheAnswerReachesTheHelper() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "$ ")
        fake.refuseUnsafePastes()
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(fake.session) == "$" })
        harness.manager.send(.paste(text: "make\n", source: .clipboard), to: fake.session)
        #expect(await eventually { harness.observer.pasteQuestions == [fake.session] })
        harness.manager.answerUnsafePaste(fake.session, allow: true)
        #expect(await eventually {
            fake.log.contains { if case .paste(_, let paste) = $0 { paste.allowUnsafe } else { false } }
        })
    }

    @Test func aPasteLargerThanTheSocketReachesTheHelperWhole() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.terminal(for: fake.session) != nil })
        let paste = [UInt8](repeating: 0x61, count: 9 << 20)
        harness.manager.send(.paste(text: String(decoding: paste, as: UTF8.self), source: .clipboard), to: fake.session)
        let heard = { fake.log.reduce(0) { total, entry in if case .paste(_, let part) = entry { total + part.text.utf8.count } else { total } } }
        #expect(await eventually(timeout: .seconds(20)) {
            heard() == paste.count || harness.manager.status(for: fake.session) != .live
        })
        #expect(harness.manager.status(for: fake.session) == .live)
        #expect(heard() == paste.count)
    }

    @Test func aResizeIsSentOncePerChangeAndTheMirrorFollows() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        let size = try leafSize()
        harness.manager.setSize(size, for: fake.session)
        #expect(await eventually { harness.manager.terminal(for: fake.session)?.columns == 40 })
        harness.manager.setSize(size, for: fake.session)
        let bigger = try gridSize(50, 12, cell: (16, 31))
        harness.manager.setSize(bigger, for: fake.session)
        #expect(await eventually { fake.count { if case .resize = $0 { true } else { false } } == 2 })
        #expect(fake.log.contains(.resize(1, size)))
        #expect(fake.log.contains(.resize(1, bigger)))
        #expect(harness.manager.terminal(for: fake.session)?.rows == 12)
    }

    /// SPEC 8.2: a screen restored from a snapshot taken inside a program's update keeps its hold when it takes the
    /// leaf's grid, which libghostty-vt's resize would end, and the program's own end of the update releases it.
    @Test func aScreenRestoredInsideAProgramsUpdateKeepsItsHoldAtTheLeafsGrid() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(
            runtime: harness.test.runtime, worktree: "/tmp", screen: "$ \u{1b}[?2026hhalf", size: try gridSize(40, 10, cell: (16, 31)))
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        harness.manager.setSize(try gridSize(50, 12, cell: (16, 31)), for: fake.session)
        #expect(await eventually { harness.manager.terminal(for: fake.session) != nil })
        let terminal = try #require(harness.manager.terminal(for: fake.session))
        #expect(terminal.columns == 50)
        #expect(terminal.isEnabled(.synchronizedOutput))
        #expect(harness.observer.holds.isEmpty)
        fake.emit(" rest\u{1b}[?2026l")
        #expect(await eventually { harness.observer.holds.map(\.1) == [false] })
        #expect(!terminal.isEnabled(.synchronizedOutput))
        #expect(harness.screen(fake.session) == "$ half rest")
    }

    @Test func aGridSentBeforeTheHelpersStateIsNotSentAgain() async throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [one.session, two.session], sessions: [record(one.session), record(two.session)]))
        harness.manager.start()
        let small = try leafSize()
        harness.manager.setSize(small, for: two.session)
        #expect(await eventually { two.log.contains(.resize(1, small)) })
        harness.manager.setCap(1)
        #expect(await eventually { two.log.contains(.hello(2, .events)) })
        harness.manager.activate(two.session)
        let large = try gridSize(90, 30, cell: (16, 31))
        harness.manager.setSize(large, for: two.session)
        #expect(await eventually { two.log.contains(.resize(3, large)) && harness.manager.terminal(for: two.session) != nil })
        try await Task.sleep(for: .milliseconds(100))
        #expect(two.count { if case .resize(3, _) = $0 { true } else { false } } == 1)
        #expect(harness.manager.terminal(for: two.session)?.columns == 90)
    }

    @Test func closingSendsCloseAndForgetsTheSession() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        harness.manager.close(fake.session)
        #expect(harness.manager.status(for: fake.session) == nil)
        #expect(harness.manager.canvas.leaves.isEmpty)
        #expect(await eventually { fake.log.contains(.close(1)) })
        harness.manager.flushSave()
        #expect(try harness.store.load().state.sessions.isEmpty)
    }

    @Test func closingAFailedLeafWhoseHelperLivesEndsItsSession() async throws {
        let test = try TestRuntime()
        let harness = try Harness(test: test)
        let fake = try FakeHelper(runtime: test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        fake.breakFraming()
        #expect(await eventually { failed(harness.manager.status(for: fake.session)) })
        harness.manager.close(fake.session)
        #expect(await eventually { heardClose(fake) })
        harness.manager.flushSave()
        let relaunch = try Harness(test: test)
        relaunch.manager.start()
        #expect(relaunch.manager.canvas.leaves.isEmpty)
    }

    @Test func restartingAFailedLeafWhoseHelperLivesReattachesToIt() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "kept$ ")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        fake.breakFraming()
        #expect(await eventually { failed(harness.manager.status(for: fake.session)) })
        harness.manager.restart(fake.session)
        #expect(harness.manager.status(for: fake.session) == .connecting)
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        #expect(fake.log.contains(.hello(2, .interactive)))
        fake.emit("more")
        #expect(await eventually { harness.screen(fake.session) == "kept$ more" })
    }

    @Test func restartingAFailedLeafWhoseHelperHasGoneStartsANewOne() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        fake.breakFraming()
        #expect(await eventually { failed(harness.manager.status(for: fake.session)) })
        fake.kill()
        harness.manager.restart(fake.session)
        #expect(await eventually { harness.manager.status(for: fake.session) == .failed(.noHelper) })
        #expect(harness.manager.canvas.onCanvas == [fake.session])
    }

    @Test func aSavedSessionWhoseInfoFileWasClearedReconnectsThroughItsSocket() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "kept$ ", writeInfo: false)
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(harness.manager.status(for: fake.session) == .connecting)
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        #expect(await eventually { harness.screen(fake.session) == "kept$" })
    }

    @Test func aSocketNothingAnswersOnLeavesTheSessionDormant() throws {
        let harness = try Harness()
        let id = SessionID()
        let path = try harness.test.runtime.socketPath(for: id)
        #expect(FileManager.default.createFile(atPath: path, contents: nil))
        #expect(!SessionManager.answers(path))
        #expect(!SessionManager.answers(harness.test.runtime.path + "/missing.sock"))
    }

    @Test func aHelperThatNamesAnotherSessionIsNeverClosed() async throws {
        let test = try TestRuntime()
        let harness = try Harness(test: test)
        let other = try FakeHelper(runtime: test.runtime, worktree: "/tmp", writeInfo: false)
        let id = SessionID()
        #expect(symlink(other.socketPath, try test.runtime.socketPath(for: id)) == 0)
        let info = HelperInfo(
            pid: getpid(), version: Wire.major, build: "fake", session: id, kind: .shell, worktree: "/tmp", started: .now())
        try JSONEncoder().encode(info).write(to: URL(fileURLWithPath: test.runtime.infoPath(for: id)))
        try harness.store.save(AppState(canvas: [id], sessions: [record(id)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: id) == .failed(.wrongSession(other.session)) })
        harness.manager.close(id)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!heardClose(other))
    }

    @Test func closingABusyLeafAsksFirstWithTheProgramName() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: fake.session) == .live })
        #expect(harness.manager.confirmationNeeded(toClose: fake.session) == nil)
        fake.push(agent: .working, foreground: "vim")
        #expect(await eventually { harness.manager.record(for: fake.session)?.agent == .working })
        #expect(harness.manager.confirmationNeeded(toClose: fake.session) == "a program")
    }

    @Test func aHelperThatDiesLeavesTheLeafWithAnExitMark() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(fake.session) == "fake$" })
        fake.kill()
        #expect(await eventually { harness.manager.status(for: fake.session) == .exited(nil) })
        #expect(harness.manager.canvas.onCanvas == [fake.session])
        #expect(harness.manager.mark(for: fake.session) == .dash)
        #expect(harness.screen(fake.session) == "fake$")
    }

    @Test func aFinishedLeafIsAcknowledgedWhenItBecomesActive() async throws {
        let harness = try Harness()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [one.session, two.session], sessions: [record(one.session), record(two.session)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: two.session) == .live })
        two.push(agent: .done(seen: false))
        #expect(await eventually { harness.manager.record(for: two.session)?.agent == .done(seen: false) })
        #expect(harness.manager.activate(number: 2))
        #expect(harness.manager.canvas.active == two.session)
        #expect(await eventually { two.log.contains(.ack(1, 1)) })
        #expect(!harness.manager.activate(number: 7))
    }

    @Test func theCanvasAndRecordsSurviveARelaunch() async throws {
        let test = try TestRuntime()
        let a = SessionID(), b = SessionID(), c = SessionID()
        let first = try Harness(test: test)
        try first.store.save(AppState(
            favorites: [Favorite(worktree: "/tmp", repository: "/tmp")],
            canvas: [], sessions: [record(a, name: "a"), record(b, name: "b"), record(c, kind: .claude(session: UUID()), name: "c")]))
        first.manager.start()
        first.manager.setCap(3)
        first.manager.flushSave()
        let saved = try first.store.load().state
        #expect(saved.sessions.map(\.id) == [a, b, c])
        #expect(saved.favorites == [Favorite(worktree: "/tmp", repository: "/tmp")])
        #expect(saved.room == .personal)
        let second = try Harness(test: test)
        second.manager.start()
        #expect(second.manager.canvas.leaves == [a, b, c])
        #expect(second.manager.canvas.parkedFrames.isEmpty, "a frame with no helper keeps its place")
        #expect(second.manager.record(for: c)?.name == "c")
    }

    @Test func paletteUseSurvivesTheAppsLoadAndSave() throws {
        let harness = try Harness()
        var state = AppState(favorites: [Favorite(worktree: "/tmp", repository: "/tmp")])
        state.palette = [
            "New Frame": PaletteUse(weight: 2.5, lastUse: Timestamp.now()),
            "/tmp": PaletteUse(weight: 0.5, lastUse: Timestamp(Date(timeIntervalSinceNow: -86_400))),
        ]
        try harness.store.save(state)
        harness.manager.start()
        harness.manager.flushSave()
        let saved = try harness.store.load().state
        #expect(saved.favorites == state.favorites)
        #expect(saved.palette == state.palette)
    }

    @Test func structuralChangesAreSavedAfterAQuietPause() async throws {
        let harness = try Harness()
        let a = SessionID(), b = SessionID()
        let one = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: a)
        let two = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: b)
        try harness.store.save(AppState(canvas: [a, b], sessions: [record(a), record(b)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: b) == .live })
        harness.manager.activate(b)
        #expect(await eventually { (try? harness.store.load().state.canvas) == [b, a] })
        _ = (one, two)
    }
}

@MainActor @Suite struct SessionSpawnTests {
    /// A helper's stand-in that keeps its spec and holds its readiness until the test makes the flag, then lives until
    /// the test's folder goes, so no clock decides when it exits. A helper starts with no environment of its own, so the
    /// paths are written into the script.
    private static func readyBody(specOut: String, ready: String) -> String {
        """
        #!/bin/sh
        cat > '\(specOut)'
        while [ ! -e '\(ready)' ] && [ -e "$0" ]; do sleep 0.01; done
        exec 1>&-
        while [ -e "$0" ]; do sleep 0.05; done
        """
    }

    private func standIn(_ test: TestRuntime, body: String) throws -> URL {
        let url = test.base.appendingPathComponent("stand-in.sh")
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func spawnHarness(body: ((String, String) -> String)? = nil) throws -> (Harness, String, String) {
        let test = try TestRuntime()
        let specOut = test.base.appendingPathComponent("spec.json").path
        let ready = test.base.appendingPathComponent("ready").path
        let script = (body ?? Self.readyBody)(specOut, ready)
        let harness = try Harness(test: test, helper: try standIn(test, body: script))
        return (harness, specOut, ready)
    }

    private func spec(at path: String) -> LaunchSpec? {
        guard let data = FileManager.default.contents(atPath: path), !data.isEmpty else { return nil }
        return try? LaunchSpec(json: Array(data))
    }

    @Test func aNewLeafStartsAHelperWithItsSizeAndAttaches() async throws {
        let (harness, specOut, ready) = try spawnHarness()
        harness.manager.start()
        let manager = harness.manager
        let size = try leafSize()
        harness.observer.onCanvasChange = {
            for id in manager.canvas.onCanvas { manager.setSize(size, for: id) }
        }
        let id = harness.manager.openLeaf(.shell)
        #expect(harness.manager.status(for: id) == .starting)
        #expect(await eventually { spec(at: specOut) != nil })
        let launched = try #require(spec(at: specOut))
        #expect(launched.session == id)
        #expect(launched.size == size)
        #expect(launched.kind == .shell)
        #expect(launched.name == "")
        let environment = try #require(launched.environment)
        #expect(environment["HOME"] == "/tmp")
        #expect(RuntimeDirectory.default(environment: environment) == harness.test.runtime)
        #expect(environment["TERM_PROGRAM"] == nil)
        let fake = try FakeHelper(
            runtime: harness.test.runtime, kind: launched.sessionKind, worktree: launched.worktree, session: id, screen: "new$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { harness.screen(id) == "new$" })
        #expect(harness.manager.status(for: id) == .live)
        #expect(fake.log.contains(.hello(1, .interactive)))
        let installed = try FileManager.default.contentsOfDirectory(atPath: harness.test.support.appendingPathComponent("helpers").path)
        #expect(installed.count == 1)
    }

    @Test func aClaudeLeafOpensInTheActiveLeafsWorktree() async throws {
        let (harness, specOut, _) = try spawnHarness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        var base = record(fake.session)
        base.worktree = "/private/tmp"
        try harness.store.save(AppState(canvas: [fake.session], sessions: [base]))
        harness.manager.start()
        let id = harness.manager.openLeaf(.claude)
        #expect(harness.manager.canvas.onCanvas == [id, fake.session])
        #expect(await eventually { spec(at: specOut) != nil })
        let launched = try #require(spec(at: specOut))
        #expect(launched.worktree == "/private/tmp")
        #expect(launched.kind == .claude)
        #expect(launched.claudeSession != nil)
        #expect(!launched.resume)
        #expect(launched.sessionKind == harness.manager.record(for: id)?.kind)
    }

    @Test func aStaleInfoFileWithNobodyListeningStartsTheFrameAgainInItsPlace() async throws {
        let (harness, specOut, _) = try spawnHarness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        unlink(fake.socketPath)
        harness.manager.start()
        #expect(await eventually { spec(at: specOut)?.session == fake.session })
        #expect(harness.manager.canvas.onCanvas == [fake.session])
    }

    @Test func aParkedClaudeLeafResumesOnlyWhenOpened() async throws {
        let (harness, specOut, _) = try spawnHarness()
        let id = SessionID()
        let claude = UUID()
        try harness.store.save(AppState(sessions: [record(id, kind: .claude(session: claude))], parked: [id]))
        harness.manager.start()
        try await Task.sleep(for: .milliseconds(100))
        #expect(spec(at: specOut) == nil)
        harness.manager.activate(id)
        #expect(harness.manager.canvas.active == id)
        #expect(await eventually { spec(at: specOut) != nil })
        #expect(spec(at: specOut)?.claudeSession == claude)
        #expect(spec(at: specOut)?.resume == true)
    }

    @Test func anExitedLeafRestartedBeforeItsOldHelperHangsUpAttachesTheNewOne() async throws {
        let (harness, specOut, ready) = try spawnHarness()
        let old = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "old$ ")
        let id = old.session
        try harness.store.save(AppState(canvas: [id], sessions: [record(id)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: id) == .live })
        old.push(agent: .exited(.code(0)))
        #expect(await eventually { harness.manager.status(for: id) == .exited(.code(0)) })
        harness.manager.restart(id)
        #expect(harness.manager.status(for: id) == .starting)
        old.kill()
        #expect(await eventually { spec(at: specOut) != nil })
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.manager.status(for: id) == .starting)
        let new = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: id, screen: "new$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { harness.screen(id) == "new$" })
        #expect(new.log.contains(.hello(1, .interactive)))
    }

    /// The real helper stays up after its program exits, so Return ends it with Close and starts the next helper only
    /// once it hangs up, or the next would find its socket taken. Keys typed meanwhile go to the new program.
    @Test func anExitedLeafWhoseHelperStaysUpEndsItBeforeTheNextStarts() async throws {
        let (harness, specOut, ready) = try spawnHarness()
        let old = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "old$ ")
        let id = old.session
        try harness.store.save(AppState(canvas: [id], sessions: [record(id)]))
        harness.manager.start()
        #expect(await eventually { harness.manager.status(for: id) == .live })
        old.push(agent: .exited(.code(0)))
        #expect(await eventually { harness.manager.status(for: id) == .exited(.code(0)) })
        harness.manager.restart(id)
        #expect(harness.manager.status(for: id) == .starting)
        harness.manager.send(.key(KeyInput(sequence: 0, key: Key.l.rawValue, action: .press, text: "l")), to: id)
        #expect(await eventually { spec(at: specOut) != nil })
        #expect(heardClose(old))
        #expect(!FileManager.default.fileExists(atPath: old.socketPath))
        let new = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: id, screen: "new$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { harness.screen(id) == "new$ l" })
        #expect(new.log.contains(.key(1, KeyInput(sequence: 1, key: Key.l.rawValue, action: .press, text: "l"))))
        #expect(harness.manager.status(for: id) == .live)
    }

    /// The last helper this app started exits after the session has moved on to the next, and its exit must not
    /// mark the next start failed.
    @Test func theLastHelpersExitLeavesTheNextStartAlone() async throws {
        let (harness, specOut, ready) = try spawnHarness { specOut, ready in
            """
            #!/bin/sh
            cat > '\(specOut)'
            echo $$ > '\(ready).pid'
            while [ ! -e '\(ready)' ] && [ -e "$0" ]; do sleep 0.01; done
            exec 1>&-
            while [ ! -e '\(ready).release.'$$ ] && [ -e "$0" ]; do sleep 0.01; done
            """
        }
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell)
        #expect(await eventually { spec(at: specOut) != nil })
        let first = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: id, screen: "first$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { harness.manager.status(for: id) == .live })
        let firstProcess = try #require(
            Int32(String(decoding: FileManager.default.contents(atPath: ready + ".pid") ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)))
        try FileManager.default.removeItem(atPath: ready)
        try FileManager.default.removeItem(atPath: specOut)
        first.push(agent: .exited(.code(0)))
        #expect(await eventually { harness.manager.status(for: id) == .exited(.code(0)) })
        harness.manager.restart(id)
        #expect(await eventually { spec(at: specOut) != nil })
        // The first start's process ends now, after the session has moved on to the second.
        FileManager.default.createFile(atPath: ready + ".release.\(firstProcess)", contents: nil)
        #expect(await eventually { !isRunning(firstProcess) })
        #expect(harness.manager.status(for: id) == .starting)
        let second = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: id, screen: "second$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { harness.screen(id) == "second$" })
        #expect(harness.manager.status(for: id) == .live)
        _ = second
    }

    @Test func keysAndPastesTypedWhileANewLeafStartsReachItsHelperInOrder() async throws {
        let (harness, specOut, ready) = try spawnHarness()
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell)
        #expect(harness.manager.status(for: id) == .starting)
        harness.manager.send(.key(KeyInput(sequence: 0, key: Key.l.rawValue, action: .press, text: "l")), to: id)
        harness.manager.send(.paste(text: "s -a", source: .clipboard), to: id)
        harness.manager.send(.key(KeyInput(sequence: 0, key: Key.enter.rawValue, action: .press)), to: id)
        #expect(await eventually { spec(at: specOut) != nil })
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: id, screen: "$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { harness.screen(id) == "$ ls -a" })
        #expect(fake.log.filter { if case .key = $0 { true } else if case .paste = $0 { true } else { false } } == [
            .key(1, KeyInput(sequence: 1, key: Key.l.rawValue, action: .press, text: "l")),
            .paste(1, PasteInput(sequence: 2, text: "s -a", source: .clipboard)),
            .key(1, KeyInput(sequence: 3, key: Key.enter.rawValue, action: .press)),
        ])
    }

    /// A leaf that leaves the canvas before its helper is up still owes its program what was typed into it.
    @Test func keysTypedIntoALeafThatLeavesTheCanvasWhileItStartsStillReachItsHelper() async throws {
        let (harness, specOut, ready) = try spawnHarness()
        let other = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "other$ ")
        try harness.store.save(AppState(canvas: [other.session], sessions: [record(other.session)]))
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell)
        harness.manager.send(.key(KeyInput(sequence: 0, key: Key.x.rawValue, action: .press, text: "x")), to: id)
        harness.manager.activate(other.session)
        harness.manager.setCap(1)
        #expect(harness.manager.canvas.onCanvas == [other.session])
        #expect(await eventually { spec(at: specOut) != nil })
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", session: id, screen: "$ ")
        FileManager.default.createFile(atPath: ready, contents: nil)
        #expect(await eventually { fake.log.contains { if case .hello(_, .events) = $0 { true } else { false } } })
        #expect(await eventually {
            fake.log.contains { if case .key(_, let key) = $0 { key.text == "x" && key.sequence == 1 } else { false } }
        })
        let carrier = fake.log.compactMap { if case .key(let peer, _) = $0 { peer } else { nil } }.first
        #expect(carrier.map { fake.log.contains(.hello($0, .interactive)) } == true)
        #expect(await eventually { carrier.map { fake.log.contains(.disconnected($0)) } == true })
        #expect(harness.manager.terminal(for: id) == nil)
    }

    /// The stand-in handles both signals before it reads the spec, so a signal that lands while it is still reading
    /// is held until it has, never taken by the default action. It then waits for a signal with no time limit of
    /// its own, since under load the test can reach `close` many seconds after the spec appeared, and a stand-in that
    /// had run out its time by then would have nothing to hear. It ends if the test process goes first.
    @Test func closingAStartingLeafAsksItsHelperToEndItsSession() async throws {
        let (harness, specOut, ready) = try spawnHarness { specOut, ready in
            """
            #!/bin/sh
            owner=$PPID
            trap "echo TERM > '\(ready)'; exit 0" TERM
            trap "echo HUP > '\(ready)'; exit 0" HUP
            cat > '\(specOut)'
            while kill -0 $owner 2>/dev/null; do sleep 0.02; done
            """
        }
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell)
        #expect(await eventually { spec(at: specOut) != nil })
        harness.manager.close(id)
        let heard = { FileManager.default.contents(atPath: ready).map { String(decoding: $0, as: UTF8.self) } }
        #expect(await eventually { heard() == "TERM\n" })
    }

    @Test func aHelperThatCannotStartMarksTheLeafFailed() async throws {
        let harness = try Harness(helper: URL(fileURLWithPath: "/nonexistent/pli-helper"))
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell)
        #expect(await eventually {
            if case .failed = harness.manager.status(for: id) { true } else { false }
        })
    }

    @Test func noBundledHelperIsAFailureNotACrash() async throws {
        let harness = try Harness(helper: nil)
        harness.manager.start()
        let id = harness.manager.openLeaf(.shell)
        #expect(await eventually { harness.manager.status(for: id) == .failed(.noHelper) })
    }
}
