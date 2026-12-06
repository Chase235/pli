# Handoff: quit confirmation

Branch `quit-confirm`. The brief is `quit-confirm-brief-2026-11-22.md` in the effort folder. SPEC 11.10 is the contract, with the table row in 14, the captures in 16.2, the budget row in 16.3 and item 26 in section 19.

## What it does

A quit the owner starts, which is Cmd-Q, Quit in the pli menu, Quit in the palette and Quit in the Dock's menu, opens a card over settings' scrim and does not quit. The card says that sessions keep running. Escape or a click on the scrim cancels. Return, Enter or a second Cmd-Q quits. Focus starts on Quit.

A quit with a reason in its Apple event, which is a log out, a restart, a shut down or any quit the system asks for, goes straight through, and so does a `SIGTERM`, a quit before the main window shows (the splash), a quit while the card already shows, and Quit and End Every Session, which asks once on its own. If settings or the palette is open, it closes first.

## The parts

`QuitReason` reads `kAEQuitReason` from the current Apple event. No event, or an event with no reason, is the owner's. Any reason at all is the system's, so a code pli has no name for is still never held up. `QuitEnvironment` holds the three calls into the system: the reason, ending pli and answering `applicationShouldTerminate`. The app uses `QuitEnvironment.live`, and every test passes its own, so no test can end the test process. `AppController` takes it as an initializer argument.

`QuitConfirmation` is the decision. `shouldTerminate()` is what `applicationShouldTerminate` returns: `terminateNow` for the cases above, otherwise it shows the card and returns `terminateLater`. `confirm()` and `cancel()` answer with `replyToApplicationShouldTerminate` and do nothing when no card is up, so a stray Escape answers nothing. Cancel takes the card down. Quit leaves it up as pli ends, so the canvas does not flash back in. `quit()` is the `.quit` command: it asks, or with the card up it confirms, so the second Cmd-Q does not depend on AppKit calling the delegate twice. The menu bar tells the registry when the key it matched is a held key's auto-repeat (`keyIsRepeat`), and the `.quit` command ignores a repeat, so a held Cmd-Q opens the card and does not answer it. `quitWithoutAsking()` is for the `SIGTERM` handler and for Quit and End Every Session, which has asked already.

`QuitPresenter` opens and closes the card over `WindowHost`, as `SettingsPresenter` does. It brings the window and app forward first (a minimized window or a hidden app, which a Dock quit can find), closes settings and the palette, and adds an interceptor to the command registry that holds every command except Quit while the card shows. `QuitPanelView` takes the pointer and the keys and holds the accessibility tree: one group labelled "Quit pli?" with the line as its help, and two buttons that answer a VoiceOver press. `QuitLayer` draws the content as layers inside a `CardLayer` at the overlay depth, and `QuitGeometry` is the layout as rectangles.

Return quits whichever button holds focus, as a default button's key does, and Space chooses the focused button. That reading of "Return quits" is the one open call (SPEC 19, item 26).

## What was shared, in commits of their own

`ScrimOverlay` is settings' scrim, blur, tint, centering and click-outside, now a base class that holds any card following the palette. `HairlineButtonLayer` is the edge and label that Done, Choose and Clear each drew with a pair of layers; it also draws the primary treatment. `KeyHold` is the observer that gives the keys back to the card when a relayout hands them to a frame. `CommandRegistry` takes any number of interceptors, in the order they joined, and an overlay leaves by letting go of its observation. `CanvasCapture.renderOverlayCard` is the scrim, shadows and render that the settings capture had written into itself. The three settings captures and the wordmark hover in each palette are byte for byte what they were before each of those moves.

## The one filled control

SPEC 11.5 says no control in settings is filled. The brief makes Quit the one primary in its view (RUL-CORE-014) and does not say what primary looks like, so it is the ink: `Appearance.primaryFill` is `text` and `primaryLabel` is the card's own fill. It reads 12.8 to 1 in Graphite and 11.8 to 1 in Day, and spends no accent, since the accent marks what is active. The design tests hold the pair above 7 to 1 and above 3 to 1 against the card. An accent fill would put brass in Graphite and a burnt orange in Day behind a 13 pt label that reads only about 4 to 1 in Day.

## The width

The line is 430 pt wide in SF Pro 13 on macOS 27, and the content width of a 480 pt card is 432, so the card keeps settings' width and the line fits with 2 pt to spare. A test measures the line, holds it to 430 and holds it inside the content width, with under 8 pt left over. If a later system's face is wider the line ends in an ellipsis, and that test fails first. The card is 154 pt tall, every length in it one that settings or the empty state already holds, with `Metrics.QuitConfirm` naming them.

## Verification

Tests added: `QuitConfirmDesignTests` (the section against the numbers, words and contrast), `QuitReasonTests` and `LiveQuitReasonTests` (the reason read from codes and, through the real Apple event manager, from a dispatched event), `QuitConfirmationTests` (the decision), `QuitCardTests` (geometry, the layer's pixels, the presenter, keys, pointer, accessibility, the tree after cancel, nothing animating), `QuitAppTests` (the real `AppController` with a stood-in window: Cmd-Q asks, settings and the palette close first, no command runs while the card shows, the system's reasons pass, the splash passes, a minimized window comes forward), `QuitCaptureTests`, `KeyHoldTests`, a registry test for interceptors, and the smoke plan tests.

The real app was driven by `pli --smoke <folder> --launch --quit-confirm --sessions 2`, built with `scripts/build-app.sh release` with `PLI_SIGN_IDENTITY=-` into `build.noindex/pli.app` (nothing installed) and started with `open -n -W --env PLI_NO_SPLASH=1 --stdout ... build.noindex/pli.app --args --smoke ...`. Started from a shell directly the app is not allowed to activate, so the window never becomes key. LaunchServices lets it. It posts Cmd-Q as a key event, which the menu answers, so AppKit's own `terminate:` runs and the delegate returns `terminateLater`. What that run showed: the card is up 18 to 20 ms later, events and main-queue work run while AppKit waits (Escape closes it 8 to 9 ms later and the run's timers fire), the window holds one filter and no animation with the card up and none after, the keys return to a leaf, and a second Cmd-Q or Return ends pli. The CPU of the app over the rest is the card's opening once and nothing after (SPEC 16.3 has the numbers: 12.0 to 14.7 ms above the same run with no card at 5, 20 and 40 s).

`QuitProbe` also sends the quit Apple event with no reason, as the Dock does, and ends a run with the event carrying a log out reason (`--quit-as-logout`), which should quit with no card. The screen was locked before those two steps could run, and the window cannot become key then. They are unrun against the real app. The reason reading itself is tested through the real Apple event manager, and the decision with every reason is tested, so what is unverified is only that AppKit's own quit handler hands the delegate the event while it calls it. When the screen is unlocked, run `open -n -W --env PLI_NO_SPLASH=1 --stdout /tmp/q.out build.noindex/pli.app --args --smoke /tmp/q --launch --quit-confirm --sessions 2 --rest 5` and `--quit-as-logout`, then read the two lines about the Apple event.

## Captures

`captures/out/ui-captures/quit-confirm/` holds, for the 14-inch at 2x and the Odyssey at 1x in Graphite and Day, the card over the three-frame canvas with focus on Quit, with focus on Cancel, and a crop of the card alone. They come from `pli-capture <folder> quit-confirm`, drawn by Core Animation's own renderer, so the scrim's blur is the real filter. They are not screenshots of a running window. Compared by eye with the brief: one centered card over the blurred window, "Quit pli?" in New York with the line in `textDim` under it on one line, Cancel quiet and Quit the one filled control at the right edge, the keyboard ring around Quit. Measured from the 14-inch captures at 2x: the card is 956 px of fill inside its 2 px edge, 480 pt across, centered on the window to the pixel, 153 to 154 pt tall, Quit's fill runs 64 pt with its ring 2.75 pt outside it on each side, and the line ends 26 pt from the card's right edge, which is 24 pt of padding and the 2 pt left over.

## Left

The primary treatment, the words, Return while Cancel holds focus and the width are the owner's to see (SPEC 19, item 26). The card's wording says sessions keep running, which is true of every quit but Quit and End Every Session. The Dock path and the log out path against the real app are unrun, as above. One test, `closingAStartingLeafAsksItsHelperToEndItsSession`, failed once in a full parallel run on this branch and passed alone three times and in the next full runs. The first full run on main before this branch also reported a failure in the PliUITests target, which was not traced. The test waits on a shell script's trap, so it is likely a timing flake, and it is not part of this change.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
