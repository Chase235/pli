import PliProtocol
@testable import PliUI
import Testing

/// Stands in for the link: records each frame and hands back its header sequence, from 100 up.
private struct Line {
    var sent: [(frame: UInt32, message: Message)] = []

    mutating func drain(_ pacer: inout InputPacer) -> [Message] {
        let before = sent.count
        pacer.drain { message in
            let frame = UInt32(100 + sent.count)
            sent.append((frame, message))
            return frame
        }
        return sent[before...].map(\.message)
    }

    func frame(of index: Int) -> UInt32 { sent[index].frame }
}

private func key(_ text: String) -> InputItem {
    .key(KeyInput(sequence: 0, key: 0, action: .press, text: text))
}

private func typed(_ message: Message) -> String? {
    switch message {
    case .key(let key): "key \(key.sequence) \(key.text)"
    case .paste(let paste): "paste \(paste.sequence) \(paste.text)\(paste.allowUnsafe ? " allowed" : "")"
    case .focus(let focus): "focus \(focus.focused)"
    case .mouse(let mouse): "mouse \(mouse.action.rawValue)"
    case .input(let input): "input \(input.sequence) \(input.bytes.count)"
    default: nil
    }
}

private func names(_ messages: [Message]) -> [String] { messages.compactMap(typed) }

private let geometry = MouseInput.Geometry(screenWidth: 80, screenHeight: 160, cellWidth: 8, cellHeight: 16)

@Suite struct InputPacerTests {
    @Test func inputWaitsForTheFirstStateThenContinuesTheHelpersCount() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.submit(key("a"))
        pacer.submit(key("b"))
        #expect(wire.drain(&pacer).isEmpty)
        pacer.start(after: 41)
        #expect(names(wire.drain(&pacer)) == ["key 42 a"])
        pacer.acknowledge(42)
        #expect(names(wire.drain(&pacer)) == ["key 43 b"])
        pacer.start(after: 3)
        pacer.acknowledge(43)
        pacer.submit(key("c"))
        #expect(names(wire.drain(&pacer)) == ["key 44 c"])
    }

    @Test func oneInputIsInFlightUntilTheHelperAnswersIt() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        for text in ["a", "b", "c"] { pacer.submit(key(text)) }
        #expect(names(wire.drain(&pacer)) == ["key 1 a"])
        #expect(wire.drain(&pacer).isEmpty)
        pacer.acknowledge(0)
        #expect(wire.drain(&pacer).isEmpty)
        pacer.acknowledge(1)
        #expect(names(wire.drain(&pacer)) == ["key 2 b"])
        pacer.acknowledge(2)
        #expect(names(wire.drain(&pacer)) == ["key 3 c"])
        #expect(!pacer.isSettled)
        pacer.acknowledge(3)
        #expect(pacer.isSettled)
        #expect(pacer.waiting == 0)
    }

    @Test func focusAndMouseTravelWithAnEmptyInputThatMarksTheirPlace() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(.focus(true))
        pacer.submit(.mouse(MouseInput(action: .press, button: .left, x: 4, y: 4, geometry: geometry)))
        pacer.submit(key("a"))
        #expect(names(wire.drain(&pacer)) == ["focus true", "input 1 0"])
        pacer.acknowledge(1)
        #expect(names(wire.drain(&pacer)) == ["mouse press", "input 2 0"])
        pacer.acknowledge(2)
        #expect(names(wire.drain(&pacer)) == ["key 3 a"])
    }

    @Test func aBusyKeyGoesAgainAfterAnEmptyInputsAcknowledgmentAndNothingOvertakesIt() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        for text in ["a", "b", "c"] { pacer.submit(key(text)) }
        #expect(names(wire.drain(&pacer)) == ["key 1 a"])
        let notice1 = pacer.refused(Refused(type: .key, sequence: wire.frame(of: 0), reason: .busy))
        #expect(notice1 == nil)
        #expect(names(wire.drain(&pacer)) == ["input 2 0"])
        #expect(wire.drain(&pacer).isEmpty)
        pacer.acknowledge(2)
        #expect(names(wire.drain(&pacer)) == ["key 3 a"])
        pacer.acknowledge(3)
        #expect(names(wire.drain(&pacer)) == ["key 4 b"])
        let notice2 = pacer.refused(Refused(type: .key, sequence: wire.frame(of: 3), reason: .busy))
        #expect(notice2 == nil)
        #expect(names(wire.drain(&pacer)) == ["input 5 0"])
        pacer.acknowledge(5)
        #expect(names(wire.drain(&pacer)) == ["key 6 b"])
        pacer.acknowledge(6)
        #expect(names(wire.drain(&pacer)) == ["key 7 c"])
        pacer.acknowledge(7)
        #expect(pacer.isSettled)
        #expect(pacer.dropped == 0)
        #expect(pacer.busyRefusals == 2)
    }

    @Test func aBusyFocusOrMouseGoesAgainOnceItsEmptyInputIsAcknowledged() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(.focus(false))
        pacer.submit(key("x"))
        #expect(names(wire.drain(&pacer)) == ["focus false", "input 1 0"])
        let notice3 = pacer.refused(Refused(type: .focus, sequence: wire.frame(of: 0), reason: .busy))
        #expect(notice3 == nil)
        #expect(wire.drain(&pacer).isEmpty)
        pacer.acknowledge(1)
        #expect(names(wire.drain(&pacer)) == ["focus false", "input 2 0"])
        pacer.acknowledge(2)
        #expect(names(wire.drain(&pacer)) == ["key 3 x"])
        #expect(pacer.busyRefusals == 1)
    }

    @Test func aBusyPasteGoesAgainWhole() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(.paste(text: "abc", source: .clipboard))
        #expect(names(wire.drain(&pacer)) == ["paste 1 abc"])
        _ = pacer.refused(Refused(type: .paste, sequence: wire.frame(of: 0), reason: .busy))
        #expect(names(wire.drain(&pacer)) == ["input 2 0"])
        pacer.acknowledge(2)
        #expect(names(wire.drain(&pacer)) == ["paste 3 abc"])
    }

    @Test func anUnsafePasteHoldsWhatCameAfterItUntilTheUserAnswers() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(.paste(text: "make\n", source: .clipboard))
        pacer.submit(.focus(false))
        #expect(names(wire.drain(&pacer)) == ["paste 1 make\n"])
        let notice4 = pacer.refused(Refused(type: .paste, sequence: wire.frame(of: 0), reason: .unsafePaste))
        #expect(notice4 == .unsafePaste)
        #expect(pacer.isConfirming)
        #expect(wire.drain(&pacer).isEmpty)
        pacer.answerPaste(allow: true)
        #expect(names(wire.drain(&pacer)) == ["paste 2 make\n allowed"])
        pacer.acknowledge(2)
        #expect(names(wire.drain(&pacer)) == ["focus false", "input 3 0"])

        pacer.submit(.paste(text: "again\n", source: .clipboard))
        pacer.submit(key("y"))
        pacer.acknowledge(3)
        #expect(names(wire.drain(&pacer)) == ["paste 4 again\n"])
        _ = pacer.refused(Refused(type: .paste, sequence: wire.frame(of: 4), reason: .unsafePaste))
        pacer.answerPaste(allow: false)
        #expect(names(wire.drain(&pacer)) == ["key 5 y"])
    }

    @Test func aPasteTooLargeForOneFrameGoesInPartsAndOneAnswerCoversThemAll() throws {
        var pacer = InputPacer(limit: 32 << 20)
        var wire = Line()
        pacer.start(after: 0)
        let line = "echo \u{1}\"quoted\" 日本 🧵\r\n"
        let text = String(repeating: line, count: (5 << 20) / line.utf8.count)
        pacer.submit(.paste(text: text, source: .clipboard))
        pacer.submit(key("z"))
        var parts: [PasteInput] = []
        var sequence: UInt64 = 0
        var asked = false
        while parts.count < 100 {
            let sent = wire.drain(&pacer)
            guard case .paste(let part)? = sent.first else {
                #expect(names(sent) == ["key \(sequence + 1) z"])
                break
            }
            var encoder = FrameEncoder()
            try encoder.encode(.paste(part))
            #expect(encoder.pendingCount <= FrameHeader.size + Wire.maxPayload)
            #expect(!part.text.hasSuffix("\r"))
            if !asked {
                asked = true
                #expect(!part.allowUnsafe)
                let notice = pacer.refused(Refused(type: .paste, sequence: wire.sent.last?.frame ?? 0, reason: .unsafePaste))
                #expect(notice == .unsafePaste)
                pacer.answerPaste(allow: true)
                continue
            }
            #expect(part.allowUnsafe)
            parts.append(part)
            sequence = part.sequence
            pacer.acknowledge(part.sequence)
        }
        #expect(parts.count >= 5)
        #expect(parts.map(\.text).joined() == text)
    }

    @Test func anExitedRefusalDropsEverythingAndTakesNoMore() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(key("a"))
        pacer.submit(key("b"))
        _ = wire.drain(&pacer)
        let notice5 = pacer.refused(Refused(type: .key, sequence: wire.frame(of: 0), reason: .exited))
        #expect(notice5 == .closed(.exited))
        #expect(pacer.isClosed)
        let taken6 = pacer.submit(key("c"))
        #expect(!taken6)
        #expect(wire.drain(&pacer).isEmpty)
        #expect(pacer.waiting == 0)
    }

    @Test func anyOtherRefusalDropsThatInputAlone() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(key("a"))
        pacer.submit(key("b"))
        _ = wire.drain(&pacer)
        let notice7 = pacer.refused(Refused(type: .key, sequence: wire.frame(of: 0), reason: .malformed))
        #expect(notice7 == .refused(.key, .malformed))
        #expect(names(wire.drain(&pacer)) == ["key 2 b"])
    }

    @Test func refusalsAndAcknowledgmentsOfOtherFramesChangeNothing() {
        var pacer = InputPacer(limit: 1 << 20)
        var wire = Line()
        pacer.start(after: 0)
        pacer.submit(key("a"))
        pacer.submit(key("b"))
        _ = wire.drain(&pacer)
        let notice = pacer.refused(Refused(type: .key, sequence: 999, reason: .busy))
        #expect(notice == nil)
        pacer.acknowledge(0)
        #expect(wire.drain(&pacer).isEmpty)
        pacer.answerPaste(allow: true)
        #expect(wire.drain(&pacer).isEmpty)
        #expect(!pacer.isSettled)
    }

    @Test func waitingInputIsBoundedAndWhatDoesNotFitIsRefusedWhole() {
        var pacer = InputPacer(limit: 100)
        let taken8 = pacer.submit(.paste(text: String(repeating: "a", count: 60), source: .clipboard))
        #expect(taken8)
        let taken9 = pacer.submit(.paste(text: String(repeating: "b", count: 60), source: .clipboard))
        #expect(!taken9)
        #expect(pacer.dropped == 60)
        #expect(pacer.waiting == 60)
    }

    @Test func retiringSendsEverythingWaitingInOrderAtOnce() {
        var pacer = InputPacer(limit: 1 << 20)
        var sent: [Message] = []
        pacer.start(after: 9)
        pacer.submit(key("a"))
        pacer.submit(key("b"))
        pacer.submit(.focus(false))
        var wire = Line()
        _ = wire.drain(&pacer)
        _ = pacer.refused(Refused(type: .key, sequence: wire.frame(of: 0), reason: .busy))
        pacer.flushAll { message in
            sent.append(message)
            return 0
        }
        #expect(names(sent) == ["key 11 a", "key 12 b", "focus false"])
        #expect(pacer.isSettled)
    }
}

@Suite struct PasteSplitTests {
    @Test func partsFitTheirBudgetAndNeverCutACharacterOrALineEnding() {
        let text = "a\"b\\c\u{1}\r\nü日🧵\r\n"
        for budget in 1 ... 40 {
            let parts = InputPacer.split(text, budget: budget)
            #expect(parts.joined() == text, "\(budget)")
            for part in parts {
                #expect(!part.hasSuffix("\r") || part == parts.last, "\(budget): \(part.debugDescription)")
                #expect(InputPacer.jsonBytes(part) <= max(budget, 12), "\(budget): \(part.debugDescription)")
            }
        }
        #expect(InputPacer.split("", budget: 10).isEmpty)
        #expect(InputPacer.split("short", budget: 1000) == ["short"])
    }
}
