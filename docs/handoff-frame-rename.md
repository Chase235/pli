# Handoff: rename a frame from the sidebar

Branch `frame-rename`. The brief is `frame-rename-brief-2026-11-22.md` in the effort folder. SPEC 6.1, 8.5, 11.1, 11.3, 13, 14, 15.3, 16.2, 17 and 19 (item 27) carry the contract.

## The problem

A frame's name is its worktree's last folder, and a frame opened in the home folder is named "~". The owner's live frames all run in his home folder, so every row and every label strip read "~". Folders renamed in place already. Frames did not.

## What changed

A frame's name is `SessionRecord.name`, which the state file already saves, so a rename survives a relaunch and a reboot with no schema change. `SessionManager.renameFrame(_:to:)` trims the name to one line, restores `LaunchPlan.name` of the worktree for an empty name, writes nothing for an unchanged one, and otherwise sets the record, publishes, refreshes the strips through the observer and schedules a save. `SidebarHost` gained `renameFrame`.

The renaming state in `SidebarController` is now `SidebarRename`, a folder or a frame, and the one inline editor in `SidebarListView` serves both. `SidebarListView.editorFrame` computes where the field sits, so the live field and the capture's stand-in share one rule. A frame's field covers line 1's name only: it starts 2 pt before the name (the field's own text inset, `Metrics.Sidebar.editorTextInset`), stops short of the number, and is 22 pt tall (`editorHeight`), centered on line one. The mark, the number and line 2 stay.

Three routes start it: a double-click on a frame row in the Frames view (the first click activates, as any click does), "Rename Frame" in the frame row's menu, and "Rename Frame" in the palette (`CommandID.renameFrame`, no key). The palette command acts on the focused row while the list holds the keys, else the active frame, and shows Frames first when Worktrees shows. It is disabled while the sidebar is hidden and when there is no frame. Nothing starts a rename in the Worktrees view.

Return commits and Escape cancels. A click on another row commits what was typed and still does what the click does, and the field ending by a click elsewhere in the window commits through `controlTextDidEndEditing`. Closing that frame, Cmd-S, switching views, and opening settings, the palette or the quit card cancel. The registry's `observePerforms` carries the command routes. A quit that does not come through a command (the Dock) cancels through the quit presenter's `closeOthers`. `CanvasView.focusActiveLeaf` returns early while the field is up, so a relayout never takes its keys, and `SidebarController.handle` answers only Escape while renaming.

The field's caret takes `text` and its selection `hairlineActive`, as the palette's field has them (`NSTextView.takePliColors`, now shared by both).

The strip and name row read a given name alone. `FrameLabel` holds the rule, `CanvasView.label` and `CaptureLeaf.frame` call it: a name that equals `LaunchPlan.name` of the worktree keeps "repository / worktree", any other name stands alone, and renaming back to the worktree's name returns the pair. No new field. Accessibility labels and the sidebar's second line still name the repository.

## The blank-row defect

`TextLayer` now sets a plain string with its face and color on the layer, as `LabelStrip` has since #32. A tracked label (Favorites, settings labels) keeps an attributed string, since a plain string cannot carry tracking and those are short words that never truncate. `SidebarRowTextTests` renders a frame row at 520, 260, 200 and 150 pt with a 47 character name and holds the narrow rows to drawing the front of it. Run against the old `TextLayer`, the 260, 200 and 150 pt rows drew nothing in both palettes. Tests that read a text layer's attributed string now read it through helpers in `Tests/PliUITests/Support/LayerText.swift` that accept either form.

## Files

Design: `SidebarMetrics.swift`. State and app: `SessionManager.swift`, `SidebarHost.swift`, `SidebarController.swift`, `SidebarListView.swift`, `SidebarRowLayer.swift`, `SidebarView.swift`, `SidebarCommands.swift`, `CommandCatalog.swift`, `SidebarText.swift`, `FrameLabel.swift`, `FieldEditorColors.swift`, `PaletteView.swift`, `CanvasView.swift`, `AppController.swift`. Captures: `SidebarCapture.swift` (two scenes, the stand-in, the synthetic host's rename), `CanvasCapture.swift` (`CaptureLeaf.frame`), `Sources/PliCapture/main.swift`.

Tests: `FrameRenameTests` (start routes, editor, cancels, keys), `FrameRenameStateTests` (the manager, persistence), `FrameLabelTests`, `SidebarRowTextTests`, and additions to the metrics, capture, quit-app, command and hidden-sidebar suites. Existing tests changed for the new command and menu item, the `SidebarRename` type, and the text helpers.

## Verification

Captures come from `pli-capture <folder> frame-rename`, synthetic sessions only, in `captures/out/ui-captures/frame-rename/`: the sidebar with the editor open and after the rename, the window the same two ways on the 14-inch at 2x and the Odyssey at 1x, and the third and fourth frames' strips cropped from each, in both palettes. Compared by eye against the brief: the editor sits over "cache-eviction" with the whole name selected and the mark, number 3 and "harbor · idle" untouched; after the rename the row reads "pricing work" and the next row cuts "onboarding flow rewrite for t..." at its number with an ellipsis; the strip before reads "harbor / cache-eviction" and after reads "pricing work" alone, in the sidebar's row and in the name row on the 14-inch.

Measured: text on `hairlineActive` reads 9.20 to 1 in Graphite and 6.81 in Day, and on `surfaceRaised` 12.75 and 9.52, all over 4.5. The field is 22 pt tall, centered 15 pt below its row's top, and ends 4 pt above line two's center. After a commit no field editor holds the window, no layer in the list animates, and no save is pending beyond the one the rename scheduled. An unchanged name schedules none.

## Review

A reviewer reproduced four findings, fixed one commit each.

1. A scroll with the field up. The field already moved with its row, but it painted outside the list's clip, over the card's top margin and past the card, with the keys still on it. The list view now clips to its bounds, so the field, folder or frame, shows only inside the list's area. The edit stays open, as Finder's does. SPEC 11.1.
2. A second rename while one is open. `SidebarController.begin` cancelled the open edit and threw away what was typed. It now commits the open edit first, with the field's live text, which the list hands over through `SidebarController.editedText` as the click path does. The text comes from the field editor, since the field's own value is written only when editing ends, so `mouseDown` reads it the same way now. SPEC 11.1.
3. A third click. `SidebarController.click` opened the field for any click count of 2 or more, so the click after a commit reopened it. It opens it for a count of exactly 2. SPEC 11.1.
4. The commands that change the active frame. Cmd-1 to Cmd-9 (`.selectFrame(n)`; there is no `.activateFrame`), Cmd-J (`.nextWaitingFrame`) and Cmd-Shift-J (`.previousFrame`) left the edit open while the active frame changed and the row's number moved under the field. `SidebarView` now has `commitsRename` beside `endsRename`: these commands commit the edit with what was typed, before they run, and a command that cannot run (frame 9 with three frames) leaves it open. SPEC 11.1 and 19 item 27.

## Left

Open for the owner (SPEC 19, item 27): whether an empty name restores the worktree's own, as built, or is refused.

Left to the lead: the caret and selection colors. The commands that make another frame active now commit the edit (Review, item 4).

The editor was exercised through its controller, its delegate and synthetic events in a test window, and the captures draw it as a stand-in layer. It was not driven by a person in the running app.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
