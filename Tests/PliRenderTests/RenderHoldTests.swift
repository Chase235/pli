import Foundation
import PliRender
import PliTerminal
import Testing

@Suite struct RenderHoldTests {
    private func inked(_ f: Fixture, _ p: Pixels, columns: Range<Int>) -> [Bool] {
        columns.map { p.count(in: f.cell($0, 0)) { $0 != pliBackground } > 0 }
    }

    @Test func aHeldLeafShowsTheScreenFromTheStartOfTheHold() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25lbefore")
        _ = try f.leaf.renderSettled()
        f.terminal.write("\u{1b}[Hprefix")
        try f.leaf.setRenderHold(true)
        f.terminal.write("\u{1b}[2J\u{1b}[Hab")
        _ = try f.leaf.renderSettled()
        let held = try f.pixels()
        #expect(inked(f, held, columns: 0..<6) == Array(repeating: true, count: 6))
        try f.leaf.setRenderHold(false)
        _ = try f.leaf.renderSettled()
        let released = try f.pixels()
        #expect(inked(f, released, columns: 0..<6) == [true, true, false, false, false, false])
    }

    @Test func aHoldPastItsLimitIsIgnored() throws {
        let f = try Fixture()
        f.leaf.renderHoldLimit = .zero
        f.terminal.write("\u{1b}[?25lbefore")
        _ = try f.leaf.renderSettled()
        try f.leaf.setRenderHold(true)
        f.terminal.write("\u{1b}[2J\u{1b}[Hab")
        _ = try f.leaf.renderSettled()
        let p = try f.pixels()
        #expect(inked(f, p, columns: 0..<6) == [true, true, false, false, false, false])
    }

    @Test func repeatedHoldsKeepTheFirstCapture() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25lfirst")
        try f.leaf.setRenderHold(true)
        f.terminal.write("\u{1b}[2J")
        try f.leaf.setRenderHold(true)
        _ = try f.leaf.renderSettled()
        let p = try f.pixels()
        #expect(inked(f, p, columns: 0..<5) == Array(repeating: true, count: 5))
    }

    @Test func aHeldFrameKeepsTheColorsFromTheStartOfTheHold() throws {
        let f = try Fixture()
        let red = RGB(red: 255, green: 0, blue: 0)
        f.terminal.write("\u{1b}[?25l\u{1b}[31m\u{2588}\u{2588}\u{1b}[0m")
        _ = try f.leaf.renderSettled()
        let paletteRed = try f.pixels()[f.cell(0, 0).x + 2, f.cell(0, 0).y + 2]
        try f.leaf.setRenderHold(true)
        f.terminal.write("\u{1b}]11;rgb:ff/00/00\u{1b}\\\u{1b}]4;1;rgb:00/ff/00\u{1b}\\\u{1b}[2J\u{1b}[H\u{1b}[31m\u{2588}")
        #expect(try f.leaf.renderSettled() == .unchanged)
        let held = try f.pixels()
        let blank = f.cell(10, 2)
        #expect(held[blank.x + 2, blank.y + 2] == pliBackground)
        #expect(held[f.cell(0, 0).x + 2, f.cell(0, 0).y + 2] == paletteRed)
        #expect(held[f.cell(1, 0).x + 2, f.cell(1, 0).y + 2] == paletteRed)
        try f.leaf.setRenderHold(false)
        #expect(try f.leaf.renderSettled() == .presented)
        let released = try f.pixels()
        #expect(released[blank.x + 2, blank.y + 2] == red)
        #expect(released[f.cell(0, 0).x + 2, f.cell(0, 0).y + 2] == RGB(red: 0, green: 255, blue: 0))
        #expect(released[f.cell(1, 0).x + 2, f.cell(1, 0).y + 2] == red)
    }

    @Test func reverseVideoSetDuringAHoldWaitsForTheRelease() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25lAB")
        _ = try f.leaf.renderSettled()
        try f.leaf.setRenderHold(true)
        f.terminal.write("\u{1b}[?5h")
        #expect(try f.leaf.renderSettled() == .unchanged)
        let blank = f.cell(10, 2)
        #expect(try f.pixels()[blank.x + 2, blank.y + 2] == pliBackground)
        try f.leaf.setRenderHold(false)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(try f.pixels()[blank.x + 2, blank.y + 2] == pliForeground)
    }

    @Test func aHoldWithoutATerminalDoesNothing() throws {
        let f = try Fixture()
        f.leaf.detach()
        #expect(try f.leaf.setRenderHold(true) == nil)
        #expect(f.leaf.holdDeadline == nil)
        #expect(try f.leaf.renderSettled() == .unchanged)
    }
}

@Suite struct RenderHoldDeadlineTests {
    @Test func aHoldReportsWhenItLapses() throws {
        let f = try Fixture()
        f.leaf.renderHoldLimit = .milliseconds(250)
        let before = ContinuousClock.now
        let deadline = try #require(try f.leaf.setRenderHold(true))
        let after = ContinuousClock.now
        #expect(deadline >= before + .milliseconds(250) && deadline <= after + .milliseconds(250))
        #expect(f.leaf.holdDeadline == deadline)
        #expect(try f.leaf.setRenderHold(false) == nil)
        #expect(f.leaf.holdDeadline == nil)
    }

    @Test func aProgramCannotPushTheDeadlineBack() throws {
        let f = try Fixture()
        let first = try f.leaf.setRenderHold(true)
        let again = try f.leaf.setRenderHold(true)
        #expect(first != nil && again == first)
    }

    @Test func attachingAnotherTerminalEndsTheHold() throws {
        let f = try Fixture()
        _ = try f.leaf.setRenderHold(true)
        try f.leaf.attach(try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0))
        #expect(f.leaf.holdDeadline == nil)
    }

    /// SPEC 8.3 draws only on damage, so a program that sets mode 2026 and goes quiet leaves
    /// nothing to redraw its leaf. This models the app's one wake at the hold's deadline.
    @Test func aLapsedHoldDrawsOnTheWakeItsDeadlineArms() throws {
        let f = try Fixture()
        f.leaf.renderHoldLimit = .milliseconds(50)
        var pacer = FramePacer<Int>()
        pacer.setTier(.active, for: 1)
        func drain() throws {
            while pacer.isRunning {
                for _ in pacer.tick() { _ = try f.leaf.renderSettled() }
            }
        }
        func showsBefore() throws -> Bool {
            try f.pixels().count(in: f.cell(4, 0)) { $0.distance(to: pliBackground) > 8 } > 0
        }
        f.terminal.write("\u{1b}[?25lbefore")
        pacer.markDirty(1)
        try drain()
        let wake = try #require(try f.leaf.setRenderHold(true))
        f.terminal.write("\u{1b}[2J\u{1b}[Hab")
        pacer.markDirty(1)
        try drain()
        #expect(try showsBefore())
        let remaining = wake - ContinuousClock.now
        if remaining > .zero {
            Thread.sleep(forTimeInterval: Double(remaining.components.attoseconds) / 1e18 + Double(remaining.components.seconds))
        }
        pacer.markDirty(1)
        try drain()
        #expect(try !showsBefore(), "the leaf still shows the screen from before the hold")
    }
}

/// A mirror restored inside a program's synchronized update already has mode 2026 set, and no
/// callback saw the hold begin. Attaching starts the hold.
@Suite struct RenderHoldAtAttachTests {
    private func inked(_ f: Fixture, columns: Range<Int>) throws -> [Bool] {
        let p = try f.pixels()
        return columns.map { column in p.count(in: f.cell(column, 0)) { $0 != pliBackground } > 0 }
    }

    @Test func attachingInsideSynchronizedOutputStartsAHold() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25l\u{1b}[?2026habc")
        let before = ContinuousClock.now
        try f.leaf.attach(f.terminal)
        let deadline = try #require(f.leaf.holdDeadline)
        #expect(deadline >= before + f.leaf.renderHoldLimit && deadline <= ContinuousClock.now + f.leaf.renderHoldLimit)
        f.terminal.write("def")
        #expect(try f.leaf.renderSettled() == .unchanged)
        #expect(try f.leaf.capture() == nil, "a leaf that has drawn nothing shows nothing during the hold")
        try f.leaf.setRenderHold(false)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(try inked(f, columns: 0..<6) == Array(repeating: true, count: 6))
    }

    /// The program cleared the screen and redrew "ab" inside its update when the helper took the
    /// snapshot the new mirror comes from. The leaf keeps the image it had until the update ends.
    @Test func anAttachHoldKeepsTheLastImage() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?25lbefore")
        _ = try f.leaf.renderSettled()
        let mirror = try Terminal(columns: 20, rows: 6, scrollbackLimitBytes: 0)
        mirror.write("\u{1b}[?25lbefore\u{1b}[?2026h\u{1b}[2J\u{1b}[Hab")
        try f.leaf.attach(mirror)
        #expect(f.leaf.holdDeadline != nil)
        #expect(try f.leaf.renderSettled() == .unchanged)
        f.leaf.isActive.toggle()
        #expect(try f.leaf.renderSettled() == .unchanged)
        #expect(try inked(f, columns: 0..<6) == Array(repeating: true, count: 6))
        try f.leaf.setRenderHold(false)
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(try inked(f, columns: 0..<6) == [true, true, false, false, false, false])
    }

    @Test func theDefaultDeadlineIsOneSecond() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?2026h")
        let before = ContinuousClock.now
        try f.leaf.attach(f.terminal)
        let deadline = try #require(f.leaf.holdDeadline)
        #expect(deadline - before >= .seconds(1) && deadline - ContinuousClock.now <= .seconds(1))
    }

    @Test func anAttachHoldLapsesAtItsDeadline() throws {
        let f = try Fixture()
        // Long enough that a loaded machine still draws once inside the hold.
        f.leaf.renderHoldLimit = .milliseconds(300)
        f.terminal.write("\u{1b}[?25l\u{1b}[?2026habc")
        try f.leaf.attach(f.terminal)
        let deadline = try #require(f.leaf.holdDeadline)
        f.terminal.write("def")
        #expect(try f.leaf.renderSettled() == .unchanged)
        while ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.005) }
        #expect(try f.leaf.renderSettled() == .presented)
        #expect(try inked(f, columns: 0..<6) == Array(repeating: true, count: 6))
    }

    @Test func attachingOutsideSynchronizedOutputStartsNoHold() throws {
        let f = try Fixture()
        f.terminal.write("\u{1b}[?2026h\u{1b}[?2026l")
        try f.leaf.attach(f.terminal)
        #expect(f.leaf.holdDeadline == nil)
    }
}
