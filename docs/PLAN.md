# pli plan

Version 0.2, 2026-11-21. Built from SPEC.md version 0.3. Each milestone lands as its own branch and pull request, merges only when its verification passes, and ends with a short demo note and a budget check in its pull request.

## Order

The brief's ten milestones stand, with the session helper added as its own milestone, because every later one depends on it. Independent libraries build in parallel. Spec 0.3 puts the layout metrics, the palettes, depth and the color handshake in milestone 6, the Frames view and its folders in milestone 7, and the folder lift in milestone 11.

| # | Milestone | Depends on | Verification |
|---|---|---|---|
| 0 | Package scaffold: every target, the pinned `GhosttyVt` binary target, `scripts/build-app.sh` | nothing | `swift build` and `swift test` pass on an empty suite; the XCFramework checksum verifies |
| 1 | Layout engine (`PliLayout`) | 0 | golden tables for both displays at 12, 13 and 14 pt; property tests over random inputs; the function never traps |
| 2 | Protocol, state and matching libraries (`PliProtocol`, `PliState`, `PliMatch`) | 0 | codec round trip and fuzz; reducer tests over recorded OSC 7501 streams; fzy's 33 upstream cases pass |
| 3 | Session helper (`PliTerminal`, `PliHelper`) | 2 | integration test: spawn a helper on `/bin/sh`, write input, read output, drop the client, re-attach and get a snapshot that matches the screen; the helper idles with no timers |
| 4 | One frame on screen (`PliRender`, a first `PliApp`) | 1, 3 | the app opens full screen with one frame running a shell through a helper; typing, resize and copy work; a capture renders the frame; quitting the app leaves the session alive and relaunching re-attaches |
| 5 | The canvas: several frames, swap, cap, off canvas, promote, close | 4 | captures of one to four frames on both geometries; swap, promote and close keep every other frame in place; off-canvas frames hold no mirror terminal |
| 6 | Layout metrics, frame cards, label strips, both palettes and depth. First, `LayoutMetrics` in `PliLayout` (SPEC 5) with its golden tables regenerated. Then the token set in Graphite and Day with the appearance setting, the dot grid, the cards with the active edge, the inactive fade and the rest shadow, and the helper's answers to color queries (SPEC 8.6) | 5 | the layout tests pin the regenerated golden tables before any card draws; the regenerated 13 pt `.cell` and `.pixel` rows replace the estimates in SPEC 5, in the 0.2 table's four-column form, and `theSectionsGoldenTableIsWhatLayoutReturns` runs again with its `.disabled` trait removed; captures in both palettes show mark, name and number per frame, the active edge and the inactive fade; contrast checks report every text token on its grounds in both palettes, `accent` and `accentText` pass their floors, and every state mark clears 3 to 1 on `surface` and `surfaceRaised`; no shadow comes from layer alpha: every layer that casts a shadow has a `shadowPath`, and a frame that resizes carries baked nine-slice images (SPEC 15.4); a scripted program that sets mode 2031 gets the 997 report when the appearance changes |
| 7 | Sidebar: Favorites, the view switch, Worktrees, and the Frames view with folders | 6 | captures of both views and of a hovered folder row in both palettes; favorites, folders and their open state persist across a relaunch; keyboard navigation, Left and Right on folder rows, and New Folder work with no mouse; a collapsed folder shows its most urgent mark |
| 8 | Git: worktree lifecycle and live status (`PliGit`) | 0, then 7 for the rows | parser tests on fixtures; a temporary repository changes and the row updates from FSEvents within the debounce cap; the removal check refuses dirty and unpushed worktrees |
| 9 | Agent state and the attention queue | 3, 7 | a scripted program emits OSC 7501 states and the marks follow; `Cmd-J` walks the queue in order; an off-canvas waiting session keeps its ring bright |
| 10 | Command palette and the full keyboard map | 7 | every action reachable by keyboard; ranking tests; the palette opens with no animation |
| 11 | Motion pass, with the folder lift | 5, 7 | strip captures of a swap sampled along the spring and of a folder lift, and captures in both palettes of a folder hover with its frames lifted (SPEC 16.2); retargets keep velocity, and a lift retargeted mid-rise starts from its presentation value; a pointer swept past three folders at a normal pace lifts no frame; switching apps mid-hover drops the lift; Reduce Motion makes moves instant and the lift an instant change of tone and shadow with no rise; no hitch over one refresh; no shadow renders offscreen |
| 12 | Performance pass | all | the budget table in SPEC 16.3, measured and reported with real numbers |

## Loops after the build

The owner asked for repeated passes on efficiency and code strength. After milestone 12, each round runs independent reviews of the whole tree on correctness, concurrency and lifetimes, memory and allocation, idle behavior and wakeups, and failure handling. Each finding gets an independent check before it counts. Confirmed findings are fixed on a branch with a test that fails first, then the budget is measured again. The rounds stop when two rounds in a row find nothing confirmed and every budget item passes.

## Working rules

- Tests come first for every library. Each new behavior gets a failing test, then the code.
- No dependency beyond `GhosttyVt` without a recorded reason.
- Comments are rare and say why, never what.
- Captures run on synthetic sessions only.
- Every milestone pull request lists what it measured and what it did not.
