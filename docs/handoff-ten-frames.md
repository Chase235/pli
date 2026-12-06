# Handoff: ten frames

Name rows were replaced by miniatures in `docs/handoff-spiral-cascade.md`, and everything below about name rows, their height, floor and columns is the record of the change as it was built. The text floor, `textCap`, the cap of ten and the motion of a swap are as written below.

The canvas holds up to ten frames. The frames whose slot keeps the floor show their text, and the rest show their names as rows in the corner the spiral leaves. SPEC 5 is the contract, with 6.3, 8.3, 8.5, 11.5 and 12.2 for what the change touches. The brief is `ten-frames-brief-2026-11-21.md` in the effort folder.

## The engine

`layout` still cuts the spiral the same way, so the pieces never depend on how many frames there are. What changed is what the cuts are for. A count up to `textCap`, the old cap, lays out as before. A larger count takes the most text frames that keep the floor while the remainder after the last cut can hold a row for every other frame, and that remainder holds the rows.

`Engine.walk` makes the cuts once and records how many leading pieces keep the floor. `showsText`, `rowPlan` and `plan` read that walk, so the cap, the layout and the rounding fallback all share it. `LayoutOutput.cap` is now the most frames that lay out, up to ten, with every smaller count laying out too. `LayoutOutput.textCap` is the old number. A count above `cap` is `canvasTooSmall`. Without a cell nothing has a floor, so that path is unchanged and caps at three.

Rows are 48 pt tall and 10 pt apart, stacked from the top of the region and full width. When the region is too short they shorten together, as equal rows, to no less than 32 pt, and below that the region splits into two columns, the left one the longer. A column is at least 200 pt wide, a value the brief leaves open. `LeafLayout.kind` says `.text` or `.name`. A row's strip fills the card inside the side padding, and its grid is empty.

The three row lengths live in `LayoutMetrics` as `row`, `rowFloor` and `rowWidth`, and in `Metrics.NameRow`. A test in `PliUITests` holds the two to each other, and the `PliDesign` and layout tests hold both to the sentences of SPEC 5.

## The canvas

`CanvasGeometry` carries `cap`, `textCap` and a placement per frame that says whether it is a row, with no terminal size for a row. `SessionManager` starts with a cap of ten, so a launch keeps every frame the last one left on canvas until the first layout trims it. Nothing else in the model changed: choosing a frame still swaps it with slot 0, and a row is just a slot past the text frames. The frame that falls into the row's slot becomes a row by position.

`CanvasView.apply` treats a row apart. It never sends the helper a size, so the program inside keeps its last text size and a frame that has only ever been a row keeps the size its helper started at. It lets the renderer go through `FrameDriver.hide`, the same path an off-canvas frame takes, which keeps the last image for the return. Its mirror and link stay, so growing back needs no reattach.

A frame shrinking into a row keeps its renderer for the move. The frame is placed at its shrinking grid, holds its image, and `LeafCard.veil` fades the terminal out on the exit spring. The veil is a plain layer in the card's tone over the grid alone, so the name and number never fade with it. When the move ends the same relayout that sends grids lets the renderer go and clears the veil. A row growing into a frame gets its renderer at once, claims the held image if one survived or shows the card's ground, and sends its grid at the end like any frame that changed size. Under Reduce Motion both ends cut.

A row is an accessibility button. `LeafView.rowLabel` holds what it says, set by `CanvasView.refreshStrip` from `SessionSummary.spokenName`, the wording the sidebar's frame rows share, and cleared when the frame grows back into text. A press goes through `LeafViewDelegate.leafViewActivate`, the path a click takes.

## Settings and captures

The text size line reads `framesShowingText` from the canvas, which is the text cap: "Up to 3 frames show their text on this display". The cap is the most frames that all show their text, and a canvas of four or more frames on the 14-inch shows two, so the line says up to. The canvas holds ten either way.

`pli-capture <folder> ten-frames` writes four, seven and ten frames, a hovered folder that holds a named frame, and settings over ten frames, in both palettes on the 14-inch. `SyntheticHost` now lists up to ten frames, all on canvas, when a capture asks for a count, and the scenes it had before are unchanged.

## What to look at

Layout was verified by `TilingCheck`, which restates the cut walk and the row rules apart from the engine and runs over twenty thousand random inputs, every canvas width to four thousand points and every metric to forty points, with the row metrics among them. `NameRowTests` holds the tables for four to ten frames and the one to ten sweep on three displays at 11, 13 and 16 pt.

On the 14-inch at 13 pt a fourth frame turns the third from a text frame into a row, because the third frame's golden share would be 38 columns. On the 27-inch the third keeps 58 columns. That is the brief's rule applied as written, and SPEC 19 item 23 lists it as an open call.

Frame 10 has no number key, since `Cmd-0` is the text size reset. A click or its sidebar row reaches it.

A peak footprint since launch grows with the sessions the harness opens in turn, 240 MB with three and about 360 to 420 MB with ten, though the footprint at rest is the same 80 MB. The harness opens a session as soon as the last one shows its prompt, so shrinking frames overlap their moves and each keeps a full-size surface for the move. Nothing of that stays at rest. It is reported, not fixed.
