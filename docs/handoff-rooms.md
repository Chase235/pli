# Handoff: rooms

Branch `rooms`, on `session-reconnect` at 7958748. The owner's calls D1 to D8 of 2026-12-05 are the design of record, in `rooms-ideation-2026-12-05.html` in the effort folder. SPEC 11.13 carries the contract, with 2, 4, 11, 11.5, 14, 15, 16, 17 and 19 brought in line.

## What changed

pli holds two rooms in one window, Work and Personal, one to each Claude Code login. The sidebar's switch reads "Work | Personal", `Cmd-Shift-L` flips it, and the hidden room's segment carries its most urgent mark. Each room keeps its own canvas, list, folders and palette: Work shows Day and Personal shows Graphite. A frame belongs to the room it opened in for its life. A Work frame starts with `CLAUDE_CONFIG_DIR=~/.claude-work`, and an Personal frame starts with it removed. The hidden room's sessions keep running, their links stepped down to events. `Cmd-J` crosses rooms, and the gauges read the room on screen.

`pli open <folder>` asks the running app, by a distributed notification, to open a frame in the shown room or bring forward the one open there. A path that is not a folder exits 66.

Scraps left pli: `ScrapsCore`, `Phone/`, the room, its keys, its menu and its settings pane. The Scraps repository was never changed, so it still holds its own core and phone app; what pli added to its copy stays in this repository's history. The Worktrees view, the repository search and the appearance pin went with it. Settings is down to icons, text size, Option key and Done, 528 by 530 pt.

## Files

State: `Room.swift` (new), `AppState.swift`, `SessionRecord.swift`, `Folder.swift`. App: `SessionManager.swift`, `SessionManager+Sidebar.swift`, `SessionsModel.swift`, `LaunchPlan.swift`, `AppearanceModel.swift`, `CanvasView.swift`, `SidebarController.swift`, `SidebarView.swift`, `OpenRequests.swift` (new), `AppController.swift`, `SmokeRun.swift`, the settings files, the command catalog and menu. CLI: `Command.swift`, `main.swift`, `OpenRequest.swift` (new), and `OpenNotice.swift` (new) in PliProtocol.

Tests: `RoomsTests` (new), and the rooms cases in persistence, appearance, sidebar, settings, keyboard map, CLI, smoke run and end to end. The end-to-end test reads each room's palette and login through the real helper.

## Verification

`swift test`: every target passes, 981 tests in the UI suite.

Smoke, release build, `--rooms --sessions 10 --rest 60`, five sessions in each room. 14-inch, 2 runs: 112.0 and 87.6 MB with helpers at rest, the switch to Work at a median of 0.7 to 0.9 ms and a longest of 2.1 ms. Odyssey, 1 run: 86.7 MB, a median of 1.4 ms and a longest of 5.2 ms. Every switch lands inside one 120 Hz frame, and the display link stops at rest. SPEC 16.3 has the rest.

Captures, `pli-capture <folder> sidebar-states`, in `captures/out/ui-captures/rooms/`: the Personal room, the Work room and Personal with a Work session waiting, in the sidebar and the window, each room in its own palette on both displays. Checked by eye.

## Left

The first refresh after a return reads 0.0 ms, because the shown room's snapshots arrive on a later turn of the run loop. The smoke run should wait for them before it times that draw.

The first 14-inch run peaked at 374 MB during launch against 213 and 232 in the others. The budget reads the footprint at rest, so it passes, but the launch peak is worth a look.

Outside this repository and still owed: `fin` calling `pli open` after Worktrunk (D7), and Work's `settings.json` linked to the default login's with Claude's theme on Auto (D2).

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
