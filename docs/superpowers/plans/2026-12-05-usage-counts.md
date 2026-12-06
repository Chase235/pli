# Usage Counts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** pli counts installs and daily active Macs in the owner's PostHog project, anonymously, from release builds only, with a Settings switch, and ships as 0.2.0.

**Architecture:** A new Foundation-only module, `PliUsage`, decides when a count is due and posts one JSON event to PostHog's capture API through an injected transport. `PliApp` builds it only when the bundle carries a token, which `build-app.sh` writes under `PLI_RELEASE=1`, and asks it to check at launch, on activation and on wake. Settings gains a "Usage counts" On and Off control stored under `shareUsage`.

**Tech Stack:** Swift 6, SwiftPM, Swift Testing, AppKit, URLSession.

**Spec:** `docs/analytics-design.md`

## Global Constraints

- Two events only: `installed` and `active`. Properties only `version`, `macos` (major.minor) and `$process_person_profile: false`; the distinct id is the install's random UUID.
- Endpoint `https://us.i.posthog.com/i/v0/e/`, JSON POST, ephemeral session, no cookies or cache, 15 s timeout, utility priority, off the main thread.
- A day or an install is marked sent only on a 2xx answer. Nothing is queued on disk. No timer anywhere.
- Defaults keys under `com.chasegobble.pli`: `usageID`, `usageInstalledSent`, `usageLastActiveDay` (yyyy-MM-dd, the Mac's time zone), `shareUsage` (on when absent).
- Nothing sends without `PliUsageToken` in the Info.plist. Tests, the smoke run and captures never build the counter.
- Settings words, pending the owner's yes: label "Usage counts", options "On" and "Off", line "One anonymous count a day with pli's version. Nothing from your sessions."
- pli's comment budget: at most one comment per ten lines, carrying only a reason, a constraint or a source.

## Review Focus

1. Two checks at once (activation and wake together): one send, never two. Task 1, `concurrentChecksSendOnce`.
2. Offline for days, then back: only today's `active` goes, no backlog. Task 1, `aFailedDayRetriesAndMissedDaysAreNotBackfilled`.
3. A damaged `usageID` (empty or not a UUID): a new one is made, and the install is not counted twice. Task 1, `aDamagedIDIsReplaced`.
4. Midnight in another time zone: the day key follows the Mac's calendar. Task 1, `theDayFollowsTheMacsTimeZone`.
5. Sharing turned off between checks: the next check sends nothing. Task 1, `sharingOffSendsNothing`.

---

### Task 1: The PliUsage module

**Files:**
- Create: `Sources/PliUsage/UsageCounter.swift`
- Create: `Tests/PliUsageTests/UsageCounterTests.swift`
- Modify: `Package.swift` (target `PliUsage` with no dependencies; test target `PliUsageTests` on it)

**Interfaces:**
- Produces:
  - `public enum UsageDefaults { public static let sharing = "shareUsage"; public static func isSharing(_ defaults: UserDefaults) -> Bool }`
  - `@MainActor public final class UsageCounter`
    - `public typealias Transport = @Sendable (URLRequest) async -> Bool` (true on 2xx)
    - `public static let endpoint: URL`
    - `public static func token(in info: [String: Any]?) -> String?` (the non-empty `PliUsageToken`, else nil)
    - `public init(token: String, version: String, macos: String, defaults: UserDefaults, calendar: Calendar = .autoupdatingCurrent, now: @escaping @Sendable () -> Date = { Date() }, transport: @escaping Transport = UsageCounter.urlSession)`
    - `@discardableResult public func check() async -> [String]` (the event names PostHog accepted, in order)
    - `public static let urlSession: Transport`
  - `static func body(event: String, distinctID: String, version: String, macos: String, at: Date, token: String) -> Data` (internal, for tests)

- [ ] **Step 1: Write the failing tests** in `Tests/PliUsageTests/UsageCounterTests.swift`, with a recording transport and a fresh `UserDefaults(suiteName:)` per test.
  - `theFirstCheckSendsInstalledThenActive`: first `check()` returns `["installed", "active"]`; a second the same day returns `[]`.
  - `activeSendsOncePerDay`: advance `now` past local midnight; `check()` returns `["active"]`.
  - `thePayloadHoldsOnlyTheAllowedKeys`: decode `body(...)`; top level keys exactly `api_key`, `event`, `distinct_id`, `timestamp`, `properties`; properties exactly `version`, `macos`, `$process_person_profile` with the last `false`.
  - `theRequestIsAJSONPostToPostHog`: method POST, URL `https://us.i.posthog.com/i/v0/e/`, `Content-Type: application/json`, timeout 15.
  - `aFailedDayRetriesAndMissedDaysAreNotBackfilled`: transport fails on day 1; day 3 `check()` returns `["active"]` once, with day 3's date.
  - `concurrentChecksSendOnce`: two `check()` calls started together send `active` once.
  - `aDamagedIDIsReplaced`: `usageID` set to "" or "x"; `check()` stores a valid UUID and, with `usageInstalledSent` true, sends no `installed`.
  - `theDayFollowsTheMacsTimeZone`: one instant, two calendars (America/New_York, Asia/Tokyo) give different `usageLastActiveDay` values.
  - `sharingOffSendsNothing`: `shareUsage` false; `check()` returns `[]` and the transport is never called.
  - `noTokenNoCounter`: `token(in:)` is nil for nil, `[:]` and `["PliUsageToken": ""]`, and the token otherwise.

- [ ] **Step 2: Run** `swift test --filter PliUsageTests`. Expected: build failure, no `UsageCounter`.

- [ ] **Step 3: Implement `UsageCounter`.** `check()` returns at once when a check is in flight or sharing is off. It sends `installed` when `usageInstalledSent` is false, then `active` when `usageLastActiveDay` is not today, marking each only on success, and stops at the first failure. The URLSession transport uses `URLSessionConfiguration.ephemeral` with `httpCookieStorage = nil`, `urlCache = nil` and `requestCachePolicy = .reloadIgnoringLocalCacheData`, and runs at utility priority.

- [ ] **Step 4: Run** `swift test --filter PliUsageTests`. Expected: all pass.

- [ ] **Step 5: Commit** "Count installs and active days for PostHog, in their own module".

### Task 2: Start it in release builds

**Files:**
- Create: `Sources/PliApp/Usage.swift`
- Modify: `Sources/PliApp/main.swift`, `Package.swift` (PliApp depends on PliUsage), `scripts/build-app.sh`, `scripts/release.sh`

**Interfaces:**
- Consumes: `UsageCounter.token(in:)`, `UsageCounter.init`, `check()`.
- Produces: none for later tasks.

- [ ] **Step 1: Write `Usage.start(info:defaults:)`** in `Sources/PliApp/Usage.swift`: returns without doing anything when `UsageCounter.token(in:)` is nil; otherwise builds the counter with `CFBundleShortVersionString` and the OS's major.minor, runs `check()` once, and observes `NSApplication.didBecomeActiveNotification` and `NSWorkspace.didWakeNotification` (on `NSWorkspace.shared.notificationCenter`) to run `check()` again. `main.swift` calls it after `Updates.start`, under the same `!controller.isSmokeRun`.

- [ ] **Step 2: Write the token.** In `build-app.sh`, inside the `PLI_RELEASE=1` block, add `PliUsageToken` as a string from a `usage_token` variable set near the top. `release.sh` stops with "No PostHog token in build-app.sh." when the built Info.plist lacks a non-empty `PliUsageToken`, before signing.

- [ ] **Step 3: Verify.** `scripts/build-app.sh release` gives an Info.plist with no `PliUsageToken`. With `usage_token` set to `phc_test`, `PLI_RELEASE=1 scripts/build-app.sh release` gives one, and `plutil -p` shows it. Reset the variable to the owner's token, or to empty until he sends it.

- [ ] **Step 4: Run** `swift build --product PliApp` and `swift test`. Expected: build complete, every target passes.

- [ ] **Step 5: Commit** "Send usage counts from release builds only".

### Task 3: The Usage counts control in Settings

**Files:**
- Modify: `Sources/PliUI/SettingsModel.swift`, `SettingsGeometry.swift`, `SettingsLayer.swift`, `SettingsView.swift`, `SettingsCapture.swift`, `Package.swift` (PliUI depends on PliUsage)
- Test: `Tests/PliUITests/SettingsTests.swift`

**Interfaces:**
- Consumes: `UsageDefaults.sharing`, `UsageDefaults.isSharing(_:)`.
- Produces: `SettingsControl.usage(Bool)`; `SettingsModel.sharesUsage: Bool` and `choose(sharing: Bool)`; geometry `usageLabel`, `usageControl` (two segments, `Metric.stepperWidth` wide), `usageNote`.

- [ ] **Step 1: Write the failing tests** in `SettingsTests`:
  - `usageCountsReadAndWriteShareUsage`: a model on empty defaults reads on; `choose(sharing: false)` stores false under `shareUsage`.
  - `theCardFitsTheUsageSection`: `g.minimumHost == CGSize(width: 528, height: 636)`, and `usageControl.minY` is 12 below `usageLabel.maxY`, which is 28 below the option control's bottom. Replace the 530 expectation.
  - `tabReachesUsageBeforeDone`: Tab from the option group lands on the usage group, and the next Tab on Done.
  - `theUsageControlReadsOnAndOff`: its accessibility elements are radio buttons titled "On" and "Off", the chosen one valued.

- [ ] **Step 2: Run** `swift test --filter SettingsTests`. Expected: failures on the new tests.

- [ ] **Step 3: Implement.** The section sits under Option key: label "Usage counts", the two-segment control, then the line "One anonymous count a day with pli's version. Nothing from your sessions." in `Fonts.label` and `textFaint`, `Metric.noteGap` below the control. The foot moves below the line. Keys, focus ring and click behave as the Option key control's do.

- [ ] **Step 4: Run** `swift test --filter "Settings"`, then `swift run pli-capture` for the settings scenes. Expected: pass, and the captures show the section with nothing clipped.

- [ ] **Step 5: Commit** "Add a Usage counts switch to Settings".

### Task 4: Downloads, SPEC and README

**Files:**
- Create: `scripts/downloads.sh`
- Modify: `docs/SPEC.md` (11.5 and 18), `README.md`, `docs/handoff-release.md`, `scripts/public-copy.sh` (add `scripts/downloads.sh` to the public paths)

- [ ] **Step 1: Write `scripts/downloads.sh`:** `gh api repos/Chase235/pli/releases` printing one line per release, `v0.1.0  pli.dmg  N`, with a note line that the count includes Sparkle's update downloads.

- [ ] **Step 2: Run it.** Expected: a line for v0.1.0 with a number.

- [ ] **Step 3: SPEC.** 11.5 gains the Usage counts bullet and the window line reads 528 by 636. 18 gains a "Usage counts" bullet: the two events, their properties, the endpoint, the defaults keys, when checks run, the release-only token, and the anti-goals as rules.

- [ ] **Step 4: README.** Under Install, one paragraph: "Release builds send two anonymous counts to PostHog: one when pli is first opened, and one a day while you use it. Each holds a random install ID, pli's version and the macOS version, and nothing from your sessions. Settings has a switch to turn them off."

- [ ] **Step 5: Run** `swift test --filter Spec` and `bash -n scripts/downloads.sh`. Expected: pass.

- [ ] **Step 6: Commit** "Describe usage counts and add a downloads report".

### Task 5: Release 0.2.0

Waits on the owner's PostHog token and his yes to the Settings words.

- [ ] **Step 1:** Set `usage_token` in `build-app.sh` to the owner's token. Commit "Use the pli PostHog project's token".
- [ ] **Step 2:** Set `CFBundleShortVersionString` and `CFBundleVersion` to 0.2.0 in `Resources/Info.plist`. Commit "pli 0.2.0" with only that change.
- [ ] **Step 3:** Write `dist/notes.md` and run `scripts/release.sh`. Expected: notarized, stapled, `dist/appcast.xml` written.
- [ ] **Step 4:** Install the release with plain Quit first, open pli, and check PostHog's activity view for `installed` and `active` from this Mac within a minute.
- [ ] **Step 5:** `scripts/public-copy.sh`, commit "pli 0.2.0" in `pli-public`. Push and release only on the owner's word.
