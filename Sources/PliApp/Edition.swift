import PliUI

/// What this build adds to the shared app: the Grok room, after Work and Personal, once a Grok Build key is in the
/// Keychain. `prepare()` runs before the controller reads saved state, and `install(into:)` before the app runs.
@MainActor
enum Edition {
    static func prepare() { GrokRoute.prepare() }
    static func install(into controller: AppController) { GrokRoute.install(into: controller) }
}
