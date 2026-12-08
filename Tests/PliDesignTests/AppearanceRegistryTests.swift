import PliDesign
import Testing

/// Palettes are registered values (SPEC 15.1): Graphite and Day come first, and a build may add more, each defined by
/// its tokens, terminal colors, depth and polarity.
@Suite(.serialized) struct AppearanceRegistryTests {
    static func definition(dark: Bool = true) -> AppearanceDefinition {
        AppearanceDefinition(
            isDark: dark, opposite: Appearance.day, colors: .graphite, terminal: .graphite, depth: .graphite, inactiveScrim: 0.48,
            scrim: Scrim(blur: 12, tint: 0.60), paletteSelection: .hairlineActive)
    }

    @Test func graphiteAndDayAreRegisteredInOrder() {
        #expect(Array(Appearance.allCases.prefix(2)) == [.graphite, .day])
        #expect(Appearance.graphite.isDark && !Appearance.day.isDark)
        #expect(Appearance.graphite.opposite == .day && Appearance.day.opposite == .graphite)
        #expect("\(Appearance.graphite)" == "graphite")
    }

    @Test func aRegisteredPaletteJoinsAllCasesAndResolvesItsTokens() {
        let test = Appearance.register("registry-test", Self.definition(), listed: false)
        #expect(Appearance.registered.contains(test))
        #expect(!Appearance.allCases.contains(test), "an unlisted palette resolves but no loop over every palette meets it")
        #expect(test.colors == ColorTokens.graphite && test.isDark && test.opposite == .day)
    }

    @Test func registeringTheSameIdTwiceKeepsTheFirst() {
        let first = Appearance.register("registry-twice", Self.definition(dark: true), listed: false)
        let second = Appearance.register("registry-twice", Self.definition(dark: false), listed: false)
        #expect(first == second && second.isDark)
        #expect(Appearance.registered.filter { $0.id == "registry-twice" }.count == 1)
    }
}
