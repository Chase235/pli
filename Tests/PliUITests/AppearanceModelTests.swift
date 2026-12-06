import PliDesign
@testable import PliUI
import Testing

/// The palette follows the room (SPEC 11.13): the model starts in the system's palette, shows the one it is handed, hands
/// it to the system's chrome, and tells its observers once per change.
@MainActor @Suite struct AppearanceModelTests {
    @Test func startsInTheSystemsPalette() {
        #expect(AppearanceModel(system: StubSystemAppearance(.day)).appearance == .day)
        #expect(AppearanceModel(system: StubSystemAppearance(.graphite)).appearance == .graphite)
    }

    @Test func showingAPaletteReachesTheChromeAndTheObserversOnce() {
        let system = StubSystemAppearance(.graphite)
        let model = AppearanceModel(system: system)
        var heard: [Appearance] = []
        let observation = model.observe { heard.append($0) }
        model.show(.day)
        model.show(.day)
        model.show(.graphite)
        #expect(heard == [.day, .graphite])
        #expect(system.followed == [.day, .day, .graphite], "the chrome hears every room shown, so it never drifts")
        #expect(model.appearance == .graphite)
        _ = observation
    }
}
