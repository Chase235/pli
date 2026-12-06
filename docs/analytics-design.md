# Design: download and user counts

Status: approved by the owner, 2026-12-05.

## Intent

The owner wants to know how many people download pli and how many use it: daily, weekly and monthly users, and nothing deeper. His words: "I only really want to track downloads, bare bones usage (e.g. daily users, monthly users, etc)." The counts go to his personal PostHog account. Sign-in was dropped the same day, so every count is anonymous.

## Goals

- Downloads per release, from GitHub's own counts.
- Installs, and daily, weekly and monthly active users, in PostHog.
- A Settings control that turns the counts off.

## Non-goals

Product analytics: commands, frames, rooms, settings changes, crash reports, session replay, feature flags. Sign-in and accounts.

## Anti-goals

- Anything from inside a terminal leaves the Mac: text, input, prompts, paths, folder, repository, branch, worktree or frame names, environment values, or the Claude account a room uses.
- A local build, a test, the smoke run or a capture sends anything.
- Any cost at rest. No timer, no queue, no work on the drawing or typing path, and a launch never waits on the network. SPEC 16.3's rule of no repeating timer stands unchanged.

## Approaches

- **A. posthog-ios in a module.** Bedford's route. The owner leaned to it while the plan was product analytics, but it flushes on a repeating timer, against SPEC 16.3, and brings crash capture and a queue that counts do not need.
- **B. pli's own sender (chosen).** One HTTPS request to PostHog's capture API when there is something to count, at most a few a day. No outside package, no timer, no queue.

The owner chose B once the goal narrowed to counts (2026-12-05).

## The design

**Downloads.** GitHub counts each download of every release asset. `scripts/downloads.sh` prints `pli.dmg`'s count per release through `gh api`. Sparkle's update downloads fetch the same file, so the count is downloads plus updates.

**Two events.**

| Event | When | Properties |
|---|---|---|
| `installed` | the first launch of a release build on this Mac | `version`, `macos` |
| `active` | the first time pli is used on a calendar day, in the Mac's time zone | `version`, `macos` |

Both carry the install's random id as the distinct id and `$process_person_profile: false`, so PostHog keeps no person profiles. `macos` is major.minor, such as "26.1". Nothing else is sent. PostHog's daily, weekly and monthly active users read from `active` by unique id.

**When pli checks.** At launch, when pli becomes the active app, and when the Mac wakes. Each check compares today's date with the last day sent. Nothing on the typing or drawing path checks, and nothing runs on a timer. A Mac that keeps pli frontmost across midnight without sleeping counts the new day at its next activation or wake.

**Sending.** One JSON POST to `https://us.i.posthog.com/i/v0/e/` on an ephemeral `URLSession` with no cookies or cache, a 15 s timeout, at utility priority, off the main thread. A day or an install is marked sent only when PostHog answers 2xx, so a failure retries at the next check. Nothing is queued on disk.

**Stored in user defaults** under `com.chasegobble.pli`: `usageID` (a random UUID made on first use), `usageInstalledSent` (bool), `usageLastActiveDay` (yyyy-MM-dd), and `shareUsage` (bool, on when absent).

**Release builds only.** `build-app.sh` writes `PliUsageToken`, PostHog's public write-only project token, into the Info.plist only under `PLI_RELEASE=1`, as it does the update feed. With no token in the bundle, pli never sends. Tests, the smoke run and captures never construct the sender.

**Settings.** A section under Option key, in its form: a label, an On and Off control, and one line in SF Pro 11 `textFaint` under it. The words, the owner's pick of 2026-12-06: label "Usage counts", options "On" and "Off", and two lines, "Counts each install and each day you use pli, with its version and macOS." and "Nothing from your sessions." The card's minimum window grows to fit, and SPEC 11.5 changes with it. Off sends nothing from that moment.

**Docs.** SPEC 18 gains the counts: the two events, the anti-goals as rules, the defaults keys. SPEC 11.5 gains the control. `README.md` gains one paragraph on what is sent and how to turn it off.

**Tests.** The payload holds exactly the distinct id, the event, `version`, `macos` and `$process_person_profile`; `installed` sends once and `active` once a day; a failed send retries at the next check; no token or sharing off sends nothing; the Settings control reads and writes `shareUsage`. No test touches the network: the sender takes a transport closure.

## Needs the owner

- In PostHog, signed in with his personal login: an organization "pli" with a project "pli" on US Cloud, apart from Bedford's. In the project settings, turn on "Discard client IP data" and set the time zone to America/New_York. Then send the project token (it starts `phc_`).
- His yes to the Settings words.

## Left to the builder

The module's shape and name, how the checks hook into the app's activation and wake notifications, and the release that carries it: 0.2.0, cut with `scripts/release.sh`.
