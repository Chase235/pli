import Darwin
import PliSpawn
import Testing

/// What the fake open does on each call, and how many calls it has had. The open is a C function pointer, so it holds no
/// state of its own, and the suite runs one test at a time because the state is shared.
private enum FakeOpen {
    nonisolated(unsafe) static var script: [Int32] = []
    nonisolated(unsafe) static var calls = 0

    /// Each entry is an errno to fail with, or 0 to succeed with descriptor 42. Past the script's end it keeps failing
    /// with its last entry.
    static func start(_ script: [Int32]) {
        self.script = script
        calls = 0
    }

    static let open: pli_open_function = {
        let entry = FakeOpen.script[min(FakeOpen.calls, FakeOpen.script.count - 1)]
        FakeOpen.calls += 1
        if entry == 0 { return 42 }
        errno = entry
        return -1
    }
}

@Suite(.serialized) struct OpenMasterTests {
    /// The kernel's private EREDRIVEOPEN, which the C headers do not name.
    private let redrive: Int32 = -6

    @Test func anOpenThePTYDeviceAsksToRedoIsMadeAgain() {
        FakeOpen.start([redrive, redrive, redrive, 0])
        #expect(pli_open_master_using(FakeOpen.open) == 42)
        #expect(FakeOpen.calls == 4)
    }

    @Test func anInterruptedOpenIsMadeAgain() {
        FakeOpen.start([EINTR, 0])
        #expect(pli_open_master_using(FakeOpen.open) == 42)
        #expect(FakeOpen.calls == 2)
    }

    @Test func anOpenThatSucceedsIsNotRepeated() {
        FakeOpen.start([0])
        #expect(pli_open_master_using(FakeOpen.open) == 42)
        #expect(FakeOpen.calls == 1)
    }

    @Test func theAttemptsStopAtSixteenAndKeepTheLastError() {
        FakeOpen.start([redrive])
        #expect(pli_open_master_using(FakeOpen.open) == -1)
        #expect(FakeOpen.calls == 16)
        #expect(errno == redrive)
    }

    @Test func aSeventeenthOpenWouldHaveSucceededAndIsNeverMade() {
        FakeOpen.start(Array(repeating: redrive, count: 16) + [0])
        #expect(pli_open_master_using(FakeOpen.open) == -1)
        #expect(FakeOpen.calls == 16)
    }

    @Test func anyOtherErrorEndsTheAttemptsAtOnce() {
        FakeOpen.start([EMFILE, 0])
        #expect(pli_open_master_using(FakeOpen.open) == -1)
        #expect(FakeOpen.calls == 1)
        #expect(errno == EMFILE)
    }

    @Test func theRealOpenGivesAMasterThatGrantsAndUnlocks() {
        let master = pli_open_master()
        #expect(master >= 0)
        defer { close(master) }
        #expect(grantpt(master) == 0)
        #expect(unlockpt(master) == 0)
    }
}
