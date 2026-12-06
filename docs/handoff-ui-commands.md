# Handoff: ui-commands

Branch `ui-commands`, cut from `ui-base` (8402cb9) and merged with `origin/main`. This track owns the keyboard map, the command palette, the attention queue, the marks wiring and the Dock bounce. Nothing here is a PR yet.

## What is built

The keyboard map has one source, `CommandCatalog`, which lists every row of SPEC 14 plus the two palette-only commands. `MainMenu`, the palette and the contract test all read it. A part of the app that owns an action registers a `Command` under the same ID and replaces the disabled placeholder in place.

The palette is `CommandPalette` (controller), `PaletteModel` (rows, selection, ranking), `PaletteView` (the card) and `PaletteGeometry` (sizes, all from `PliDesign.CommandPaletteDesign`). It opens on Cmd-Shift-P as an overlay `CardLayer` at overlay depth, with no animation on open, filter or close. Return runs the selected row after closing and handing focus back, Escape or a click outside closes it. Ranking is PliMatch's: exact prefix, fzy score, recency, then entry order.

Recent use lives in the state file as `PaletteUse` (SPEC 17), through `SessionManager.paletteUse` and `setPaletteUse`. The user defaults are not touched. `setPaletteUse` is the one edit this track made inside a file another track owns, because `palette` was private.

The attention queue is Cmd-J (blocked, then error, then done, from PliState) and Cmd-Shift-J (swap back). `SessionMarks` binds the helper's agent-state events through `SessionsModel` to every `MarkLayer`. `AttentionBell` bounces the Dock once when a session starts waiting while pli is not active. `RemoteControl` sends `/remote-control <repo>/<worktree> frame N` to an idle or done Claude session.

## Tests

Contract: `KeyboardMapTests` reads the SPEC 14 table and checks that the catalog covers every row, that each shortcut has its own menu item, and that a spread of key events reaches its command through the menu bar. Also `PaletteModelTests`, `CommandPaletteTests`, `PaletteGeometryTests`, `AttentionJumpTests`, `AttentionBellTests`, `SessionMarksTests`, `RemoteControlTests` and `PaletteUseStoreTests`.

## Captures

`swift run pli-capture <absolute folder> palette` writes `palette-open-<palette>.png` and `palette-query-<palette>.png` over a synthetic three-frame canvas. Output goes to `captures/out/ui-captures/commands/`, which is git-ignored. Captures draw through Core Graphics, as the base did, not CARenderer.

## Seams and open items

The palette's target sources (`CommandPalette.targetSources`) are empty beyond frames and folders. The sidebar track adds worktrees and favorites by appending a source.

Placeholders still disabled until their owners register them: settings, newWorktree, newFolder, pinWorktree, find, clearScrollback, switchSidebarView, focusSidebar. Each keeps its stable ID and shortcut, so registering the same ID is the whole job.

`SessionSpawnTests.theLastHelpersExitLeavesTheNextStartAlone` is timing-dependent. It passes alone and usually passes in the full run, and under load its 600 ms wait can lose to the helper's 0.4 s sleep. It belongs to the theme track's files and was not changed here.
