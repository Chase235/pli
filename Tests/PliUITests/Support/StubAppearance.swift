import AppKit
import PliDesign
@testable import PliUI

/// A system appearance the test sets by hand. It records each palette the model hands it.
@MainActor final class StubSystemAppearance: SystemAppearanceSource {
    var appearance: Appearance
    private(set) var followed: [Appearance] = []

    init(_ appearance: Appearance) {
        self.appearance = appearance
    }

    func follow(_ appearance: Appearance) {
        followed.append(appearance)
    }
}

extension AppearanceModel {
    /// A model over a stub system, starting in `appearance`.
    static func still(_ appearance: Appearance = .graphite) -> AppearanceModel {
        AppearanceModel(system: StubSystemAppearance(appearance))
    }
}
