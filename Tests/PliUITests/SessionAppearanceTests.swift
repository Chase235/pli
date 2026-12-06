import Foundation
import PliDesign
import PliProtocol
import PliState
import PliTerminal
@testable import PliUI
import Testing

/// The colors a helper answers with are its room's (SPEC 11.13): they go over every link when it opens, each mirror takes
/// its room's palette, and a frame keeps them for its life, whichever room is on screen.
@MainActor @Suite struct SessionAppearanceTests {
    private func record(_ id: SessionID, room: Room = .personal) -> SessionRecord {
        SessionRecord(id: id, kind: .shell, worktree: "/tmp", repository: "/tmp", name: "work", created: Timestamp(milliseconds: 1), room: room)
    }

    private func colors(_ fake: FakeHelper) -> [TerminalColors] {
        fake.log.compactMap { entry in
            if case .appearance(_, let colors) = entry { colors } else { nil }
        }
    }

    private func answer(_ terminal: Terminal?, _ query: String) -> String {
        var replies: [UInt8] = []
        terminal?.onWritePTY = { replies.append(contentsOf: $0) }
        terminal?.write(query)
        terminal?.onWritePTY = nil
        return String(decoding: replies, as: UTF8.self)
    }

    @Test func aLinkSendsItsRoomsColorsRightAfterItsAttach() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "one$ ")
        try harness.store.save(AppState(room: .work, canvas: [fake.session], sessions: [record(fake.session, room: .work)]))
        harness.manager.start()
        #expect(await eventually { !colors(fake).isEmpty })
        #expect(colors(fake) == [Appearance.day.terminalColors])
        let order = fake.log.compactMap { entry -> String? in
            switch entry {
            case .hello: "hello"
            case .attach: "attach"
            case .appearance: "appearance"
            default: nil
            }
        }
        #expect(order == ["hello", "attach", "appearance"])
    }

    @Test func eachRoomsHelpersKeepTheirColorsAcrossASwitch() async throws {
        let harness = try Harness()
        let personal = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "one$ ")
        let work = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "two$ ")
        try harness.store.save(AppState(
            canvas: [personal.session, work.session], sessions: [record(personal.session), record(work.session, room: .work)]))
        harness.manager.start()
        #expect(await eventually { colors(personal).count == 1 && colors(work).count == 1 })
        #expect(colors(personal) == [Appearance.graphite.terminalColors])
        #expect(colors(work) == [Appearance.day.terminalColors], "a hidden room's helper answers in its own palette")
        harness.manager.setRoom(.work)
        harness.manager.setRoom(.personal)
        harness.manager.setRoom(.work)
        #expect(await eventually { work.log.contains { if case .hello(_, .interactive) = $0 { true } else { false } } })
        try await Task.sleep(for: .milliseconds(100))
        #expect(Set(colors(personal)) == [Appearance.graphite.terminalColors])
        #expect(Set(colors(work)) == [Appearance.day.terminalColors])
    }

    @Test func aMirrorAnswersInItsRoomsPalette() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "one$ ")
        try harness.store.save(AppState(room: .work, canvas: [fake.session], sessions: [record(fake.session, room: .work)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(fake.session) == "one$" })
        let terminal = harness.manager.terminal(for: fake.session)
        #expect(answer(terminal, "\u{1b}]11;?\u{07}").contains("rgb:"))
        #expect(answer(terminal, "\u{1b}]4;1;?\u{07}") == answerFor(.day))
    }

    @Test func anPersonalMirrorAnswersInGraphite() async throws {
        let harness = try Harness()
        let fake = try FakeHelper(runtime: harness.test.runtime, worktree: "/tmp", screen: "one$ ")
        try harness.store.save(AppState(canvas: [fake.session], sessions: [record(fake.session)]))
        harness.manager.start()
        #expect(await eventually { harness.screen(fake.session) == "one$" })
        #expect(answer(harness.manager.terminal(for: fake.session), "\u{1b}]4;1;?\u{07}") == answerFor(.graphite))
    }

    private func answerFor(_ appearance: Appearance) -> String {
        let value = appearance.terminal.ansi[1]
        func channel(_ byte: UInt8) -> String {
            let digits = String(byte, radix: 16)
            let pair = digits.count == 1 ? "0" + digits : digits
            return pair + pair
        }
        return "\u{1b}]4;1;rgb:\(channel(value.red))/\(channel(value.green))/\(channel(value.blue))\u{07}"
    }
}
