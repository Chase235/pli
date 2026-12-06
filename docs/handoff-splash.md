# Handoff: the launch splash

The splash that plays before the interface, in SPEC 12.5. The brief is `splash-brief-2026-11-21.md` in the effort folder. This page covers how the parts fit, what the choices cost, and what to look at.

## The parts

`Splash` in PliDesign holds every value: the 720 x 408 pt window of the image and its 64 pt shadow margin, the 16 pt corner, the bar, the three colors sampled from the image, the five halos of the glow, the times, the two curves and the timeline as data. `Splash.steps` lists six keyframes, and `Splash.keyframes(_:)` cuts them into the three channels the layers animate: the fill, the glow and the opacity. `Keyframes.value(at:)` evaluates a channel on the same cubic Bezier Core Animation uses, so tests and captures can ask where the bar stands at 2.2 s.

`SplashScene` in PliUI builds the layers from the bottom: three shadow plates, the image, the bar's track, the five halos and the fill. It is one window-sized root, so a fade of its opacity fades the shadows with the image. `play` adds one keyframe animation per channel and per layer, and nothing else moves.

`SplashController` owns the window and the scene. `SplashWindow` is borderless, clear and above other windows, joins every Space and the full screen Space, and takes the keys and clicks that skip it. The controller arms one one-shot wake at 4.0 s and ends the splash when it fires or sooner.

`AppController` takes `splash: SplashSettings?`, the one switch. The app passes settings, and tests, smoke runs and captures pass nil. `PLI_NO_SPLASH` in the environment turns it off for a run of the app. With the switch off, or when `Resources/splash.png` cannot be found, the main window shows at once as it did before.

`SplashCapture` draws the scene offscreen at a time on its timeline, and `pli-capture <folder> splash` writes the frames.

## The launch flow

The controller builds the main window as before and holds it out of sight: helpers connect, the sessions restore, and the canvas keeps its launch hold, so the first grids still wait for the full screen size. The splash shows and plays. When the glow's animation ends, at 3.4 s, the controller hands over: the main window is ordered front and made key, the existing key handler asks it to enter full screen a turn later, and the splash fades out over it. At 4.0 s the splash ends and releases everything. A key or a click skips to the handover at once with no fade. If the glow's completion never arrives, ending the splash hands over, so the window can never stay hidden. If the app is not the active app at the handover, the window is ordered front without taking the keys and enters full screen when the app is next activated; the launch smoke run fails on that, since a run that never reaches key and full screen has not measured the launch.

The splash window is set to join all Spaces and the full screen Space, so that when the main window enters full screen and macOS moves to its Space, the splash comes along and finishes its fade over the interface. That is the intent, and it has not been seen on a recording.

## Decisions to look at

The shadow is the splash's own, not the system's. The brief asked for the system's window shadow, but a window shadow cannot fade with a layer, and the efficiency rule asks for shadows cast from a `shadowPath`. The window is the image plus a 64 pt clear margin, the three overlay layers of SPEC 15.4 fall in it, and fading the root fades the shadow with the image. The image draws at 720 x 408 pt from a 1440 x 816 px file, centered on the screen that holds the pointer.

The bar sits on the crossing of the drawing's lines, by the owner's call, and not on the image's center. The crossing was measured from the 1440 x 816 file's pixels: the horizontal line's centroid is at 390.57 px down and the vertical line's at 725.98 px across, which is 363.0 pt and 195.3 pt from the image's top left, 3.0 pt right of the image's center and 8.7 pt above it. The inner ring does not center on the crossing: its inner edge fits a circle 244.5 px across (122.3 pt) centered 6.0 px right of the image's center and 4.0 px above it, so the crossing is 6.7 pt above the circle's center. The bar is 121.5 pt wide, the circle's chord at the line's height measured on the line itself (604.5 px to 847.5 px), so its round ends meet the ring's inner edge without crossing the stroke. The colors were checked against the new file with the same regions and moved by at most one level, so they stand.

The glow is five halos, not one or three. A halo cast from the 3 pt bar was too thin to read against the warm mist, and three halos still read as a color change. The halos are the bar's capsule outset by 3, 7, 13, 22 and 34 pt with blurs of 8, 18, 34, 56 and 84 and strengths of 1, 1, 1, 0.8 and 0.5, all in amber, and they swell on the y axis and fade up from 2.9 to 3.4 s, then hold until the fade out. At the crossing the bar sits over the darker mountain, so the bloom lifts the mist beside it by about 100 levels of red and stays out of the sky. The ring is tinted amber where it meets the bar's ends and keeps a step above the glow beside it; a wider or stronger bloom (a 44 pt outset with a 120 blur was tried) washed the inner ring. Under Reduce Motion they cut in at 2.9 s.

The curves. The fast fill, the glow and both fades ride the swift curve of the mark transition, the one short curve for state changes. The slow fill's ease in and out is a gap the system did not have, so PliDesign names it, set to CSS's `ease-in-out`. The motion layer's rule that exits run faster than entrances is broken on purpose: the fade out takes 0.6 s against 0.2 s in, because the table gives it the whole of the full screen entry.

## Checks

PliDesignTests holds the constants to SPEC 12.5 and checks the timeline as data: the first eighth by 2.2 s, the bar full by 2.9 s, the glow by 3.4 s, the splash gone by 4.0 s, the fill monotonic, and the fast part more than ten times the speed of the slow part. PliUITests builds the scene and checks its layers, that every shadow has a `shadowPath` and nothing is rasterized, filtered or masked, that the animations are Core Animation's keyframes and match the timeline, and that under Reduce Motion the fades are cuts and the glow does not swell. It also renders frames at 1.0, 2.2, 3.0 and 3.3 s through the capture renderer and reads the bar's pixels, and a frame at 2.9 s against one at 3.4 s for the bloom around the bar and the ring's stroke through it. The controller tests drive the timer by hand: one wake at 4.0 s, handover once then the end, a key or a click ends it at once and cancels the wake, and the window, the layers and the image are gone afterwards. The launch tests use a stand-in main window: with the switch off it shows at once, behind the splash it is neither ordered nor key and has not asked for full screen, and once the splash goes it is key and asks for full screen.

The captures are in `captures/out/ui-captures/splash/` of the main checkout, which git ignores: 1.0, 2.2, 2.6, 3.2 (glow), 3.4 and 3.6 s at 2x, 1440 x 816 px for the image, and the glow at 3.2 s under Reduce Motion.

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

Nothing of the splash is left at rest: the footprint after matches the run without it to within a run's own spread, and the idle CPU is the same. The splash itself is cheap: the footprint rose 2 MB through the glow. The higher peak is a transient of the overlap, in which the splash fades out while the main window enters full screen and draws for the first time; the peak sits there and not in the splash's own seconds. One run without the splash failed to enter full screen when it started within a second or two of the last run's Space closing, and passing the runs a few seconds apart avoids it. It happened in the baseline and not in a run with the splash.

## Open items

The corner radius, the bar's width and colors, and the skip stay with the owner. The ring is not drawn about the crossing, so the bar is a chord and not the diameter. The image is the owner's 1440 x 816 px file, two pixels to a point. A file of another density and the same aspect would need only the ring's measurements redone in `Splash`.

The first grids still wait for the full screen size, so the sessions are not resized behind the splash. Sizing them to the screen's frame before the handover would draw frames hidden, at the cost of one resize if the full screen content area differs by the titlebar or the camera housing. It was left as it is for that reason, and it is the next move if the 0.7 s from handover to taking keys matters.

The Space transition and the fade over the full screen window were measured by the launch smoke run and not seen on a recording. A look at a launch on the real display is the check that remains.
