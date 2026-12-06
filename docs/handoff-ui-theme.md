# Handoff: ui-theme

Branch `ui-theme`, built on `ui-base` 8402cb9, merged with origin/main 6ae33b3 (review round 1 fixes for PliTerminal, PliProtocol, PliState, PliMatch and PliLayout). No PR opened.

## What landed

The theme handshake of SPEC 8.6 and record section 11, in eight commits.

- PliDesign: `Appearance` says which palette is dark; the xterm cube and ramp are shared by the 256-entry table.
- PliTerminal: a terminal holds a color scheme, answers `CSI ? 996 n`, and names the report bytes a host sends while mode 2031 is set. libghostty-vt answers OSC 4, 10, 11 and 12 itself once the colors are set, so nothing else was added there.
- PliHelperCore: the helper takes `Appearance` (Swift type `TerminalColors`) from any client that is not a viewer, sets default colors, the 256-entry palette and the scheme, answers 996 with `CSI ? 997 ; 1 n` (dark) or `; 2 n` (light), and sends 997 on a change of scheme only while 2031 is set. Until colors arrive it answers with Graphite's, read from the tokens. A program's own color reset hands the host's colors back.
- PliUI: `HelperLink` sends the colors right after Attach on every link, on canvas or off. `SessionManager` follows `AppearanceModel` and sends every open link the new colors and every mirror its palette. `Mirror` and the renderer set the same values, so a color read from a mirror matches the one drawn and the one the helper answers.
- View menu: Match System, Graphite and Day, registered in the CommandRegistry (`AppearanceCommands.swift`), each storing its pin through `AppearanceModel.setPin`. No shortcuts.
- SPEC 11.2 says how the colors reach a helper and where the pin is chosen.

## Tests

1,559 tests in 10 targets, none failing on the last full run. Debug and release builds have zero warnings.

Covered: the helper's OSC 11 answer moves from Graphite's surface to Day's after a TerminalColors message; the 996 reply for both schemes; the 2031 report on change, end to end against the built helper with a scripted program; the mirror's palette follows the appearance; a link sends colors after Attach; a real helper asked for its background before and after a change; the three menu commands set the pin.

Flaky: `SessionSpawnTests.theLastHelpersExitLeavesTheNextStartAlone` failed once in a full parallel run (timeouts on `eventually`), passed alone and on the next two full runs. It spawns real helpers and is load sensitive. Not caused by this track.

## Merge note

The origin/main merge conflicted once, in `SessionManager.swift`: main added `palette` to `AppState` and ui-base added `folders`. Both are kept, and `saveNow` passes both.

## Captures

`pli-capture` renders through Core Graphics, so it shows the palette on the canvas, not the live handshake. Both palettes, 14in at 2x and odyssey at 1x, zero to four leaves, synthetic content only. In `captures/out/ui-theme/` of this worktree (git-ignored):

`leaves-N-14in-graphite.png`, `leaves-N-14in-day.png`, `leaves-N-odyssey-graphite.png`, `leaves-N-odyssey-day.png` for N in 0 to 4.

## Open issues

- The handshake is unit and end-to-end tested, but not seen in a running app against Claude Code's Auto theme. Test it with a synthetic program that sets 2031, then flip the View menu. Never run Claude Code against a real repository for this.
- Captures do not go through CARenderer, so they cannot show the pin changing a live window.
- Accent edge and highlight still differ from the Figma renders (base agent's open issue, canvas and design owners). Needs the owner's eye.
- `SidebarView` is both a PliUI view and `PliState.SidebarView`. SessionManager writes `PliState.SidebarView`.
- No setting stores a choice for scheme reports apart from the pin; Match System follows `NSApp.effectiveAppearance`.

## Next moves

1. When the canvas track merges, run the Auto-theme check above in a built app.
2. When the owner has looked at the captures, settle the accent edge question.
