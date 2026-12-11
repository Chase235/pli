# Handoff: the launch splash

The splash that plays before the interface, in SPEC 12.5. The brief is `splash-brief-2026-11-21.md` in the effort folder. This page covers how the parts fit, what the choices cost, and what to look at.

## The parts

`Splash` in PliDesign holds every value: the 720 x 408 pt window of the image and its 64 pt shadow margin, the 16 pt corner, the loader's scale, place and colors, the times, the two curves and the timeline as data. `Splash.steps` lists six keyframes, and `Splash.keyframes(_:)` cuts them into the three channels: the fill, the warmth and the opacity. `Keyframes.value(at:)` evaluates a channel on the same cubic Bezier Core Animation uses, so tests and captures can ask where the fill stands at 2.2 s. `Logo` in PliDesign holds logo A's geometry, its session as screens and beats, and the run that plays them (`Logo.Run.splash`, and `Logo.Run.hover` for the sidebar). `LogoDrawing.swift` turns them into paths.

`SplashScene` in PliUI builds the layers from the bottom: three shadow plates, the image and the logo, a `WordmarkLayer` two points to a unit. It is one window-sized root, so a fade of its opacity fades the shadows with the image. `play` asks the logo to play the splash's run, adds the fill's warmth and the fade, and nothing else moves.

`SplashController` owns the window and the scene. `SplashWindow` is borderless, clear and above other windows, joins every Space and the full screen Space, and takes the keys and clicks that skip it. The controller arms one one-shot wake at 4.0 s and ends the splash when it fires or sooner.

`AppController` takes `splash: SplashSettings?`, the one switch. The app passes settings, and tests, smoke runs and captures pass nil. `PLI_NO_SPLASH` in the environment turns it off for a run of the app. With the switch off, or when `Resources/splash.png` cannot be found, the main window shows at once as it did before.

`SplashCapture` draws the scene offscreen at a time on its timeline, and `pli-capture <folder> splash` writes the frames.

## The launch flow

The controller builds the main window as before and holds it out of sight: helpers connect, the sessions restore, and the canvas keeps its launch hold, so the first grids still wait for the full screen size. The splash shows and plays. When the fill's warmth ends, at 3.4 s, the controller hands over: the main window is ordered front and made key, the existing key handler asks it to enter full screen a turn later, and the splash fades out over it. At 4.0 s the splash ends and releases everything. A key or a click skips to the handover at once with no fade. If the warmth's completion never arrives, ending the splash hands over, so the window can never stay hidden. If the app is not the active app at the handover, the window is ordered front without taking the keys and enters full screen when the app is next activated. The launch smoke run fails on that, since a run that never reaches key and full screen has not measured the launch.

The splash window is set to join all Spaces and the full screen Space, so that when the main window enters full screen and macOS moves to its Space, the splash comes along and finishes its fade over the interface. That is the intent, and it has not been seen on a recording.

## Decisions to look at

The shadow is the splash's own, not the system's. The brief asked for the system's window shadow, but a window shadow cannot fade with a layer, and the efficiency rule asks for shadows cast from a `shadowPath`. The window is the image plus a 64 pt clear margin, the three overlay layers of SPEC 15.4 fall in it, and fading the root fades the shadow with the image. The image draws at 720 x 408 pt from a 1440 x 816 px file, centered on the screen that holds the pointer.

The image changed on 2026-12-11, by the owner's pick of round 1 in Figma (option C): the mountain lake and its drawing gave way to a rooftop view across Brooklyn to the Manhattan skyline, by Joshua Armstrong on Unsplash (vTLlnCEr9DI), free under the Unsplash License. Its credit is `Resources/licenses/splash.txt`. The crop is the source's full 2880 px width, rows 10 to 1642 of 1856, drawn down to 1440 x 816. That row offset puts the image's center in the middle of the stone band under the building's cornice, source rows 808 to 844. The fill `#FFD2AB` is the mean of the brightest 3 percent of the pixels and the warm fill `#FEC295` the mean of the sky's lowest band above the skyline.

The bar became logo A the same day, by the storyboard the owner approved (Figma, "pli · logo loader · round 1"). The logo stands at the image's center two points to a unit, 169.23 pt wide, its box centered across and its letters' body centered down, so the descender hangs as it would on a line of type. Its ink is the track, white at 0.28. Two masks carry the sweep, one over the fill for the band it has passed and one over the ink for the band ahead, so a held logo shows no ink fringe at its edges. Their paths share an edge that leans at the letters' slant and moves on the fill's own keyframes. The frame's screens are discrete path keyframes on the ink and the fill together: five keys typed between 0.55 and 1.76 s, the command run at 2.2 s, five bars printed from 2.28 to 2.53 s. The square, the circle and the triangle land from 0.4 of their size on the mark curve, the triangle settling at 2.89 s, just before the fill completes. They take Day's terminal red, blue and yellow, which hold 3.35 to 1 or more on both fills. The glow is gone: in the storyboard it washed out the cut text, and the shapes landing marks done. The warmth stays and times the handover. Under Reduce Motion the logo shows its last frame from the first.

The curves. The fast fill, the warmth and both fades ride the swift curve of the mark transition, the one short curve for state changes, and the shapes land on it. The slow fill's ease in and out is a gap the system did not have, so PliDesign names it, set to CSS's `ease-in-out`. The motion layer's rule that exits run faster than entrances is broken on purpose: the fade out takes 0.6 s against 0.2 s in, because the table gives it the whole of the full screen entry.

## Checks

PliDesignTests holds the constants to SPEC 12.5 and 11.4 and checks the timeline and the run as data: the first eighth by 2.2 s, the logo full by 2.9 s, the warmth by 3.4 s, the splash gone by 4.0 s, the typing inside the slow eighth, the printing inside the fast part, the shapes last, the hover run at 1.2 s, the slant against the l and the i, the gap, every line inside the frame and every hole cut. PliUITests builds the scene and checks its layers, that every shadow has a `shadowPath` and nothing is rasterized or filtered, that the animations are Core Animation's keyframes and match the run, and that under Reduce Motion nothing moves but the held warmth. It also renders frames through the capture renderer and reads their pixels: the l unfilled at 2.2 s, the logo filled at 2.9 s, an output bar showing the photograph, each shape in its hue, the warm fill at 3.4 s, and the last frame at once under Reduce Motion. The controller tests drive the timer by hand: one wake at 4.0 s, handover once then the end, a key or a click ends it at once and cancels the wake, and the window, the layers and the image are gone afterwards. The launch tests use a stand-in main window: with the switch off it shows at once, behind the splash it is neither ordered nor key and has not asked for full screen, and once the splash goes it is key and asks for full screen.

`pli-capture <folder> splash` writes 1.0 s (typing), 2.2 s (typed), 2.5 s (printing), 2.8 s (shapes), 3.2 s (warm) and 3.6 s at 2x, and 1.0 s under Reduce Motion.

## Measurements

`pli --smoke <folder> --launch --sessions 3` runs the app's own launch, with the splash and the real full screen, on three synthetic `/bin/sh` sessions in the run's own folders, and prints the numbers. `PLI_NO_SPLASH=1` gives the same run without the splash. Release build on an M5 Pro, three runs each:

| Measure | With the splash | Without |
|---|---|---|
| Process start to the splash's first frame | about 330 ms | none |
| Process start to the main window entering full screen and taking keys | 4.13 to 4.31 s | 0.73 to 0.74 s |
| The first typed line drawing, after that | 16 to 25 ms | 24 to 29 ms |
| Footprint of the app during the splash, 3.0 s in | 58.4 MB, peak 61.5 | |
| Footprint of the app and its three helpers, 3.0 s in | 66.7 MB | |
| Footprint of the app 5 s after the splash ends, or after full screen without it | 95.3 to 95.6 MB | 92.1 to 95.2 MB |
| The same, summed with three helpers | 103.7 to 104.2 MB | 100.6 to 103.8 MB |
| Peak footprint since launch | 199.0 to 201.7 MB | 172.5 to 175.6 MB |
| CPU time of the app over the 5 s after that | 1.2 to 1.3 ms | 1.3 to 1.5 ms |
| CPU time of each helper over the same 5 s | 0.0 ms | 0.0 ms |
| The display link, 5 s after | stopped | stopped |

Nothing of the splash is left at rest: the footprint after matches the run without it to within a run's own spread, and the idle CPU is the same. These numbers were measured with the bar. The logo's run adds path keyframes and two masks, and a launch smoke run with the logo is owed, since it takes the screen. The higher peak is a transient of the overlap, in which the splash fades out while the main window enters full screen and draws for the first time. One run without the splash failed to enter full screen when it started within a second or two of the last run's Space closing, and passing the runs a few seconds apart avoids it. It happened in the baseline and not in a run with the splash.

## Open items

The corner radius and the skip stay with the owner, and so do the loader's calls in SPEC 19 item 22. The image is a 1440 x 816 px crop, two pixels to a point. A file of another density and the same aspect would need only its colors sampled again in `Splash`, and a new crop only a check that the center still lands somewhere calm.

The first grids still wait for the full screen size, so the sessions are not resized behind the splash. Sizing them to the screen's frame before the handover would draw frames hidden, at the cost of one resize if the full screen content area differs by the titlebar or the camera housing. It was left as it is for that reason, and it is the next move if the 0.7 s from handover to taking keys matters.

The Space transition and the fade over the full screen window were measured by the launch smoke run and not seen on a recording. A look at a launch on the real display is the check that remains.
