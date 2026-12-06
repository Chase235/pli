# Handoff: sidebar track (ui-sidebar)

Branch `ui-sidebar`, started from `ui-base` (8402cb9), merged with `origin/main` after review round 1. Scope is SPEC 0.3 section 11 and the decision record's sections 8, 8b and 9. This file is for whoever merges the track and for the canvas, commands and theme tracks that touch its seams.

## What is built

The sidebar is a card in the layout's sidebar rect. Every part of it is layers inside the card, so a capture draws it with the card. One transparent view over the list takes the pointer, the keys and accessibility, and one tracking-area view per row holds hover.

Favorites sit under the label as repository and worktree rows and persist through the session manager. The Worktrees and Frames switch persists the same way. The Frames view lists folders first in the order made, then loose frames by number, with members indented 14 pt, a count pill and hover band on each folder row, and a collapsed folder's most urgent mark at its right edge. The Worktrees view lists repository, worktree, then sessions, with branch, a dirty mark and ahead and behind counts read live from PliGit. The wordmark is centered with its baseline 45 pt above the card's bottom edge, and the list scrolls above it with 24 pt clear.

Keyboard: Down, Up, J and K walk the favorites then the list, Return opens or toggles, Left and Right collapse and expand a folder, P pins the focused worktree, Delete asks the app to remove the row, Escape hands keys back to the active frame. Cmd-L focuses the list and a focus ring drawn by pli shows only while the list holds keys. A click never takes keyboard focus.

Hovering a folder row, or focusing it, calls the `LiftCoordinator`. Leaving, losing keys, switching to Worktrees and the window resigning key all settle. Tracking areas use `mouseEnteredAndExited`, `activeInKeyWindow` and `inVisibleRect`, never `mouseMoved`.

Commands registered into the `CommandRegistry` over the app's disabled placeholders: New Folder (Cmd-Shift-N), Move to Folder, Rename Folder, Ungroup, Switch Sidebar View, Focus Sidebar, Pin Worktree.

## Files

`Sources/PliUI/Sidebar*.swift` holds the view, controller, list model, layers, row views, text, commands, host seam, capture scenes and Worktrees rows. `WorktreesModel.swift` is the git reader and watcher. `SessionManager+Sidebar.swift` makes the session manager the sidebar's host. `Sources/PliDesign/SidebarMetrics.swift` holds the sidebar's spacing as data, held to SPEC 15.3 by `SidebarMetricsTests`. Tests are `Tests/PliUITests/Sidebar*Tests.swift`, `WorktreesModelTests.swift`, and `Support/SidebarSupport.swift`.

## Edits outside the sidebar's own files

Two, both small, both needed because nothing connected the sidebar to the app.

`AppController.applicationDidFinishLaunching` gains one line after the command observation is set: `canvas.sidebar.connect(host: manager, lifts: canvas, commands: commands, worktrees: WorktreesModel())`. It must stay after the observation so registering the sidebar's commands rebuilds the menu. The commands track owns this file and should keep the line when it merges.

`SessionManager` makes `favorites` and `sidebarView` internal instead of private, writes `PliState.SidebarView` because PliUI now has its own `SidebarView`, and the merge with main kept the new `palette` field beside them.

## Seams other tracks should know

The sidebar reads git only while the Worktrees view shows. `WorktreesModel.stop()` ends every stream and drops its entries, and `start` is a no-op when the same places are already running. Nothing repeats between changes. Each stream's own quiet period folds a burst of events into one batch, and the model rereads one worktree for a worktree batch, the main worktree for a head change, and every worktree when a ref moves.

`SidebarView.connect` takes the `LiftCoordinator` as a weak reference. `CanvasView` already conforms, so the canvas track keeps `LiftTracker` and replaces `LeafView.isLifted` as it plans.

The default saved view is Worktrees, so a fresh install opens there. Tests that want the Frames view call `setSidebarView(.leaves)` first.

## Verification

Full suite passes: 1,670 tests in 10 targets after merging origin/main, none failing. Debug and release builds finish with zero warnings.

Captures are written by `PLI_RENDER_PNG_DIR=<folder> swift test --filter SidebarCaptureTests`, using synthetic sessions only, through Core Animation's own renderer so the card's shadows draw. Scenes are frames, worktrees, folderHover, folderCollapsed and focus, each in graphite and day. Output folder used: `captures/out/ui-captures/sidebar/`. Compared by eye against `sidebar-graphite-2x.png` and `sidebar-day-2x.png`: header, switch, row rhythm, pills, indents and number column match. The wordmark was not measured against the 8b render beyond its baseline and clearance tests.

## Open issues

The accent edge and highlight on the active card follow the spec text, not the Figma renders, which draw both as inner shadows. That belongs to the card and needs the owner's eye.

A hovered folder in the real app lifts its frames only once the canvas track replaces `LeafView.isLifted`'s instant switch with the card spring.

The Worktrees view shows a folder git cannot read as a single standalone row with no branch.

Drag is row onto folder, member out to the loose area, and a selection moves together. A drop above the list moves nothing.

Two flaky tests were seen on the base run and not here: `FallbackGrowthTests.clustersWithAMissingBaseNeverGrowCoreTextsCaches` under parallel load, and one unidentified PliUITests failure. Neither showed in the final runs.
