import Foundation
import PliProtocol
import PliState
@testable import PliUI
import Testing

/// SPEC 17 keeps the palette's recent use in the state file, not in the user defaults.
@MainActor @Suite struct PaletteUseStoreTests {
    @Test func useGivenToTheManagerIsSavedAndLoadedAgain() throws {
        let harness = try Harness()
        harness.manager.start()
        #expect(harness.manager.paletteUse.isEmpty)
        let use = PaletteUse(weight: 3, lastUse: Timestamp.now())
        harness.manager.setPaletteUse(["command.frame.new": use])
        harness.manager.flushSave()
        #expect(try harness.store.load().state.palette == ["command.frame.new": use])
        let next = try Harness(test: harness.test)
        next.manager.start()
        #expect(next.manager.paletteUse == ["command.frame.new": use])
    }

    @Test func aChangeOfUseSchedulesASaveAfterTheQuietPause() async throws {
        let harness = try Harness()
        harness.manager.start()
        let use = PaletteUse(weight: 1, lastUse: Timestamp.now())
        harness.manager.setPaletteUse(["frame.x": use])
        #expect(await eventually { (try? harness.store.load().state.palette) == ["frame.x": use] })
    }
}
