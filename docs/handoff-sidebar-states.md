# Handoff: sidebar states

Branch `sidebar-states`. The brief is `sidebar-states-brief-2026-11-22.md` in the effort folder. SPEC 5, 11.7, 11.8, 12.2, 14, 15.1, 15.3, 16.2, 17 and 19 (item 24) carry the contract.

## The defect

A frame's number is its place in the spiral with the active frame first, and the Frames view listed loose frames by number. Activating frame 3 made it number 1, so its row jumped to the top and the highlight, which was on the right row all along, appeared never to leave it. The rows reordered under the pointer on every activation.

`SidebarActiveRowTests` reproduced it first, against the unchanged code: eight tests, all red on row order or on the highlight following it.

## What changed

Rows have a stable order. `SessionSummary` gained `creationOrder`, which the session manager assigns from each record's `created` time, with the session's identity breaking a tie. It reads as the number when none is given, so every existing caller is unchanged. `FramesList` lists folders in the order made, a folder's members in the order they joined it, then loose frames by `creationOrder`. The Worktrees view orders a worktree's sessions the same way. The number on each row is still the shortcut.

The active fill already followed `isActive`, so with the order fixed it sits on the active frame's row by every route. The tests cover a click, a number key, the palette, Cmd-J, an off-canvas frame brought on, a new frame, and a relaunch.

Hover is a controller state, `hoveredRow`, beside the folder-only `hovered` that still drives the lift. Every row a click answers has a tracking area (`mouseEnteredAndExited`, `activeInKeyWindow`, `inVisibleRect`): frames, sessions, worktrees, favorites and folders. A repository heading and the empty favorites line track nothing. A non-active hovered row takes the new `rowHover` token in the active fill's shape and its faint text steps up to `textDim`. The active row ignores hover. Folder rows keep their `surfaceRaised` band. Nothing animates and nothing runs at rest.

Cmd-S is `sidebar.toggle` in `CommandCatalog` and the registry, group View, with the title Hide Sidebar or Show Sidebar. `AppController` re-registers the command when `SessionManager.onSidebarVisibilityChange` fires, so the menu and palette read the new title, and a hidden state loaded at launch reads Show Sidebar from the start. `SessionManager.sidebarHidden` is saved as `sidebarHidden` in `state.json`.

The engine takes `LayoutInput.showsSidebar` (true by default). Hidden, the sidebar rect is empty at the content rect's left edge and the canvas is all of the content rect. `CanvasGeometry` computes the card's resting place past the window's left edge, `Metrics.Sidebar.slideClearance` (12 pt) clear of its rest shadow. `CanvasView` passes the flag to the cap and the layout, so the cap follows the width and bumped frames return. The card's layer rides an additive spring on `Motion.relayout` with the frames, in the same transaction that starts the one-shot wake. When the wake ends the move, a layout with nothing left to move hides the view. Reduce Motion, a launch and a window resize land at once. Hiding clears the hover and lift and lets `focusActiveLeaf` take the keys back.

## Files

Engine: `Sources/PliLayout/LayoutInput.swift`, `Engine.swift`, `Layout.swift`. Design: `ColorTokens.swift` (`rowHover`), `SidebarMetrics.swift` (`slideClearance`). State: `AppState.swift`. App: `SessionsModel.swift`, `SessionManager.swift`, `CanvasGeometry.swift`, `CanvasView.swift`, `AppController.swift`, `CommandCatalog.swift`, `CommandRegistry.swift`, `SidebarController.swift`, `SidebarRowLayer.swift`, `SidebarRowView.swift`, `SidebarView.swift`, `SidebarList.swift`, `SidebarWorktrees.swift`, and the captures in `SidebarCapture.swift`, `CanvasCapture.swift` and `Sources/PliCapture/main.swift`.

Tests are `SidebarActiveRowTests`, `SidebarHoverTests`, `SidebarHiddenTests`, `SidebarToggleCommandTests`, `HiddenSidebarTests` (layout), and additions to the color, metrics, persistence, geometry, capture, keyboard map, menu, palette and timing suites. Three existing tests changed because the rule changed: members list in the order they joined (was by number), frame rows now track the pointer, and the end-to-end sidebar test gives its two sessions distinct creation times.

## Verification

Captures come from `pli-capture <folder> sidebar-states`, synthetic sessions only, in `captures/out/ui-captures/sidebar-states/`. Compared by eye against the brief: the third-active Frames view keeps pricing-v2, cache-eviction and onboarding-flow in place with the lit row third in the folder and the number 3 on fix-ledger-totals; the hovered row shows a band clearly under the active fill's weight in Day and close to it in Graphite; the hidden window at 4 and 10 frames fills the 1780 pt content rect, and the 14-inch's third frame keeps its text at four frames.

Measured: `rowHover` is 1.054 to 1 from `surface` and 1.063 from `surfaceRaised` in Graphite, 1.074 and 1.075 in Day. `text` reads 13.55 and 10.23 to 1 on it, `textDim` 6.50 and 6.15, and Day's `textFaint` 4.23, which is why faint text steps up. Ten frames lay out without the sidebar in 0.28 microseconds (pixel) and 0.62 (cell) in a release build, under the 2 microsecond budget. After a slide settles no wake is pending and the card's view is hidden.

## Left

Hover and active are close in tone, by the brief's rule that hover sits between the card and the active fill. The number's brass and the brighter text carry the difference. The values are open for the owner (SPEC 19, item 24).

A name row narrower than its frame's name showed no name at all (frame 4 in the hidden 14-inch captures, 256 pt wide). The cause was the label strip's attributed string: Core Animation draws nothing for one that carries its own font once the line must be cut short. The strip now sets a plain string and puts the face and color on the layer, and `LabelStripTests` holds a narrow strip to drawing the front of the name. The sidebar's `TextLayer` sets attributed strings the same way, so a sidebar row whose name is wider than its room may draw blank in the same case. That is open and was not touched here.

Cmd-L, Shift-Cmd-L, New Folder, Move to Folder, Rename Folder, Ungroup and Pin Worktree are disabled while the sidebar is hidden, and `focusList` returns early, so a hidden list never takes the keys. `SidebarHost` carries `sidebarHidden` for it.

A folder row's band stays `surfaceRaised`, the active fill's own token. It never marks an active row, so it was left as SPEC 11.2 had it.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
