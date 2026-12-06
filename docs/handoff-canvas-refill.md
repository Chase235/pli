# Handoff: canvas refill

Bumped frames come back when the canvas has room. SPEC 6.3, 6.5 and 17 are the contract, with 16.2 and 16.3 for the capture and the measurement. The brief is `canvas-refill-brief-2026-11-22.md` in the effort folder.

## The defect

`CanvasModel.fit` only ever sent frames off canvas. The cap follows the window, and the window lays out small before it takes the full screen, so an early low cap sent frames off, the save wrote the reduced canvas to `state.json`, and a cap of ten later had nothing to restore. At launch the sessions beyond the saved canvas went off canvas as well, so a relaunch never showed more than the saved three.

## The model

A frame off canvas is bumped or parked. Bumped means the cap sent it off, and it returns. Parked means the owner sent it off, or it has no program to show, and it stays until chosen. `CanvasModel` keeps a `parked` set beside `offCanvas`, so the order of `offCanvas` is unchanged and everything that reads it still works.

`fit(cap:)` now makes the canvas right for the cap in both directions. It sends the smallest frames off while the canvas holds more, then returns the first bumped frame from `offCanvas` into the smallest slot while it holds fewer. The frame bumped last is first in `offCanvas`, so it returns first, and frames that were bumped together return in their original order. `activate` and `insert` do not refill, since the frame they place already takes the room. `park` marks a frame parked, `activate` of a parked frame clears the mark, and `remove` clears it.

`wanted` is the frames on canvas followed by the bumped ones. It is what the state file keeps as `canvas`. `CanvasModel.launched` builds the model at launch: every live session not parked goes on canvas in saved order, then `fit` applies the cap, and the rest are parked.

`append(offCanvas:)` is gone. Its one caller was the model's own initializer, which launch no longer uses.

## The manager

`start` builds the canvas with `launched`, then saves if the wanted canvas or the parked list differs from the file, so a state the bug truncated repairs itself on the first launch. `setCap` calls `fit`. `close` calls `fit` after the removal, so a bumped frame takes a freed slot. A session that goes dormant is parked whether it was on canvas or off, so a grow never reaches `restart` and never starts a program. `saveNow` writes `wanted` and the parked list.

`AppState` gained `parked`. A file without it reads as empty, and one this build cannot read reads as empty, as the palette does, so the version stays 1 and no file is lost. It is not validated: an unknown id is ignored where it is used.

## Callers checked

`fit`: `setCap` (the view, once per layout) and `start`. `shrink` is private and runs inside `fit`, `activate` and `insert`. `insert`: `openLeaf`. `activate`: `SessionManager.activate`. `park`: the dormant path in `linkEnded`, now on and off canvas. `append(offCanvas:)`: none left. The state save: `saveNow`, and the launch repair above.

## Tests

`CanvasModelTests.swift` has a suite for the model: shrink then grow in order, a partial grow, parked frames through a grow, a promotion's bump coming back, a close making room, a cap under one, the wanted canvas unchanged through a dip, the launch cases (five live and a saved canvas of three at ten, most recent first, dormant and parked off, a low cap then a grow, twelve at ten), and a random property test that a cap never changes what was asked for and only parked frames stay off.

`CanvasRefillTests.swift` runs the real `SessionManager` against fake helpers: the five-and-three launch, order, a low cap then a grow with every frame attached interactive again, the saved file at a cap of two and again at ten, the next launch after a low-cap save, a parked frame through a launch and a grow, a dormant frame never started by a grow, a frame whose helper is gone while off canvas, a close at the cap, and a new frame at the cap. `CanvasViewTests` adds the app-level case: a window at 560 x 380 with five sessions and a saved canvas of three, then 1800 x 1131, shows all five and saves all five, plus a shrink and grow loop and a ten-frame loop. `PersistenceTests` covers the parked list. `SmokeRunTests` covers the flag.

Some existing tests lowered the cap by calling `setCap(1)` on a manager under a view. The view sets the cap on every layout, so that was never a real cap. They now resize the window to 700 x 900, which holds one frame, through `CanvasStage.resize`. On the 14-inch at 13 pt the cap is 1 at 700 points wide and 10 at 800, whatever the height.

## The smoke run and the captures

`pli --smoke <folder> --sessions 5 --squeeze` narrows the window, checks the saved canvas, widens it, and fails unless every session is back on canvas and showing its prompt. `pli-capture <folder> canvas-refill` writes five frames in the narrow window and at both full sizes, in both palettes. Both are in `captures/out/ui-captures/canvas-refill/`.

## Left

The launch still bumps and returns frames while the window settles: a frame that leaves goes to an events link and comes back with a fresh snapshot. It is correct and costs a reattach per frame. Holding the cap until the window has its final size would avoid it, and was not done, since the brief asks for correctness of what shows and what is saved.

The sessions of the owner's saved state return on the first launch of the new build, since an old file parks nothing. A frame he meant to park before this change comes back once.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
