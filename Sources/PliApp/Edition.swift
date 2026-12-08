import PliUI

/// What this build adds to the shared app. This one adds nothing: the shared rooms, palettes and room switch are the
/// whole app. `prepare()` runs before the controller reads saved state, and `install(into:)` before the app runs.
@MainActor
enum Edition {
    static func prepare() {}
    static func install(into controller: AppController) {}
}
