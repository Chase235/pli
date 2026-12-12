# pli spec

Version 0.3, 2026-11-21. Version 0.3 adds the design calls from the canvas rounds: the word frame for a session's place; two palettes, Graphite and Day, with a brass accent in Graphite; rounded cards on a dot grid, with new layout metrics; two-line sidebar rows; folders that lift their frames; depth; and a color handshake with Claude Code. It also carries three calls made after the rounds: text tokens that clear 4.5 to 1 on every ground, sixteen terminal colors with a selection fill and a cursor for each palette, and an inactive fade set per palette. Version 0.2 folded in six measured follow-ups from the research (renderer, budget, swap, terminal identity, signing, file watching). This spec turns the build brief and its research into decisions an engineer can build from. Calls marked **provisional** were made in the owner's place, overnight or while he was away, and are listed in the effort ledger for review. The owner answered eight of them on 2026-11-21, ledger K12 to K19, and those are his calls: frame as the word, brass, Claude Code's Auto theme, the text tokens and the fade, the folder order, and the wordmark. Everything else follows the brief's locked decisions, the owner's own calls, or the research.

## 1. What pli is

pli is a minimal macOS terminal for running several Claude Code sessions at once, with git worktrees as the unit of work. One full-screen window holds a sidebar and a canvas. The canvas is one surface creased into frames, one frame per session, tiled as a golden spiral. One frame is active and lit. The rest of the sessions live off canvas and stay alive.

A frame is one session's place on the canvas, and every sentence a person reads calls it that (docs/naming.md). The code keeps `Leaf` as its noun, as in `LeafLayout`, `LeafFloor`, `LeafSurface` and `leafCount`, so `frame` in Swift keeps the meanings it already has: a rectangle (`NSView.frame`, `CGRect`), an animation or render frame, and a wire frame. `LeafLayout.frame` is the rectangle a frame takes. The owner kept both: frame in everything a person reads, and `Leaf` in the code (K12).

Version 1 is for one person on one Mac. It targets the 14-inch MacBook Pro at 1800 x 1169 points (2x, 120 Hz, a 38 pt notch inset) and a 27-inch QHD display at 2560 x 1440 (1x). It follows the system appearance between two palettes, Graphite and Day, and a setting pins either one (section 15).

pli does not emulate a terminal. libghostty-vt parses every byte. pli draws the cells, owns the window, and runs the sessions.

## 2. The decisions this spec makes

| # | Decision | Status |
|---|---|---|
| 1 | libghostty-vt 1.0.1 for terminal state everywhere, and pli's own Metal renderer for drawing | provisional; breaks the brief's line that rendering comes from libghostty, see 2.1 |
| 2 | One helper process per session owns the PTY, a libghostty-vt terminal and a Unix socket | the owner's call (sessions survive quits, crashes and rebuilds) |
| 3 | Agent state from Claude Code's OSC 7501 reports, read by the helper | provisional |
| 4 | Worktree lifecycle through `wt`, status reads through `git`, change detection through FSEvents | the owner's call for `wt`; the rest provisional |
| 5 | The canvas holds up to ten frames. Those whose slot keeps a column floor at the live font size show their text, 3 on both displays at 13 pt, and the rest are miniatures in their own slots of the spiral | the owner's call (K25, K26, and K34 for the miniatures); the floor provisional, the brief having asked for 4 on the external |
| 6 | One resize per transition, sent at its end, as the brief locks it | locked; measured at one display frame of cost, see 12.4 |
| 7 | Three state marks: filled dot, ring, and a smaller dim dot | provisional; the idle dot shrinks to pass RUL-A11Y-002 |
| 8 | Two palettes, Graphite and Day, one to each room: Work shows Day and Personal shows Graphite (11.13); Remote Control opt-in per session | the owner's calls for both palettes, for the room's palette over a setting (2026-12-05) and for Remote Control |
| 9 | macOS 14 minimum, MIT license, bundle id `com.chasegobble.pli` | provisional |
| 10 | Keys, paste, focus and mouse travel to the helper as events and are encoded there, against the live terminal | provisional |
| 11 | Option sends Alt by default | provisional; Claude Code binds Meta+P, Meta+O and Meta+T |
| 12 | Small damage draws on the CPU, large damage on the GPU | provisional; holds the memory budget while an agent's spinner runs |
| 13 | Local builds sign with the owner's personal Apple Development identity and install to `~/Applications/pli.app` | provisional; ad hoc signatures lose privacy grants on every rebuild |
| 14 | A session's place is a frame in everything a person reads; the code keeps `Leaf` as its noun | the owner's call (K12), after he turned down leaf; see docs/naming.md |
| 15 | Cards carry depth through subtle shadows in three levels; glows, gradients, blur and glass stay out | the owner's call, which strikes the brief's no-shadow lock; the values and the lift's timing provisional, see 15.4 and 12.1 |
| 16 | Folders group frames in a room's list, and hovering or focusing one lifts its frames by tone, with a 2 pt rise | the owner's idea, his pick of the tonal lift, and his keep of the folder order, folders first (K17), with loose frames in the order they were made; the other folder details provisional, see 11.2 |
| 17 | The helper answers color queries and reports appearance changes, so a session on Claude Code's Auto theme follows Graphite and Day | the owner's call (K14): he moved Claude Code to Auto, which this handshake serves, and Trunk's custom colors and diff-word fills go with it (K15); see 8.6 |
| 18 | Graphite's accent is brass `#D4BC82`. Day keeps `#C4623B` for the edge and sets the active number in `accentText`, `#87400B` | the owner's calls: brass and Day's number (K13), and Day's orange edge his keep; see 15.1 |
| 19 | Frames are rounded cards 10 pt apart on a 16 pt dot grid, with 20 pt of padding, a 48 pt label strip inside the card, a 0.5 pt accent edge along the top and inactive content faded, to 0.52 in Graphite and 0.70 in Day. Frame rows take two lines | the owner's calls on the canvas, which break the brief's 1px gap and its label strip above each frame, and his keep of the fade's two values over the canvas's half strength; see 5, 8.5, 11.1 and 15.4 |
| 20 | Every text token clears 4.5 to 1 on every ground it sits on, and text on `surfaceRaised` takes `textDim` or stronger | the owner's keep of five tokens moved from his canvas values (K16), see 15.1 |
| 21 | Each palette carries its own 16 terminal colors, selection fill and cursor; 16 to 255 keep the xterm cube and grey ramp | provisional, see 15.1 |
| 22 | The owner's pli wordmark sits on a plate at the foot of the sidebar card: the card's own foot in the opposite palette, 1.618 times the wordmark's height of padding above and below it, with the wordmark's optical center at the plate's center | the owner's calls: the wordmark and its place (K18), its centering (K19) and the plate (K30); the optical center and the pixel snap provisional, see 11.4 and 19 |
| 23 | Every frame takes its slot in the spiral at every count up to ten, and a slot under the text floor is a miniature: a card with the terminal's last image scaled into it and as much of the label strip as its size allows. Their sessions keep running at their last text size and draw nothing | the owner's call (K34), which replaces the name rows of K25 and K26; the gap holding at 10 pt for the smallest frames and the ceiling of ten provisional, see 5 and 19 |
| 24 | A new frame opens the owner's login shell in its worktree, on every route that opens one. Claude Code is one command away on `Cmd-Shift-T` | the owner's call (K28); see 6.2 |
| 25 | Two rooms in one window, Work and Personal, one to each Claude Code login. Each room keeps its own canvas, list, folders and palette, a frame belongs to the room it opened in for its life, and the hidden room's sessions keep running. Scraps and the Worktrees view left pli to make room for them | the owner's calls D1 to D8, 2026-12-05; see 11.13 |

### 2.1 Why pli draws its own cells

The brief locks two things that cannot both hold. It says rendering comes from libghostty, and it sets an efficiency budget. Only the full libghostty embedding API renders, and upstream declares it internal with no stability promise (`include/ghostty.h:1-11` at v1.4.0). Measured against the budget, that API fails four items as written:

- The focused surface wakes every 600 ms for its cursor timer even with blink off, and draws a full GPU frame each time (`src/renderer/Thread.zig:239-246, 654-688`). Its IO thread also polls termios every 200 ms.
- No per-surface frame-rate cap exists, so secondary frames cannot run at a lower tier.
- Each surface keeps three GPU copies of the glyph atlas and triple-buffered IOSurface targets, about 82 MB for three frames on the 14-inch before any app memory.
- A surface owns its PTY through an exec backend, so a session held by a helper needs a bridge process per visible frame.

libghostty-vt 1.0.1 is the only libghostty with an ABI promise. It ships as a signed, prebuilt XCFramework, needs no Zig, adds about 2.1 MB, and runs on macOS and iOS. It stops at a render state with per-row dirty flags, and it already provides key and mouse encoding, paste encoding, selection, search, formatting, snapshots and every OSC callback pli needs. Drawing cells from that state is the one piece pli writes.

The renderer sits behind one seam (section 8), so a later return to the embedding API changes one module.

## 3. Processes

| Process | One per | Owns | Lifetime |
|---|---|---|---|
| `pli.app` | user | the window, the canvas, the sidebar, one mirror terminal per on-canvas frame, the renderer, git watching, persistence | until quit |
| `pli-helper` | session | one PTY and its child process, the authoritative libghostty-vt terminal, one Unix socket, the session's agent state | until the session is closed; a child that exits on its own leaves it up with the exit, for the frame's mark (6.4) |
| `pli` | invocation | a CLI client of the helper protocol: `pli list`, `pli attach <id>`, and `pli open <folder>`, which asks the running app to open a frame (11.13) | the command |

A quit, a crash or a rebuild of `pli.app` leaves every helper and its session running. A quit the owner starts asks first (11.10). On launch the app reconnects to every live helper it finds: by its info file, or, for a saved session, by a socket that answers, since macOS deletes files in the temporary folder after about three days untouched and a long session's info file goes with them.

## 4. Modules

One Swift package at the repo root. Targets, each with its own tests:

| Target | Kind | Depends on | Holds |
|---|---|---|---|
| `PliLayout` | library | nothing | the layout engine (section 5) |
| `PliDesign` | library | nothing | the design constants as data, for Graphite and Day: color tokens, terminal palettes, depth, metrics and motion (sections 12 and 15) |
| `PliProtocol` | library | nothing | wire frame codec, message types, version and capability rules (section 7) |
| `PliState` | library | `PliProtocol` | session records, the agent state reducer, the attention queue, persistence types |
| `PliMatch` | library | nothing | the palette's fuzzy scorer (a port of fzy's, MIT) |
| `PliTerminal` | library | `GhosttyVt` | a Swift wrapper over the libghostty-vt C API |
| `PliGit` | library | nothing | git and wt command runners, parsers, FSEvents watching, the removal safety check, the repository search |
| `PliRender` | library | `PliTerminal`, `PliDesign` | the Metal renderer, the glyph atlas, box-drawing sprites |
| `PliHelper` | executable | `PliTerminal`, `PliProtocol`, `PliState` | the session helper |
| `PliApp` | executable | all libraries | the AppKit app |
| `PliCLI` | executable | `PliProtocol` | the `pli` command |
| `PliCapture` | executable | `PliApp`'s view code, `PliRender` | offscreen captures for review (section 16) |

`GhosttyVt` is a `binaryTarget` pinned by URL and checksum:

```swift
.binaryTarget(
    name: "GhosttyVt",
    url: "https://release.files.ghostty.org/libghostty-vt/1.0.1/ghostty-vt-1.0.1.xcframework.zip",
    checksum: "c0f9631277f726154c8f521954d17cdc41aac4626fc0df8cf925a19ee58e829b"
)
```

`scripts/build-app.sh` builds the release products, assembles `pli.app` (the app binary, `pli-helper` in `Contents/Helpers`, `pli` in `Contents/Resources/bin`, Lucide assets, licenses), and signs it as section 18 describes. No Xcode project. Rule: no SwiftUI anywhere on a hot path; v1 uses none.

## 5. Layout engine

A pure function in `PliLayout`, built and tested first. It depends on Core Graphics alone, is safe to call from any thread, and allocates only the small arrays it walks and the array of frames it returns. Ten frames take under 0.7 microseconds in a release build, so the canvas recomputes the layout rather than caching it.

Version 0.3 changes the API by one value. `LayoutInput` gains `metrics`, a `LayoutMetrics` that carries the card geometry from the canvas rounds: the window inset, the gap, the padding and the label strip. Every metric has a default, so a caller that passes none gets the 0.3 geometry. The ten-frames change added a kind on each frame and a second cap (rules 8 to 11). The spiral cascade replaces its three row metrics with the mark's width, and gives each frame a label form (rule 10). The sidebar change adds `showsSidebar`, which lays the canvas out with no sidebar (rule 1).

```swift
struct LayoutMetrics {          // Sendable, Equatable; points; values under 0, or not finite, count as 0
    var inset: CGFloat          // the window's margin around the content rect, 10 by default
    var gap: CGFloat            // between the sidebar and the canvas, and between frames, 10 by default
    var padding: CGFloat        // inside each frame on the left, right and bottom, 20 by default
    var strip: CGFloat          // the label strip across each frame's top, 48 by default
    var mark: CGFloat           // the state mark's width, which decides how small a miniature may be and show it, 7 by default
    static let standard = LayoutMetrics()
}
struct LayoutInput {            // Sendable, Equatable
    var window: CGSize          // points, after the full-screen safe area
    var leafCount: Int          // frames requested on canvas, 0 to 64; up to 10 lay out
    var activeIndex: Int        // slot of the active frame, 0 in v1; below leafCount, or 0 with no frames
    var cell: CGSize?           // points, whole device pixels each way; nil lays out without a grid
    var scale: CGFloat          // backing scale, rounded to a whole number from 1 to 8
    var style: SplitStyle       // .spiral, the default, or .stacked
    var rounding: SplitRounding // .cell, the default, or .pixel
    var metrics: LayoutMetrics  // the card geometry; LayoutMetrics() by default
    var showsSidebar: Bool      // true by default; false lays the canvas out across the whole content rect
}
struct LeafLayout {             // Sendable, Equatable
    var frame: CGRect           // the frame's rectangle
    var labelStrip: CGRect      // its top strip, metrics.strip tall, inside the left and right padding
    var grid: CGRect            // the whole cells inside the padding below the strip, from the top left; a miniature's image area
    var columns: Int
    var rows: Int
    var kind: LeafKind          // .text, or .miniature for a slot under the floor
    var label: LabelForm        // what of the strip shows: .strip, .mark or .none; a text frame is always .strip
    var isMiniature: Bool { get }
}
enum LabelForm { case strip, mark, none }   // Sendable, Equatable
enum LeafKind { case text, miniature }   // Sendable, Equatable
struct LayoutOutput {           // Sendable, Equatable
    var sidebar: CGRect         // the sidebar card, or an empty rect at the content rect's left edge when hidden
    var canvas: CGRect          // the rest of the content rect, one gap to the right of the sidebar, or all of it when hidden
    var leaves: [LeafLayout]    // frames in spiral order, text first and then miniatures; index 0 is the active slot in v1
    var activeIndex: Int
    var cap: Int                // the most frames this canvas can show, text and miniatures together, 10 at most
    var textCap: Int            // the most frames that all show their text
    var issue: LayoutIssue?     // why no frames came back, when none did
    var activeLeaf: LeafLayout? { get }
}
enum LayoutIssue: Error {       // Sendable, Equatable, CaseIterable; checked in this order
    case invalidScale, invalidWindow, invalidCell, invalidLeafCount, activeIndexOutOfRange, canvasTooSmall
}
struct LeafFloor {              // Sendable, Equatable; values under 1 count as 1
    var columns: Int
    var rows: Int
    static let standard = LeafFloor(columns: 45, rows: 8)
}
func layout(_ input: LayoutInput, floor: LeafFloor = .standard) -> LayoutOutput
```

Every type and member here is public. `LayoutInput`'s initializer takes the fields in this order, and `activeIndex`, `cell`, `style`, `rounding`, `metrics` and `showsSidebar` default to 0, nil, `.spiral`, `.cell`, `LayoutMetrics()` and true. `LayoutMetrics`'s initializer takes its fields in this order, and each defaults to the value its comment gives: inset 10, gap 10, padding 20, strip 48 and mark 7. Rects are in points, with the origin at the window's top left and y growing down, as in a flipped view.

Rules:

1. The content rect is the window inset by `metrics.inset` (10 pt) on every side. The sidebar card takes `round(content.width x 0.381966^2)`, 14.59 percent of the content width, at full height on the left. The canvas takes the rest after one gap. With `showsSidebar` false the sidebar takes no width and leaves no gap: `sidebar` is the empty rect at the content rect's left edge, as tall as the content rect, and `canvas` is the whole content rect. Everything after this rule cuts that canvas, so the frames run wider, more of them may show their text, and the caps rise (rule 11).
2. One frame alone takes the whole canvas. With more, slot 0 takes `0.618034` of the canvas width less the gap, at full height on the left.
3. Slot 1 takes the top `0.618034` of the column beside slot 0, on every canvas. In the spiral, each later remainder splits along its longer side at `0.618034`, and its frame takes the next side clockwise that the cut allows: right, bottom, left, top and around again on most canvases. In the stack, every later split is horizontal and each frame takes the top. At the same rounding the two styles agree up to three frames.
4. Frames sit `metrics.gap` (10 pt) apart, the same gap that parts the sidebar from the canvas. The dot grid shows in every gap and in the margin around the content rect (8.5).
5. Each frame gives its top `metrics.strip` (48 pt) to its label strip and keeps `metrics.padding` (20 pt) on its left, right and bottom. The strip runs inside the left and right padding, and its mark, name and number center on its midline, 24 pt below the frame's top edge. The grid is the whole cells inside the padding below the strip, from the top left, so slack falls right and bottom as in Ghostty. Without a cell, the strip keeps its height, the grid is the padded area below it, and columns and rows are 0.
6. All math runs in whole device pixels, so every edge lands on the backing grid. Each metric rounds to whole device pixels at the rounded scale, as the window does. The cell must already be whole device pixels each way at the rounded scale, as Ghostty rounds it. The renderer rounds Core Text's advance and line height before it calls, and draws at that same cell. Any other cell is `invalidCell`. The engine never rounds a cell itself.
7. With `.pixel`, each cut rounds its golden share to the nearest device pixel. With `.cell`, the default, each cut takes the nearest whole number of cells to the golden share, so the frame it cuts off holds its grid with no slack across the cut. When that leaves either side under the floor and rounding the other way keeps both at it, the cut rounds the other way. If the canvas would still show fewer frames than under `.pixel` in either style, both styles lay out under `.pixel`, so they keep to rule 3. Without a cell, `.cell` lands on pixels. A cut rounds to cells only while every frame before it keeps the floor and the frame it cuts off keeps it too, so every cut past the text frames rounds to a device pixel, since a miniature holds no grid.
8. `textCap` is the largest frame count for which every frame keeps at least `floor.columns` (45) columns and `floor.rows` (8) rows. It is 1 when one frame fits but no split keeps the floor, and 0 when no frame fits. Without a cell it is the number of frames, up to 3, that the canvas can cut at the smallest frame size.
9. Every frame takes its slot in the spiral, at every count up to the cap. Each remainder splits along its longer side at `0.618034` and its frame takes the next side clockwise (rule 3), and the last frame takes what remains, so no region is set aside. A frame's slot never depends on how many frames follow it, except that the last one takes the remainder: one more frame leaves every slot before the last as it was and cuts the last into the one before it and the new one.
10. The text floor decides what a frame shows. A frame whose slot keeps `floor.columns` by `floor.rows` cells shows its text, and a slot under the floor is a miniature, and so is every slot after it, so the text frames lead. A lone frame shows its text, and with more than one frame slot 0 does, so a canvas whose first slot cannot keep the floor holds one frame. A miniature holds no cells. Its `grid` is the area its image fills from the top left: the frame inset on its left, right and foot by `metrics.padding` (20 pt), or by a quarter of its shorter side when that is less, and below the strip while the strip shows, or inset the same on its top when it does not. Its `label` is `strip` when it is as tall as `metrics.strip` (48 pt) and its mark clears the frame's right and foot edges by `metrics.gap` (10 pt), the mark being `metrics.mark` (7 pt) wide and placed as in rule 5, 20 pt from the left and on the midline 24 pt below the top. It is `mark` when the mark clears them and the frame is shorter than the strip, and `none` below that. The strip's rect for `strip` is a text frame's, inside the side padding. For `mark` it is the strip's left end, `metrics.mark` wide and `metrics.strip` tall, which runs past the frame's foot, since only the mark shows. For `none` it is empty.
11. `cap` is the largest frame count up to 10 at which every frame is at least one device pixel each way after its gaps, every count under it laying out too, and with more than one frame the first keeps the floor. It is 1 when one frame fits but no split holds a second, and 0 when no frame fits. Without a cell it equals `textCap`. Both caps depend on the window, the cell, the scale, the style, the rounding, the metrics, `showsSidebar` and the floor, never on the frame count or the active index. A frame count above `cap` is `canvasTooSmall`. The stack halves its height at each cut, so its cap is under ten (7 on both displays at 13 pt).
12. The function is total and never traps. A scale, window or cell it cannot use gives zero rects, no frames, both caps 0 and the issue. A frame count outside 0 to 64, an active index outside the frames, or more frames than `cap` keeps the sidebar, the canvas and the caps, gives no frames, and names the issue. Checks run in the order of `LayoutIssue`'s cases, and the first failure is the one reported.

Golden values at 13 pt (cell 8 x 15 pt at 1x, 8 x 15.5 pt at 2x, from Ghostty's own rounding), at the default metrics. `.cell` is what `layout` returns by default.

| Display | Frames | `.cell`, the default | `.pixel` |
|---|---|---|---|
| 14-inch, 1800 x 1131 | 3 | 111 x 67, 66 x 40, 66 x 22 | 110 x 67, 66 x 39, 66 x 22 |
| 14-inch, 1800 x 1131 | 4 | 111 x 67, 66 x 40, 347.5 x 413 pt, 215 x 413 pt | 110 x 67, 66 x 39, 348 x 420.5 pt, 215 x 420.5 pt |
| 14-inch, 1800 x 1131 | 7 | 111 x 67, 66 x 40, 347.5 x 413 pt, 215 x 249 pt, 126.5 x 154 pt, 78.5 x 89 pt, 78.5 x 55 pt | 110 x 67, 66 x 39, 348 x 420.5 pt, 215 x 253.5 pt, 126.5 x 157 pt, 78.5 x 91 pt, 78.5 x 56 pt |
| 14-inch, 1800 x 1131 | 10 | 111 x 67, 66 x 40, 347.5 x 413 pt, 215 x 249 pt, 126.5 x 154 pt, 78.5 x 89 pt, 42.5 x 55 pt, 26 x 28 pt, 10 x 17 pt, 6 x 17 pt | 110 x 67, 66 x 39, 348 x 420.5 pt, 215 x 253.5 pt, 126.5 x 157 pt, 78.5 x 91 pt, 42.5 x 56 pt, 26 x 28.5 pt, 10 x 17.5 pt, 6 x 17.5 pt |
| Odyssey, 2560 x 1440 | 3 | 161 x 90, 97 x 54, 97 x 30 | 161 x 90, 97 x 53, 97 x 31 |
| Odyssey, 2560 x 1440 | 4 | 161 x 90, 97 x 54, 58 x 30, 307 x 532 pt | 161 x 90, 97 x 53, 57 x 31, 310 x 539 pt |
| Odyssey, 2560 x 1440 | 7 | 161 x 90, 97 x 54, 58 x 30, 307 x 323 pt, 184 x 199 pt, 113 x 117 pt, 113 x 72 pt | 161 x 90, 97 x 53, 57 x 31, 310 x 327 pt, 185 x 202 pt, 115 x 119 pt, 115 x 73 pt |
| Odyssey, 2560 x 1440 | 10 | 161 x 90, 97 x 54, 58 x 30, 307 x 323 pt, 184 x 199 pt, 113 x 117 pt, 64 x 72 pt, 39 x 38 pt, 18 x 24 pt, 11 x 24 pt | 161 x 90, 97 x 53, 57 x 31, 310 x 327 pt, 185 x 202 pt, 115 x 119 pt, 65 x 73 pt, 40 x 39 pt, 19 x 24 pt, 11 x 24 pt |

A text frame is its columns x rows, and a miniature is its width x height in points. The `textCap` is 3 on both displays at 13 pt under either rounding, and so at 11, 12, 14 and 16 pt on the four geometries the tests use, except 16 pt on the 14-inch's default 1512 x 950 mode, where it is 1. The `cap` is 10 on every one of them, shown or hidden. A fourth frame on the 14-inch would take its third down to 38 columns, so the third frame is a miniature there, and with the sidebar hidden it keeps 46. On the Odyssey the third frame keeps 58 columns and the fourth is a miniature. Past the text frames the slots follow the spiral to ten, each 0.618 of its remainder, so on the 14-inch with the sidebar shown the tenth is 6 x 17 pt and on the Odyssey 11 x 24 pt. At 10 frames on the 14-inch with the sidebar shown, slots 3 to 7 show the strip and the last three show no label; with it hidden, slots 4 to 7 show the strip and slots 8 to 10 none. On the Odyssey, shown or hidden, slots 4 to 7 show the strip, slot 8 shows the mark alone, and slots 9 and 10 none. The tests pin the pixel and snapped tables at 12, 13 and 14 pt on four geometries for the counts that all show their text, one to ten frames tile and keep the spiral at 11, 13 and 16 pt on four displays with the sidebar shown and hidden, and one test reads the tables here and checks them against the engine. A stacked variant (every split after the first horizontal) stays in the API and the suite as a reference. On the Odyssey at 13 pt the stack keeps a fourth frame at the floor, 97 x 8 cells, and whether that fourth frame ever uses it is open for the owner (section 19, item 3).

With the sidebar hidden, at 13 pt (cell 8 x 15 pt at 1x, 8 x 15.5 pt at 2x), the canvas is the whole content rect, 1780 x 1111 on the 14-inch and 2540 x 1420 on the Odyssey:

| Display | Frames | `.cell`, the default | `.pixel` |
|---|---|---|---|
| 14-inch, 1800 x 1131 | 1 | 217 x 67 | 217 x 67 |
| 14-inch, 1800 x 1131 | 3 | 132 x 67, 79 x 40, 79 x 22 | 131 x 67, 79 x 39, 79 x 22 |
| 14-inch, 1800 x 1131 | 4 | 132 x 67, 79 x 40, 46 x 22, 256 x 413 pt | 131 x 67, 79 x 39, 46 x 22, 254.5 x 420.5 pt |
| 14-inch, 1800 x 1131 | 7 | 132 x 67, 79 x 40, 46 x 22, 256 x 254 pt, 152 x 149 pt, 94 x 86 pt, 94 x 53 pt | 131 x 67, 79 x 39, 46 x 22, 254.5 x 253.5 pt, 151 x 157 pt, 93.5 x 91 pt, 93.5 x 56 pt |
| 14-inch, 1800 x 1131 | 10 | 132 x 67, 79 x 40, 46 x 22, 256 x 254 pt, 152 x 149 pt, 94 x 86 pt, 52 x 53 pt, 32 x 26.5 pt, 13.5 x 16.5 pt, 8.5 x 16.5 pt | 131 x 67, 79 x 39, 46 x 22, 254.5 x 253.5 pt, 151 x 157 pt, 93.5 x 91 pt, 51.5 x 56 pt, 32 x 28.5 pt, 13.5 x 17.5 pt, 8.5 x 17.5 pt |
| Odyssey, 2560 x 1440 | 1 | 312 x 90 | 312 x 90 |
| Odyssey, 2560 x 1440 | 3 | 190 x 90, 116 x 54, 116 x 30 | 190 x 90, 115 x 53, 115 x 31 |
| Odyssey, 2560 x 1440 | 4 | 190 x 90, 116 x 54, 69 x 30, 368 x 532 pt | 190 x 90, 115 x 53, 68 x 31, 365 x 539 pt |
| Odyssey, 2560 x 1440 | 7 | 190 x 90, 116 x 54, 69 x 30, 368 x 323 pt, 221 x 199 pt, 137 x 117 pt, 137 x 72 pt | 190 x 90, 115 x 53, 68 x 31, 365 x 327 pt, 219 x 202 pt, 136 x 119 pt, 136 x 73 pt |
| Odyssey, 2560 x 1440 | 10 | 190 x 90, 116 x 54, 69 x 30, 368 x 323 pt, 221 x 199 pt, 137 x 117 pt, 78 x 72 pt, 49 x 38 pt, 24 x 24 pt, 15 x 24 pt | 190 x 90, 115 x 53, 68 x 31, 365 x 327 pt, 219 x 202 pt, 136 x 119 pt, 78 x 73 pt, 48 x 39 pt, 23 x 24 pt, 15 x 24 pt |

Hiding the sidebar gives the canvas 269.5 pt more across on the 14-inch and 381 pt more on the Odyssey, and every frame runs wider for it. A fourth frame on the 14-inch keeps its third frame's text, at 46 columns, over the floor of 45, where the sidebar's width had turned that slot into a miniature. The `textCap` stays 3 on both displays at 13 pt, and the `cap` stays 10. The cap follows the width in both directions: in a window 700 points wide on the 14-inch the canvas holds one frame with the sidebar and ten without it, and the frames the sidebar bumped come back while it is hidden (6.3). One test reads this table and checks it against the engine with the sidebar hidden, and `TilingCheck` holds every hidden layout to the same rules as the shown ones.

## 6. Sessions

### 6.1 Records

A session has a UUID, a kind (`shell` or `claude`), a worktree path, a repository root, a name (its worktree's last folder, or "~" for the home folder, until the owner gives it one, 11.1), a created time, the Claude session UUID when the kind is `claude`, and its current agent state. A new frame is a `shell` unless the owner asks for Claude Code (6.2). A `claude` record keeps its kind and its Claude session UUID for as long as the frame lives, and a shell record carries no Claude session. Every session has exactly one frame. A frame is on canvas, with a slot, or off canvas, and it belongs to one folder at most (11.2).

### 6.2 Opening

- **New Frame** (`Cmd-T`): the owner's login shell in the folder picked from the New Frame list. The shell is the one the account records (`getpwuid`), never a path written into pli, and the helper starts it as `<shell> -l`. The child's `SHELL` is that shell, whatever pli inherited when it launched. A pick in the list, the palette's New Frame, a worktree row in the sidebar and the frame that New Worktree opens all start the same session. A folder holds frames and starts none.
- **New Claude Code Frame** (`Cmd-Shift-T`, in the Frame menu and the palette): a Claude Code session in the folder picked from the same list. The helper runs the user's login shell with `-l -c` and the command `claude --session-id <uuid>; exec $SHELL -l`, so the frame falls back to a shell in the same worktree when Claude exits.
- **The New Frame list.** `Cmd-T` and `Cmd-Shift-T` open a list in the command palette's card (13), headed "New Frame" or "New Claude Code Frame" (the owner's design, 2026-12-08). Its rows are the active frame's folder when it is no favorite, the favorites in the order they were pinned, then "Other…". A row shows its folder's name, "~" for the home folder, over its path written from `~`, and a favorite shows its number, 1 to 9, at the right edge. The highlight starts on the active frame's folder wherever it sits, so `Cmd-T` then Return opens where the active frame works, and on the first row with no frame open. Typing filters, as in the palette. The field's hint reads "Search favorites", or "Cmd-D pins a frame's folder here" with none pinned. A digit typed into the empty field opens that favorite, and `Cmd-Backspace` in the empty field unpins the highlighted favorite and keeps the list open. Return opens the highlighted row. Escape, a click outside and any command run while the list shows close it, opening nothing. A pick opens through the room's step, so a room that asks before a frame opens asks after the pick. "Other…" opens the system's open panel for folders as a sheet, its message "Choose a Folder" and its button "Open", in the room's dark or light appearance and starting in the home folder; its colors and type stay the system's. A folder chosen there opens in its repository, found as `pli open` finds one, and is not pinned. With no window to hold the list, as in a smoke run, the frame opens where the active one works.
- **`claude` typed in a shell frame** runs as in any terminal. The frame's mark follows its state, because the helper reads OSC 7501 in band whatever started the program (9.1).
- **New Worktree** (`Cmd-N`): one action creates a worktree through `wt` and opens a new shell frame in it (section 10).
- A new frame takes the active slot. If the canvas is at its cap, the smallest frame goes off canvas first, and it comes back when the canvas has room (6.3).
- **A room's step.** A room may ask the owner something before a frame opens in it, such as which of its options the frame runs. The answer rides into the frame's record, and declining opens nothing. New Frame and New Claude Code Frame, after their list, and a worktree row all pass through the step; `pli open` and the launch run pass it as not interactive, so the room answers for itself. A room may also refuse to start a frame and name why, such as a credential it lacks: the frame fails with that reason before any program starts, and never runs on another login in its room's place. A frame whose room the build does not offer fails the same way. A refused frame says why on its own screen, as text on a fresh screen of its size, and Return tries again; the next start drops the notice. A room may also name variables its Claude frames hold: the launch spec carries the names alone, the helper puts each launch value in a `PLI_HELD_` copy in the child's environment, and the command restores them after the login shell's startup files run and drops the copies, so whatever a startup file sets, the program sees the room's values and no value goes into an argument. Shell frames keep what their startup files set. Work and Personal ask nothing, refuse nothing and hold nothing.

The app spawns the helper with `posix_spawn` and `POSIX_SPAWN_SETSID`, from a versioned path in `~/Library/Application Support/pli/helpers/<build>/`, so a rebuild never replaces a running helper's binary. The app writes the launch spec to the helper's standard input as JSON, never into an argument, because any process on the Mac can read another's arguments through `ps`, and the spec carries the login environment the session starts from. The child's environment is that login environment with these changes: `TERM=xterm-256color`, `COLORTERM=truecolor`, `TERM_PROGRAM=pli`, `TERM_PROGRAM_VERSION`, `PLI_SESSION`, `PLI_SOCKET`, and three that turn on Claude Code's full feature set in an unknown terminal: `FORCE_HYPERLINK=1`, `CLAUDE_CODE_FORCE_SYNC_OUTPUT=1` and `CLAUDE_CODE_FORCE_STRIKETHROUGH=1`; it removes `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT`, and the `TERN_*`, `WARP_*`, `ITERM_*`, `GHOSTTY_*`, `KITTY_*` and `WEZTERM_*` families, which would make a child believe it runs in another terminal. Credentials are left alone. The helper answers XTVERSION with `pli <version>`. With this identity Claude Code 2.1.330 turns on OSC 7501, kitty keyboard flags, synchronized output, scroll regions, OSC 8 links and strikethrough, and drops its OSC 9;4 progress and its own notifications, which OSC 7501 makes redundant. `xterm-ghostty` is rejected: hosts without its terminfo break pagers, `top` and `vim`.

### 6.3 On and off canvas

- **Focus is a swap.** Choosing an on-canvas frame trades its slot with the active slot. Every other frame holds.
- **Promoting an off-canvas frame** puts it in the smallest slot, sends that slot's frame off canvas, then swaps it into the active slot. Three frames change. The rest hold.
- **A miniature keeps its session running and draws nothing.** A frame whose slot is under the text floor (section 5) stays on canvas with its helper link and its mirror, at the last size its text frame had, so the program inside never reflows to a sliver, and a frame that has never shown text keeps the size its helper started at. Only its renderer goes: it lets its surfaces go as an off-canvas frame does, except its last image, which stays as the contents of one layer in its card and is scaled into the card's grid area by the compositor (8.5). It draws nothing and takes no draw tier. A displayed image cannot be purged, so each miniature's image is a surface at its frame's last text size, and only the nearest miniatures keep theirs. The picture limit (`FrameDriver.pictureLimit`, 4, the same four surfaces as an off-canvas frame keeps, see 16.3) bounds the set, and the set is the miniatures in the lowest slots that hold an image, which are the largest. A frame that lands in a slot past every kept image keeps only its card's ground. Each layout re-ranks the set by slot, so when frames trade places an image that falls out of the set is released at once and returns its surface, and a miniature that rises into the set with no image left shows its card's ground, since no draw is made to give it one. A frame growing back into text keeps its image until its first draw and does not count against the limit. Choosing a miniature by a click, its number key (`Cmd-1` to `Cmd-9`, so frame 10 is reached only by a click or its sidebar row) or its sidebar row trades it with slot 0, and the active frame it displaces becomes a miniature. Output from a miniature's program updates its mirror and nothing else.
- **The cap limits what shows and never changes what the owner asked to see.** A frame sent off because the cap fell is bumped: the cap falls with a smaller window, a larger text size, or a new frame at the cap. A bumped frame comes back, in order, whenever the canvas has room: when the cap rises, when a frame closes, when a frame is parked. It takes the smallest slot, so the frames already placed hold, and the frame bumped last returns first. A frame sent off on purpose, or one with no program to show, is parked and stays off however large the canvas grows, until the owner chooses it. Choosing a parked frame promotes it as any other. A grow never starts a program: a dormant frame is parked. The canvas the owner asked for is the frames on canvas followed by the bumped ones in the order they return, and it is what the state file keeps (17), so a cap that dips during launch, the splash, a resize or a text size change, and recovers, rewrites nothing.
- **Off canvas, a session keeps its helper and nothing else in the app.** The app drops the frame's mirror terminal and renderer resources, and subscribes to the helper's events only, so the sidebar still shows the state.
- **A mirror compresses its own history, as the helper does.** Each output or snapshot restarts a delay of 2 s. When it ends with no output since, the mirror compresses its scrollback one bounded step per main-thread turn while the terminal reports more to do, and stops. Output between two steps sends it back to waiting. One wake is in flight at most and none while the history is compressed, so a mirror at rest costs nothing. A viewport scrolled into history reads the same text afterwards.
- **Bringing a frame back** re-attaches: the helper sends a snapshot of the screen first and history after, then live output from the snapshot's byte offset. The frame shows the surface it last presented until the snapshot draws. A frame that leaves the canvas hands that surface over as it is, with no copy, marked volatile so the system may take it back, and only the four that left most recently keep one. A frame whose surface was purged, or never kept, shows its card's ground until the snapshot draws.

### 6.4 Closing and exit

`Cmd-W` closes the active frame. If its agent is working or the foreground process is not the shell, pli asks first, in one line, with the process name. Closing sends `SIGHUP` to the PTY's process group through the helper, which exits once the child exits. A child that exits on its own leaves the frame in place with an exit mark (section 9) until it is closed or restarted with `Return`.

### 6.5 Relaunch and reboot

On launch the app reads `$TMPDIR/pli/`, connects to each socket, and rebuilds the canvas from `state.json` and the live helpers. After a reboot no helper is alive. Sessions recorded in `state.json` come back as dormant frames, off canvas. Opening one starts `claude --resume <uuid>` in its worktree, or a fresh login shell in its worktree for a shell session, since a shell has nothing to resume: its screen, history and running programs are gone, and its name, folder and place stay. Nothing starts until it is opened, so a reboot does not launch a dozen agents at once. Every live session that was not parked returns to the canvas in its saved order, the saved canvas first and then the rest from the most recent, up to the cap, so five live sessions with a saved canvas of three show five when the canvas holds ten. Live sessions beyond the cap are bumped and return as it rises. A launch that lays out small before it takes the full screen therefore ends where a launch at the full screen would.

## 7. Helper protocol

The protocol is built for the network from the first byte, though version 1 uses only a local Unix socket. A later iOS client reaches the same helpers through a separate bridge process.

### 7.1 Transport

- One socket per helper at `$TMPDIR/pli/<short-id>.sock`, in a directory with mode 0700. The helper checks the peer's uid with `getpeereid` and refuses any other user.
- Beside each socket, `<short-id>.json` holds the helper's pid, version, session UUID, kind, worktree and start time.

### 7.2 Framing

- On connect, each side sends an 8-byte preface: the bytes `pli\0`, then a little-endian `u16` major version and a `u16` of zero.
- Every wire frame then has a 12-byte little-endian header: `u32` payload length, `u16` type, `u16` channel, `u32` sequence. The payload is at most 1 MiB. Larger data is chunked.
- Control payloads are compact JSON in UTF-8 with no byte order mark, as RFC 8259 asks of JSON sent between systems. A payload in UTF-16, UTF-32 or any other form is malformed. Output and input payloads are raw bytes.
- An unknown type gets an `Unsupported` reply and the connection stays open. Major version must match; minor features are negotiated as capability strings in `Hello`.

### 7.3 Messages

| Type | Direction | Payload |
|---|---|---|
| `Hello` | both | version, capabilities, role (`interactive`, `viewer`, `events`) |
| `Attach` | client | wants output or events only, snapshot encodings it accepts, and the output position (epoch and offset) it already holds |
| `Snapshot` | helper | chunks; encoding `ghostty-snapshot` when both sides run the same libghostty-vt build, else `vt-replay`; ends with the output offset it covers; follows a `State` whose size is the grid it was taken at; a `vt-replay` goes into a fresh terminal of that size as it arrives, and a `ghostty-snapshot` restores only whole |
| `Output` | helper | `u64` offset, then bytes |
| `Key` | client | key, action, modifiers, text, unshifted codepoint, composing; the helper encodes it with the live terminal's modes |
| `Paste` | client | text; the helper applies bracketed paste when the program asks and refuses unsafe pastes unless allowed |
| `Focus` | client | gained or lost; the helper sends the focus report when the program asked for it |
| `Mouse` | client | the event and its cell geometry; the helper encodes it when the program asked for mouse reports |
| `Input` | client | `u64` input sequence, then raw bytes, for `pli attach` and other plain clients |
| `InputAck` | helper | the last input sequence written to the PTY; a binary `u64`, the one control payload that is not JSON, because it rides with every keystroke |
| `Resize` | client | columns, rows, cell width and height in pixels; only the size owner may send it; more than 2,048 columns or 1,024 rows is malformed |
| `Appearance` | client | dark or light, the default foreground, background and cursor colors, the selection color and ANSI colors 0 to 15 of the current palette, sent on connect and on every appearance change for the helper's color answers (8.6); a helper built before it answers `Unsupported` |
| `Event` | helper | one change: agent state, title, working directory, bell, notification, progress, exit; each with an epoch and a sequence |
| `State` | helper | the full current state, sent on attach and after any gap |
| `Ack` | client | the user has seen the frame; clears a finished-and-unseen state |
| `Close` | client | end the session |

### 7.4 Bounds and behavior

- Every queue is bounded. A client that falls more than 4 MiB behind loses its queued output and events, keeps the replies to its own wire frames, and gets `Resync`, `State` and, when it takes output, a fresh snapshot. One that reads nothing before it falls behind again is dropped. The PTY read never waits on a client.
- Input waiting for the PTY is held to 1 MiB, and to 1,024 inputs per client. Input past either bound is refused as busy, except an input with no bytes, which only marks its place in the queue. Every input with a sequence gets one answer: `InputAck` once it is written, or `Refused` when it never will be, as when the program exits first. A sequence belongs to the connection that sends it, and its answer goes to that connection alone. The helper writes every input it reads and compares no sequences across connections, so a client that reconnects never resends input, which its old connection may already have delivered.
- Only the helper's terminal answers terminal queries. The app's mirror terminals never write back.
- The helper sets no timers. It sleeps in `kqueue` on the PTY, the listening socket and its clients.

## 8. Terminal rendering

### 8.1 The seam

```swift
protocol LeafSurface: AnyObject {
    var layer: CALayer { get }
    func attach(_ terminal: Terminal)
    func setSize(points: CGSize, scale: CGFloat)
    func freeze()               // hold the current image during a transition
    func thaw()
    func capture() -> CGImage?  // the last presented image
}
```

### 8.2 The renderer

- One `MTLDevice`, one command queue, and one glyph atlas for every frame: an R8 texture for text and a BGRA8 texture for color glyphs, grown by doubling, never per frame.
- Each frame draws into its own pair of IOSurface-backed buffers, each made when a frame first draws into it, so a frame that has drawn once holds one. A resize releases both before any new one is made, and the image on screen stays on the layer until the next frame lands. A frame presents by setting its `CALayer`'s `contents` to the finished IOSurface. A buffer the window server still holds (`IOSurfaceIsInUse`) is never redrawn. At rest the buffer off screen is marked volatile, and the presented one stays nonvolatile, because pli would never learn that the system had purged the image on screen. A frozen frame simply stops presenting.
- Damage of eight rows or fewer draws on the CPU straight into the buffer, so an agent's one-row spinner never holds the Metal driver's memory charge (77 to 81 MB while the GPU works). Larger damage draws on the GPU, and so does a draw whose rows' pixels and colors add up to more than about 190 microseconds of CPU work, as eight rows of emoji or of a new color in every cell would. On an M5 Pro a CPU draw takes about 17 microseconds for one row and 125 to 190 for eight.
- One render state per mirror. An update consumes the terminal's dirty bits and does not track cursor moves, so a draw also starts when the cursor, the selection, the preedit text or the frame's focus changes.
- A render hold (synchronized output) is captured in its callback and released by one 1 s one-shot timer if the program never ends it. A mirror attached inside a hold may already show part of the update, so it presents nothing until the hold ends or lapses, and the frame keeps its last image.
- A draw runs two instanced passes: cell backgrounds, then glyphs and decorations. Cursor, selection and underlines are instances in the same passes.
- Cells on the terminal's default background draw clear, so the card's fill shows through the grid, and a folder lift's `surfaceLifted` reaches the whole card with no redraw (15.4). The helper still answers OSC 11 with `surface` (8.6). Text weight at 1x needs a check over the clear background, because font smoothing was tuned on an opaque one.
- Rows come from libghostty-vt's render state. A draw starts only when `ghostty_render_state_update` reports dirty, and only dirty rows are rebuilt.
- A refresh shapes and rasterizes at most 32 glyphs it has not seen, over every leaf it draws, because Core Text takes about 55 microseconds for each and a screen of a few hundred new glyphs held the main thread for several refreshes in one turn (24.9 to 25.4 ms for 500 CJK glyphs, 71.8 to 75.5 ms for 2,000). A glyph past the allowance draws blank, nothing is cached for it, and the rows that held it build again on the next refresh, dirty or not, until none is left, so the leaf's display link runs only until the screen is complete. A blank codepoint never spends the allowance, and a renderer with no limit, as a capture has, draws every glyph at once.
- Glyphs rasterize through Core Text from `NSFont.monospacedSystemFont`, which avoids libghostty's family-name lookup and its silent fall back to JetBrains Mono. SGR bold draws SF Mono Bold and italic draws its italic. Missing glyphs fall back through a constrained, presentation-aware list, walked by cmap lookup (Menlo, STIX Two Math, Apple Symbols, Hiragino Sans, PingFang SC, Apple SD Gothic Neo for Hangul, Courier New for Hebrew and Arabic, Kohinoor Devanagari, Ayuthaya for Thai, Noto Sans Armenian, Apple Color Emoji): a codepoint with text presentation stays a text glyph, so Claude Code's status symbols never turn into color emoji, and only emoji presentation draws in color. A codepoint no face in the list maps draws U+FFFD, because asking Core Text to search grows a process-wide cache for every codepoint it is asked about. Grapheme clusters shape through `CTLine`.
- Box drawing (U+2500 to U+257F), block elements (U+2580 to U+259F) and the powerline triangles draw as sprites on the pixel grid, so lines join across cells.
- On a 1x screen glyphs rasterize with font smoothing on, which thickens stems the way Ghostty's `font-thicken` does. On a 2x screen smoothing is off.
- The cursor is a block, bar or underline, as the program asks. It is hollow when the frame is not active. It never blinks in version 1.

### 8.3 Draw pacing and tiers

- A display link runs only while some frame is dirty or a transition is moving, and pauses on the refresh after the last change.
- The active frame draws on every refresh while dirty. Other on-canvas frames draw at most every other refresh while dirty. Off-canvas frames and miniatures have no renderer.
- When pli is not the key window or its screen is asleep, no frame draws.
- A folder lift never starts the display link. Core Animation runs it, and no terminal redraws for it.

### 8.4 Input

- Keys go through `NSTextInputClient`, so dead keys and input methods compose, then to the helper as `Key` events. The helper encodes them with its own terminal's live modes, because the mirror can lag a mode change by the output still in flight.
- Mouse events go to the helper as `Mouse` events when the program asks for mouse reports. Otherwise drags select in the mirror, wheel events scroll the mirror's viewport, and `Cmd-click` opens a link.
- Paste goes to the helper as `Paste`, which brackets it when the program asks.
- Option sends Alt by default, because Claude Code binds Meta+P, Meta+O and Meta+T. A setting restores composing for either Option key.
- pli's own shortcuts all use `Cmd`. `Ctrl` and `Option` belong to the program in the frame.

### 8.5 The canvas

The window's ground is `bg`, with the dot grid on it: dots 1.5 pt across on a 16 pt pitch, in `grid`, anchored to the window's top left. The grid is drawn once, as a pattern behind every card. It never moves and never redraws while the window keeps its size and appearance. It shows in the margin and the gaps and, more, while frames move.

Each frame is a card: a `surface` fill, a 12 pt radius (or half its shorter side when that is less, so the smallest frames round off cleanly) with continuous corners (`cornerCurve = .continuous`), and a 1 pt inside edge in `hairline`, or in `hairlineActive` on the active frame. The active frame also carries a 0.5 pt edge along its top side only, in `accent`, following the top corners. An inactive frame's content draws at 0.52 opacity in Graphite and 0.70 in Day, under a scrim in the card's tone (15.4). Its label strip's mark stays at full strength, so a ring that needs the user never fades. Every card rests one level up (15.4).

The label strip holds the state mark, 7 pt across with the idle dot at 5 pt, 20 pt from the frame's left edge; then the frame's name in SF Mono 11, `textDim`, which reads "repository / worktree" while the frame has its worktree's own name and the name the owner gave it alone (11.1); and the frame number right-aligned 20 pt from the right edge, in SF Mono 11, `textFaint`. All three center on the strip's midline (section 5, rule 5).

A miniature is a frame under the text floor (section 5). It is a card at rest depth with the same fill, edge and shadow as any frame, faded as an inactive frame is, and the folder lift reaches it (11.2). Inside it sits the terminal's last image at its last text size, scaled down uniformly, never past 1:1, to fit its grid area from the top left, under the same fade and frozen until the frame grows back into a text slot. A frame with no image, one that never showed text or one the system purged or the limit dropped, shows the card's ground. While the frame is as tall as the strip and its mark fits, the strip keeps its mark 20 pt from the left, the frame's name in SF Mono 11 `textDim`, which truncates and goes when under 24 pt (`Metrics.Miniature.nameLeast`), and the number right-aligned in SF Mono 11 `textFaint`, which goes before the mark does. In a shorter frame the strip goes and the mark alone sits where the strip's mark sits, 24 pt below the top, while it fits, and below that the card carries no text. The mark keeps full strength, so a ring that needs the owner reads in a miniature while its mark shows, and in the sidebar always. A miniature is an accessibility button, since its name may not be on screen and its image is not text: it reads as the sidebar's frame row does, "Frame 3, fix-ledger, atlas, working", and a press makes the frame active as a click does. A text frame speaks through its terminal and sets no label. A miniature is never active, since slot 0 always shows its text.

### 8.6 Color queries and the appearance report

The owner's call (K14). Claude Code 2.1.330 offers an "Auto (match terminal)" theme. It asks the terminal for its background with OSC 11, and its input parser reads the color-scheme report, `CSI ? 997 ; 1 n` for dark and `CSI ? 997 ; 2 n` for light. pli answers OSC 10, 11 and 12 with the frame's `text`, `surface` and cursor colors for the current appearance (15.1), answers `CSI ? 996 n` with the report, and, while a program has set mode 2031, sends the report whenever the appearance changes. Graphite reports dark and Day reports light. The helper owns the answers, since it owns the terminal, so the app gives each helper the current palette when it connects and again whenever the appearance changes. The app sends the colors on every link, on canvas or off, right after its Attach and again at each change, and sets each mirror's palette to match. The helper answers OSC 4, 10, 11 and 12 from the terminal's colors, which libghostty-vt does once they are set, and reports only a change of scheme, so reconnecting with the same colors repeats nothing. Until an app sends colors, the helper answers with Graphite's. The View menu holds three choices, Match System, Graphite and Day, which store the pin the defaults key `appearance` keeps. With Claude's theme on Auto, every session follows pli between Graphite and Day. The owner took Auto over his custom theme, `custom:trunk`, which builds on dark and stays dark inside a Day frame (section 19, item 6).

## 9. Agent state

### 9.1 Source

Claude Code 2.1.295 and later reports its state in band through OSC 7501, the Program Status protocol, once the terminal answers its `OSC 7501 ; ?` probe. The helper's libghostty-vt terminal answers the probe and hands every report to the helper through `GHOSTTY_TERMINAL_OPT_PROGRAM_STATUS`. The reports carry five states: working, blocked (a permission, a question or auth), done, idle and error. They need no plugin, no hook and no extra process, and they reach the helper while no client is attached. They read the same in a shell frame, where `claude` or any program that emits them runs under the login shell: the helper answers the probe and applies the reports whatever started the program. A shell frame with nothing running is idle.

For sessions that never send OSC 7501, the helper falls back to the foreground process: it reads the PTY's foreground process group with `tcgetpgrp` when output arrives, never on a timer. A program other than the shell in the foreground is running. The shell itself is idle. A bell or an OSC 9 or 777 notification marks the session as needing the user.

### 9.2 Marks

| Mark | Drawn as | Means |
|---|---|---|
| Filled dot | 7 pt disc in `text` | working |
| Ring | 7 pt circle, 1.5 pt stroke, in `text` | needs you: blocked, or a done or error not yet seen |
| Small dim dot | 5 pt disc in `textDim` | idle, or a done or error already seen |
| Dash | 7 x 1.5 pt bar in `textDim` | exited |

No mark uses the accent. Running and idle differ in size as well as brightness, so they still separate in a grayscale, blurred capture. Every mark clears 3 to 1 on `surface` and `surfaceRaised` in both palettes. The dim marks take `textDim` (provisional), which reads 5.72 to 1 or more on every ground a mark sits on (15.1). A done session stays a ring until its frame becomes active or is typed into; the app sends `Ack` and the helper clears it.

### 9.3 Attention queue

`Cmd-J` jumps to the next session that needs the user: blocked first, then error, then done, oldest first within each. Pressing it again moves down the queue. `Cmd-Shift-J` swaps back to the frame that was active before the jump. An off-canvas session that needs the user keeps its ring at full brightness while the rest of its row is dimmed. A session inside a collapsed folder stays in the queue, and the folder's row shows its mark (11.2).

## 10. Git

### 10.1 Reads

pli runs the user's own git, resolved from the login shell's `PATH` at launch, and never through the `/usr/bin/git` shim when a real path exists. Every read passes `-c core.fsmonitor=false` and runs with `GIT_OPTIONAL_LOCKS=0`. Four commands cover the sidebar:

- `git status --porcelain=v2 --branch -z` per worktree, for branch, upstream, ahead and behind, and dirty state;
- `git worktree list --porcelain -z` per repository;
- one `git for-each-ref` per repository, for every branch's upstream and counts;
- `git rev-list --left-right --count` for detached worktrees.

Counts show as `+N` and `−M` (U+2212), nothing at zero. No arrows.

### 10.2 Change detection

One FSEvents stream per repository's git directory and one per worktree root, with `node_modules`, build output and `.git/wt/` excluded. Exclusions are the only lever on delivered volume, and FSEvents honors at most eight per stream: a ninth disables all of them. Every stream uses `kFSEventStreamCreateFlagNoDefer` and a 0.05 s latency; only git-directory streams use `WatchRoot`, because each one holds a descriptor per path component. Latency merges trickles but not bursts, since a callback carries at most 32 events, so each stream arms a one-shot timer on its first event: 100 ms of quiet or a 1 s cap for git directories, 300 ms of quiet or a 3 s cap for worktree roots. The timer exists only while an event is pending. pli fetches only when asked and when it creates a worktree.

What a change costs does not grow with the number of worktrees. When the worktree list changes, pli starts streams only for worktrees that arrived and stops only those that left, reads each arrival's ignored folders once, and restarts a stream only when the worktrees nested in it changed. When a ref moves, one `git for-each-ref` says which branches differ from what their worktrees last read, and only those worktrees are read again.

### 10.3 Lifecycle

- **Create**: `wt switch --create <branch>` when `wt` is installed, so the user's path template and hooks run; `git worktree add` otherwise. pli then runs `git update-index --refresh` once, so the new index is not racily clean, and opens a new shell frame there.
- **Remove**: a safety check comes first: uncommitted changes, untracked files, commits not on any upstream, no upstream at all, stashes, a locked worktree, and commits that would be orphaned. A clean worktree removes on `Return`. Anything else lists what would be lost and asks for the worktree's name typed out. Removal runs through `wt remove`, or `git worktree remove` without `wt`. A worktree that a process still works in, such as a session's agent, stays until that process ends, since what it wrote after the check would be deleted unseen, so pli ends the worktree's sessions first (provisional).
- **Pin**: any frame's folder can be a favorite. `Cmd-D` or the context menu pins the active frame's folder, or the focused row's, and unpins it when it is pinned already. Favorites live in the New Frame list (6.2), not the sidebar (the owner's call, 2026-12-08).

### 10.4 Repositories

Retired on 2026-12-05 with the Worktrees view. A frame's repository is the one git reports for its folder, and `pli open` (11.13) asks git the same way. pli no longer adds repositories by hand or searches a folder for them.

## 11. Sidebar

The sidebar is a card like a frame (8.5), with 16 pt of inner padding. Two sections, top to bottom, and the wordmark on its plate at the card's foot (11.4).

1. **The room switch.** Two equal segments, Work and Personal, one to each Claude Code login (11.13). `Cmd-Shift-L`, `Cmd-Option-1` and `Cmd-Option-2`, or a click on either segment switches rooms. The switch is 30 pt tall with an 8 pt radius and a `hairline` outline. The current segment is 24 pt tall with a 6 pt radius and a `surfaceRaised` fill. Labels are SF Pro 13, the current one bright and the other dim. The hidden room's segment carries its most urgent mark 8 pt from its right edge, where a folder row's mark sits, so a session there that needs the owner never hides.
2. **The list.** The frames of the room on screen. Folders list first, in the order made, each with its frames indented 14 pt below it, then loose frames in the order they were made (11.2). A row never moves when its frame becomes active.

Every session row shows its frame number and its mark. The active frame's row takes a `surfaceRaised` fill with an 8 pt radius, inset 8 pt from the card's sides, and sets its number in `accentText`. Every other number is `textFaint`. The fill sits on the row of the active frame wherever that row is, and moves the moment another frame becomes active, by a click, a number key, the palette, Cmd-J, Cmd-Shift-J or a miniature on the canvas. A row that is not active and sits under the pointer takes the hover band (11.8). pli draws its own rows and its own focus ring, so the system accent color never leaks in.

### 11.1 Frame rows

Frame rows are 46 pt tall on a 48 pt pitch, in two lines. The whole row is the target.

- **Line 1**: the state mark, then the worktree name in SF Pro 13, in `text` when the frame is on canvas and `textFaint` when it is off. The frame number sits right-aligned on this line in SF Mono 11.
- **Line 2**: SF Mono 11 in `textFaint`, or `textDim` on the active row, "repo · state", with the state as a word: working, needs you, idle, exited.
- **Renaming.** A frame's name is its record's: its worktree's last folder, or "~" for the home folder, until the owner changes it, and the state file keeps it with the record (17). A double-click on a frame row (the first click activates the frame, as any click does, and a third click in a row opens nothing), Rename Frame in the row's context menu, and Rename Frame in the palette open an inline field over line 1's name, in SF Pro 13 `text` on `surfaceRaised` with a 4 pt continuous radius and a hairline edge in `hairlineActive`, with the whole name selected, its caret in `text` and its selection in `hairlineActive`. The palette command acts on the focused row while the list holds the keys and on the active frame otherwise. Nothing renames while the sidebar is hidden, and a room switch puts an open rename away (11.13). No key binding: Return keeps opening a row (11.3). The mark, the number and line 2 stay where they are, the row does not move and the canvas does not relayout. Return commits, Escape cancels, and a click away commits, as Finder and the folder editor do. Starting a rename while another is open commits the open one first, with what was typed in its field. The name trims at both ends and is one line, an empty name restores the worktree's own, and a name the frame already has writes nothing. Two frames may share a name, since the number tells them apart. Closing the frame, hiding the sidebar with Cmd-S, switching views, and opening settings, the palette or the quit card cancel the edit and write nothing. Cmd-1 to Cmd-9, Cmd-J and Cmd-Shift-J change the active frame, so they commit the edit with what was typed, as a click away does, and then act. A scroll of the list leaves the edit open and the field moves with its row, as Finder's does, clipped to the list's area so it never paints over the room switch or the plate, for a folder's field as for a frame's. While the field is up, keys go to it and reach neither the canvas nor the list, and output in the frame keeps flowing.
- **Where the name shows.** The row's first line, the label strip, the palette's frame targets and the accessibility labels ("Frame 3, pricing work, atlas, working"). The strip reads a name the owner gave alone, so a home frame reads "pricing work", and keep "repository / worktree" while the name is still the worktree's own. pli tells the two apart by comparing the record's name with what the worktree would be called, so renaming a frame back to its worktree's name returns the pair. The sidebar's second line and the accessibility labels still name the repository. A sidebar line that must be cut short draws the front of its text.

### 11.2 Folders

Folders are the owner's idea, the tonal lift is his pick, and so is their order, folders first (K17). Loose frames list in the order they were made. The other details below the first two items are provisional.

- Frames can be grouped into named folders. A frame belongs to one folder at most, and a folder belongs to the room it was made in, so each room lists its own (11.13).
- Hovering a folder row with the pointer, or moving keyboard focus onto it, lifts that folder's frames on the canvas: their fill goes to `surfaceLifted`, their edge to `hairlineActive`, an inactive frame's content up to 0.85 opacity, and they rise 2 pt at the lifted depth (15.4). The other frames hold still. The lift never changes the layout, never resizes a terminal, and never takes focus. Leaving the row settles them back (12.1).
- A folder row is 34 pt tall: the name in SF Pro 13, `text`, then a count pill 22 x 18 pt with a 9 pt radius and a `surfaceRaised` fill (`hairline` while hovered), holding the count in SF Mono 11, `textDim`. On hover the row takes a `surfaceRaised` band with an 8 pt radius. There is no chevron. The count and the 14 pt member indent carry the open state.
- A collapsed folder shows one mark at its right edge: the most urgent state among its frames, in the order needs you, working, idle, exited. A waiting session never hides inside a collapsed folder, and `Cmd-J` still reaches it.
- Folders list first, in the order made, then loose frames in the order they were made. A folder's frames keep the order they joined it in. Clicking a folder row, or Left and Right with the row focused, collapses and expands it, as in Finder's outline.
- Commands: New Folder (holds the active frame, or the selected rows), Move to Folder, Rename Folder, and Ungroup (the frames stay, the folder goes). All are in the palette, and New Folder is also on `Cmd-Shift-N`. Dragging a row onto a folder row moves it in.
- Closing a frame takes it out of its folder. An empty folder stays until it is ungrouped. Folders and their open state persist with the session records (section 17).

### 11.3 Keys

`Cmd-L` moves focus to the sidebar. There, Up and Down or `J` and `K` move, `Return` opens (a frame row opens its frame, and renaming it has no key, 11.1), `P` pins, `Delete` starts a removal, and `Esc` returns to the active frame. On a folder row, Left collapses the folder and Right expands it, and focus on the row lifts its frames, as a hover does.

### 11.4 Wordmark

The owner drew the pli wordmark and set it at the foot of the sidebar card, and he kept it centered (record 8b, his calls K18 and K19). On 2026-11-22 he asked for a container around it and picked the plate (K30), which matches the 248 x 154 plate he sketched behind the wordmark in Figma. On 2026-12-11 he picked logo A from two rounds in Figma: the wordmark with a terminal frame after its i. The letters' source is `Resources/pli-wordmark.svg`, three filled paths, the p, the l and the i, with an oblique geometric cut. The frame is geometry in `PliDesign.Logo`. Together they are 86.51 x 35.36 pt. `PliUI.LogoSVG` writes the logo at rest as standalone files, `Resources/pli-logo.svg` and the README's `docs/logo-light.svg` and `docs/logo-dark.svg`, with `swift run pli-capture <repository root> logo`, and a test fails when a file and the drawing differ. Everything outside the app draws from them: the README, the app icons and the web page.

- **The frame.** A terminal session's frame in the shape of pli's own, with continuous corners of 4.6 pt, as tall as the l from cap line to baseline and five to four in proportion. It leans at the letters' 10.50 degrees, the mean of the l's and the i's stems, sheared about the baseline as the letters are, so its left side runs parallel to the i and stands 4.965 pt after the i, the 3.069 pt gap between the l and the i times the golden ratio. At one gap the frame read as part of the word, so the owner set it 1.618 gaps off and called the logo final. A `>_` prompt is cut from its top left, 5.2 pt in. The chevron's arms are 2.7 pt across and cut flat like the letters' strokes, and the cursor and every line of text take the chevron's stroke, 1.88 pt. The cut prompt keeps the frame from reading as a fourth letter, the owner's note on round 1, where a frame with a command key read as "plio".

- **The plate.** The logo sits on a plate that is the foot of the sidebar card. The padding above and below the logo is 1.618 times its height, 57.21 pt each, so the plate is 149.79 pt from its top edge to the card's bottom edge. Both come from the logo's height and the golden ratio (`Metrics.Plate`) and are not typed in. The plate spans the card's full width and runs to the card's bottom edge, clipped by the card's continuous bottom corners, so it reads as part of the card and not as a card inside it. Its top edge is straight, and it lies on the nearest device pixel so the edge is crisp, which holds the height within half a pixel of the formula (150 pt at 2x, 149.67 pt at 3x). A card shorter than the plate is covered whole.
- **Palette.** The plate takes the opposite palette. In Day it is Graphite's `surface` with the logo in Graphite's `text`, and in Graphite it is Day's `surface` with Day's `text`. It switches with the appearance at once, as everything else does.
- **Optical center.** The logo sits at its optical center, not its box's. The frame's mass and the p's descender pull the box away from where the eye reads the mark, so its optical center is 47.941 pt across and 15.514 pt down the drawing, the centroid of the filled area at rest, the letters and the frame with the p's bowl and the prompt taken out. That is 4.69 pt right of and 2.17 pt above the box's center, so the logo sits that far left of and below a box-centered one, with the optical center at the plate's center in both directions. A test measures the centroid again from the paths the layer draws (item 25 in section 19).
- **Size and color.** The logo keeps its drawn size at every sidebar width. It rests in the plate's `text`, vector shapes drawn from the source paths and the frame's geometry so it stays crisp at every scale. Under the pointer or the keyboard's focus it plays its run once and holds it in the plate palette's `accentText` (11.5). `text` reads 10.99 to 1 on Day's plate and 14.28 to 1 on Graphite's, and `accentText` reads 6.75 and 9.47, each over the 3 to 1 a graphic needs. An appearance change recolors it at once.
- **The run.** The splash's session (12.5), which the hover plays too. A fill sweeps across the logo from the p's foot to the frame's right edge, its edge leaning with the letters, while the frame types a two-word command one key at a time, runs it, prints five bars of output on two lines, and prints a square, a circle and a triangle last, Kandinsky's pairing from the Bauhaus. The command, the output and the cursor are cut from the frame like the prompt, so they read on any ground. Each shape lands from 0.4 of its size on the mark curve (12.1). On the plate the shapes take the room's own terminal colors, its bright red, bright blue and bright yellow, except that Graphite's yellow runs orange beside Day's brown accent and gives way to Graphite's brass. Each step is a Core Animation keyframe, the screens as discrete path keyframes, and nothing runs at rest.
- The rows above the plate scroll inside the card and stop 24 pt above the plate's top edge, so the list never runs under it.
- The whole plate opens settings when clicked (11.5), and it hides with the sidebar. The button is the plate's drawn shape: the two bottom corners the card's curve cuts away take no click, show no pointing hand and do not hover the logo.

### 11.5 Settings

Settings is one card at the overlay depth (15.4), centered over the window, 480 pt wide with 24 pt of padding and the 12 pt card radius. It opens from a click on the wordmark, `Cmd-,` and the palette, and `Cmd-,` again, Escape, Done or a click on the scrim closes it. Nothing inside it is a card: sections are separated by space alone. The room sets the palette (11.13), so Settings holds no appearance choice.

- **Title.** "Settings" in New York 20 pt, `text`, with 20 pt below it. Section labels are SF Pro 11 with 2 percent tracking in `textFaint`, 12 pt above their control, and sections are 28 pt apart. Everything else is SF Pro 13 and 11 and SF Mono 11 and 13, with brightness carrying hierarchy.
- **App icon.** Three tiles, Field, Petals and Moon, each showing its icon at 96 pt, 24 pt apart, with the name 8 pt below in SF Pro 11. The chosen tile carries a 2 pt ring in `accent`, 3 pt outside the icon and following its shape, and its name takes `text`. A hovered tile carries a 1 pt ring in `hairlineActive`. The choice is stored under the defaults key `appIcon` (field, petals, moon).
- **Text size.** A stepper in the room switch's shape: minus, the size in SF Mono 13 such as "13 pt", plus, and Reset once the size differs from 13. It runs the commands behind `Cmd-+`, `Cmd--` and `Cmd-0`. One line below, in SF Pro 11 `textFaint`, says how many frames can show their text at that size on this display: "Up to 3 frames show their text on this display", or "Up to 1 frame shows its text on this display". It is a ceiling, since a canvas of more frames than that shows fewer (section 5). The canvas holds ten either way, and the frames past those show their names.
- **Option key.** A control with Both send Alt (the default, 8.4), Left sends Alt (the right Option composes) and Both compose, stored under the defaults key `optionKey` (both, left, none). It applies to the next key press in every frame.
- **Usage counts.** A control of two segments, On and Off, as wide as the text size stepper, stored under the defaults key `shareUsage` (on when absent). Under it, 8 pt below, two lines in SF Pro 11 `textFaint`, the owner's pick of 2026-12-06: "Counts each install and each day you use pli, with its version and macOS." and "Nothing from your sessions." Off stops every count from that moment (18).
- **Foot.** pli's version and build in SF Mono 11 `textFaint` at the left, and Done at the right with a hairline edge and a `text` label. No control carries a filled primary treatment.
- **Scrim.** A blur of 12 pt and a tint of `bg` at 0.60 in Graphite and 0.55 in Day cover the whole window. The scrim and its filter join the layer tree when settings open and leave it when they close, so nothing filters at rest.
- **Wordmark.** The whole plate under the logo is the button. Its hit area is 44 pt each way at least, and in practice the card's width by the plate's height. It takes the pointing-hand cursor. On hover or focus the logo's run (11.4) plays once in 1.2 s, the splash's run from the end of its fade in to its full sweep at that pace, and holds its last frame in the plate palette's `accentText` until the pointer and the focus leave, when it cuts back to rest. A click stops the run and returns the logo to rest, where it stays until the pointer leaves, and opens settings. Under Reduce Motion the hover shows the last frame at once. The plate draws pli's own focus ring: 1.5 pt in the plate's `text`, 8 pt inside the plate's edges with an 8 pt radius, clear of the card's corners. `Cmd-,` is unchanged, and `Cmd-S` hides the plate with the sidebar.
- **Window.** The window's content is never smaller than the card with 24 pt of margin on each side, 528 by 650 pt, so Done is always inside it. The rooms took the Appearance and Repositories sections out, which lowered it from 698, and Usage counts added 120.
- **Keys.** Settings opens with focus on the chosen icon. Tab moves between the groups, the icons first and Done last, the arrow keys move within a group, and Space or Return chooses. While open, the canvas takes no input: a command other than the text size and Settings itself closes the card and does not run, and only Quit runs through. Opening and closing cut, as the palette does.

### 11.6 App icons

The icons are built by `scripts/make-icons.swift` from the owner's 512 px Figma artwork and the logo's vector, and the outputs sit in `Resources/AppIcons`. Each is the artwork inside the system's continuous-corner shape, 824 px on a 1024 px canvas with a soft shadow, with logo A from `Resources/pli-logo.svg`: its letters where the owner placed the wordmark, at the same size, and the frame running on to their right with the prompt cut through to the artwork. `Resources/AppIcon.icon` holds Field's full-bleed artwork for Icon Composer's format, which `build-app.sh` compiles with `actool` into `Assets.car` and `AppIcon.icns`, so macOS draws the bundle's own icon natively.

While pli runs, a choice sets the Dock icon at once through `NSApp.applicationIconImage`. While pli is closed, the Dock draws the choice through `PliDockTile`, a Dock tile plug-in in `Contents/PlugIns` that reads the `appIcon` default and draws nothing for Field, which leaves the bundle's icon showing. The plug-in is signed with the bundle, and nothing inside the bundle changes when the choice does. `NSWorkspace.setIcon(_:forFile:)` was tested and rejected: it writes a custom icon file and a Finder info attribute into the bundle, and `codesign --verify --deep --strict` then fails with "resource fork, Finder information, or similar detritus not allowed".

### 11.7 Hiding the sidebar

`Cmd-S` hides the sidebar and shows it again. It is a command in the registry, so the View menu lists it, as Hide Sidebar and then as Show Sidebar, and so does the palette (14).

- Hidden, the canvas takes the whole content rect inside the 10 pt inset, and the layout engine lays the frames out across it (5, rule 1), so more of them may show their text. The cap rises and falls with the width, and the frames a narrower canvas bumped come back when it widens (6.3). Settings stays on `Cmd-,`, and the wordmark and its plate go with the sidebar.
- The card slides out to the left until it is 12 pt past the window's edge while the frames move on the relayout spring, and showing reverses it (12.2). Under Reduce Motion both cut. Once the slide settles the card's view is hidden, so it takes no pointer, no key and no accessibility, and nothing runs.
- Hiding drops the hover and any lift a folder row held, and gives the keys back to the active frame if the list held them.
- The choice is kept in `state.json` (17) and read at launch, so a relaunch lands with the sidebar as it was, at once.

### 11.8 Active and hover

- Rows keep a stable order (11.2). The number on each row is its current shortcut, so `Cmd-1` always reaches the active frame, and the row that carries 1 is wherever its frame was made.
- A row that is not active and sits under the pointer takes a band in the active fill's shape, 8 pt in from the card's sides with an 8 pt radius, in `rowHover` (15.1): about halfway from `surface` to `surfaceRaised`, so hover reads as a step toward active and never as active. Hovering the active row changes nothing. Frame rows, Worktrees rows and session rows take it. Folder rows keep the `surfaceRaised` band of 11.2, and a repository's heading answers no click, so it takes none.
- Faint text on a hovered row steps up to `textDim`, as it does on the active fill, because `textFaint` falls under 4.5 to 1 on the band (15.1).
- The band cuts in and out with no animation. Rows track the pointer with `mouseEnteredAndExited`, `activeInKeyWindow` and `inVisibleRect`, never `mouseMoved`, so nothing runs while the pointer rests or moves inside a row. The window resigning key clears it.
- Keyboard focus keeps pli's own ring, apart from both.

### 11.9 Retired

Retired on 2026-12-05 with the Worktrees view. The sidebar lists frames only.

### 11.10 Quitting

A quit the owner starts, which is `Cmd-Q`, Quit in the pli menu and Quit in the Dock's menu, opens a confirmation over the window and does not quit. Quitting never ends a session (6.5), so the card says so, and what the stop saves is the relaunch and the reflow.

- **Card.** Settings' form at a smaller size (11.5): the same blurred scrim over the whole window and one card at the overlay depth (15.4), centered, 480 pt wide with 24 pt of padding and the 12 pt card radius. The title "Quit pli?" is New York 20 pt, `text`, on a 24 pt line. 8 pt below it comes one line in SF Pro 13, `textDim`: "Your sessions keep running, and pli picks them up when it opens again." The line is 430 pt wide, inside the 432 pt content width, so it never wraps. 28 pt below the line, at the right edge, sit Cancel and Quit, each 64 by 28 pt with the 8 pt radius and 8 pt apart, in SF Pro 13. The card is 154 pt tall.
- **Emphasis.** Cancel is quiet, a hairline edge and a `text` label. Quit is the one filled control in the view (RUL-CORE-014): the fill is `text` and the label is the card's own fill, `surfaceRaised` in Graphite and `surfaceLifted` in Day, which reads at 12.8 to 1 and 11.8 to 1. Settings keeps its rule that no control there is filled.
- **Keys.** Focus starts on Quit and shows pli's own ring. Escape or a click on the scrim cancels. Return, Enter or a second `Cmd-Q` quits, so a deliberate quit costs one more keystroke. A held `Cmd-Q` opens the card and its auto-repeats do nothing, so the second press has to be a new one. Space chooses the focused button, and Tab and the arrow keys move focus between the two.
- **What skips it.** A quit with a reason in its Apple event (`kAEQuitReason`), which is a log out, a restart, a shut down or any quit the system asks for, quits at once, as does a quit by `SIGTERM`. So does a quit while the card is showing, Quit and End Every Session, which asks once on its own, and a quit before the main window shows, as during the splash.
- **Other overlays.** Settings or the palette closes first and the card shows. While the card shows, the canvas takes no input, and every command other than Quit is held and does not run. A window that is miniaturized or an app that is hidden comes forward first, so the card is never out of sight.
- **How.** `applicationShouldTerminate` returns `terminateLater` and shows the card, and Quit or Cancel answers with `replyToApplicationShouldTerminate`. Closed, no overlay, scrim or filter exists. Open, nothing runs: each change is a turn of the run loop from a click or a key. Opening and closing cut.

### 11.11 Retired

Retired on 2026-12-05. Scraps left pli, and its core and its phone app went back to the Scraps repository. Nothing of the room remains: no third segment, no `Cmd-Shift-S`, no Scrap menu, no Scraps pane in Settings and no writing face.

### 11.12 Usage gauges

Two small dials sit above the wordmark plate and read the account's two weekly limits: the week across all models, and Fable's own (the owner's call, 2026-12-05). Personal accounts measure no session limit, so neither dial reads one. The design is round 4d, drawn in Figma on page "pli · gauges · round 1", section "Gauges, round 4d · discs with depth" (the owner's calls, 2026-12-08): needle dials after the Porsche 964's cluster, each a disc in the plate's color set on the card with its face sunk behind its ring, and no reset or updated line.

- **The dial.** A needle over a scale of 240 degrees, zero at 8 o'clock and the limit at 4, 84 pt across. The face is the plate's `surface` inside a 1.5 pt ring of the plate's `hairlineActive`, and sits behind the ring: an inset shade falls 2.5 pt from above with a 7 pt blur, at 0.26 on a light face and 0.60 on a dark one, and a white lift rises 1 pt at its foot with a 2 pt blur, at 0.50 and 0.06. Both stay inside the face. Majors, 1.75 pt from 30.5 to 36 pt out, mark every tenth in the plate's `text`, and minors, 1 pt from 33.5 to 36 pt out, sit between them in `textDim`. The last fifth of the scale, its ticks and a 1.5 pt band along the majors' inner ends at 29.4 pt, is printed in the plate's `limit`. The needle is a tapered blade in `text`, 0.9 pt wide at its tip 33.5 pt out and 2.8 pt at its tail 6.5 pt behind the hub, over a 9 pt hub in `text` with a 3 pt pin in the face's color. Past the limit it rests on the stop at 4. The third of the face below the hub is the needle's gap, which it never enters at zero or at full.
- **Pace.** A small triangle in `textDim` outside the scale, its point inward from 40 to 37 pt out and 4.4 pt across its base, stands where the window's elapsed share would put an even spend. It stays hidden for the window's first 3 percent, about five hours, when any burst would read as running ahead.
- **Warning.** A dial's reading takes `limit` once its limit is spent, or once its share used runs 10 points or more ahead of the share of the week gone. The needle keeps its ink, nothing else changes, and nothing blinks or animates.
- **Type.** The label, "Week" or "Fable", in SF Pro Medium 8.5 in capitals at 10 percent tracking, `textFaint`, its capitals centered 14 pt below the hub. Under it the reading in SF Mono Medium 14, its capitals centered 27 pt below the hub, in `text` or `limit`, with a percent sign. Both sit in the needle's gap. The reset and updated times live in the usage card alone (11.14; the owner's call, 2026-12-08).
- **Place.** The two dials sit on the card itself, centered as a pair 22 pt apart, and stop 24 pt above the plate. Nothing surrounds them, and each draws in the plate's palette. The list stops 24 pt above the dials. A click on the dials' band opens the usage card (11.14).
- **Narrow cards.** A dial keeps 84 pt while two fit in the card less 60 pt, and shrinks with the card below that, its radii scaling and its strokes and type holding their size; the gap between the dials holds too. Under 78 pt it drops its minor ticks, the order Porsche's small dials shed marks in. Under 64 pt the dials leave the card.
- **Wide cards.** On a card wide enough for two dials of more than 84 pt beside a 24 pt gutter, each dial takes 86 percent of its half, up to 157 pt, which a 32 inch display at full screen reaches; the 14 inch display at full screen gives about 87 pt. Unlike the narrow case, the whole dial grows: stroke weights, the needle's width, the hub, the reading, the label, the face's shade and the gap between the dials all scale with it, so a large dial is the same object and not a thin outline. The band rounds up to whole points.
- **States.** Before the first reading the dials draw their scale, labels and a hub in `textFaint`, and nothing else. An account that reports no plan limits, or a first request that fails, reads "No reading" in the label's face, `textFaint`, where the reading sits, with no needle, no pin and no pace mark over the faint hub, and a window the account does not report reads the same on its own dial. A later failure keeps the last reading. An account with limits whose answer carries none was refused by Anthropic's usage endpoint, most often with a 429, and counts as a failure, never as an account without limits.
- **The reading.** pli runs `claude` once with Claude Code's usage control request over stream-json: no prompt, no model call, no tokens, under a second. The request is not in Anthropic's public documentation; it was checked against Claude Code 2.1.337. The run turns hooks and MCP servers off, drops `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT` and `ANTHROPIC_API_KEY` so it answers for the owner's own login, and names the account with `CLAUDE_CONFIG_DIR`, so each room reads its own login (11.13). `claude` is found on the login shell's PATH, then in `~/.local/bin`.
- **The kept reading.** Claude Code keeps the last reading any session on a login took, with its time, as `cachedUsageUtilization` in that login's global config file: `~/.claude.json` for the default login and `.claude.json` inside a room's config folder. pli reads it before asking. A kept reading under 5 minutes old answers in place of the ask, so a login whose sessions are working costs the endpoint nothing from pli. An older one stands in when the ask is refused, and the refusal still holds the next ask. A window whose reset has passed since the reading leaves it. The usage card's foot reads the kept reading's time. On 2026-12-05 the Personal login's endpoint refused every ask from 3:39 PM on while Claude Code still held that afternoon's reading, which is why the dials read "No reading" (the owner's report).
- **When it asks.** At launch, after any frame's agent leaves `working`, and every 15 minutes, never twice within 5 minutes; a finish inside that spacing asks once when it ends. Every Claude Code session on a login shares the usage endpoint's limit with pli, so a failed ask holds the next for 15 minutes, doubling to an hour while failures repeat, and a reading clears the hold. On 2026-12-05 the Personal login drew a 429 that Claude Code held for 52 minutes, under the 2-minute spacing this replaced. Captures and smoke runs never ask.
- **A room's own dials.** The dials belong to the room on screen (11.13): their two titles, what they read, and whether they ask on a period. Work and Personal read Week and Fable as above. A room's dial may show a numeral of its own, such as an amount, in place of the percentage; a numeral wider than 38 pt, the gap's width at the reading, shrinks to fit, and a percentage never does. A room whose dials have no period asks when it comes on screen, under the same spacing and backoff, and never while it is out of sight.

### 11.13 Rooms

pli holds its rooms in one window, one to each Claude Code login (the owner's calls D1 to D8, 2026-12-05). A room catalog lists the rooms a build offers, in order, each with its name, palette, login, dials and the step before its frames (6.2). This build offers two, Work and Personal, and the switch names them in that order (11). Nothing in the code limits the count.

- **Names.** Work and Personal are the rooms' own names, and no account's. A double-click on a room's segment, or Rename Room in the palette, opens an editor over the segment, in the rename field's shape (11.1) with the name centered. Return keeps the name, trimmed and at most 20 characters, an empty name restores the room's own, and Escape or a click elsewhere ends it as a frame's rename does. The switch and the usage card show the name, and the state file keeps it under `roomNames` (17).
- **Logins.** Personal is Claude Code's default, `~/.claude`. Work is `~/.claude-work` unless the defaults key `workLoginFolder` names another, under the home folder or absolute.
- **Earlier names.** A room value the state file holds that this build does not name reads through the defaults key `roomAliases`, old value to new, so an install that saved rooms under other names keeps them without the code naming any. In a file from before the format stamp (17), a value with no alias opens Personal, as it did through 0.5.1. In a stamped file a room this build does not offer is kept: its frames, folders and name stay out of sight, are never launched or adopted, and are written back as they were read on every save, so a build that offers other rooms loses nothing to this one. The room on screen then opens on the catalog's first.

- **A frame's room.** A frame belongs to the room it opened in, for its life. A Work frame starts with `CLAUDE_CONFIG_DIR` set to `~/.claude-work`, and a Personal frame starts with it unset, whatever pli itself inherited, so Claude uses its default `~/.claude`. Shell frames carry the same setting, so `claude` typed in one runs on its room's login. Records and folders from before rooms belong to Personal.
- **What each room keeps.** Its own canvas, spiral order and parked frames, its own list and folders, and its own palette: Work shows Day and Personal shows Graphite. On a switch the window, the sidebar, the canvas and every frame recolor at once, with no animation, and nothing in Settings or the View menu chooses a palette. A frame's helper and mirror keep their room's colors for life, so a program in a hidden frame that asks for the background hears its own room's.
- **Shared.** Favorites, which the New Frame list offers in every room and which open a frame in the room on screen; whether the sidebar is hidden; the text size; the attention queue.
- **Switching.** `Cmd-Shift-L`, which steps through the catalog's rooms in order and wraps, `Cmd-Option` with a room's number in that order (14), a click on a room's segment, or reaching a frame of a hidden room. Switch Room works with the sidebar hidden. A hidden room's sessions keep running: their helpers stay, and their links step down to events, as an off-canvas frame's do (6.3). A switch drops the list's focus, selection, hover, lift and any rename in progress. Frame numbers count within the room on screen.
- **Attention.** `Cmd-J` reaches the next session that needs the owner in any room, and a frame in a hidden room brings its room forward first. Each hidden room's segment carries the most urgent mark among its frames (11).
- **The header.** The switch is how this build shows rooms. A build may give the sidebar another header in its place: the sidebar asks it for its height and drawing, what a click in it chooses, where a room's name editor sits, and what the wordmark plate does. With the switch the plate opens Settings. A header that draws no room name turns Rename Room off, and hiding the sidebar, or opening Settings or the palette, closes whatever the header has open.
- **Gauges.** The dials (11.12) read the room on screen. Each room asks its own login through its own config folder, and a reply that finishes in a room asks for that room's reading.
- **`pli open <folder>`.** The command line asks the running app, by a distributed notification, to open a frame in the folder in the room on screen, or to bring forward a frame of that room already open there. The folder is made absolute against the working folder, and a path that is not a folder is refused with exit status 66. `fin <name>` calls it once Worktrunk makes the worktree, so the new worktree's frame opens with no click. Any local process can post that notification, so the app opens only a folder that exists, and at most one a second.

### 11.14 Usage card

A click on the gauges, or Show Usage in the palette, opens one card at the overlay depth over the same scrim as settings (11.5), for the room on screen (the owner's ask, 2026-12-05: everything Claude serves that he can use and read, tabbed, with a plain way out). The kit is settings': its padding, title, section labels, foot and Done. The layout and words below are the lead's, provisional until the owner sees them.

- **Frame.** 560 pt wide, its height the tallest tab's, so it holds still while the tabs change. The title is the room's name in the display face. Three tabs, Usage, Stats and Models, stand in the title's row at the card's right edge, 240 pt wide, in the room switch's shape. It opens on Usage every time. The foot reads the plan and where the numbers come from in SF Mono 11 `textFaint`, "Max plan · updated 2:14 PM" on Usage and "Max plan · through Dec 4" on the other two, with Done at the right.
- **Leaving.** Escape, Done, a click on the scrim, Show Usage again, or any other command, which closes the card and does not run; quitting is the one exception, as for settings.
- **Usage.** Three limits, each a name in SF Pro 13 with its share in SF Mono 13 at the right ("41% used"), its reset under it in SF Mono 11 `textFaint` ("Resets Tue 5:00 AM"), and a 6 pt bar: `hairline` track, `text` fill, and the gauges' pace mark (11.12). Current session reads the 5-hour window, All models this week the week, and Fable this week Fable's own. A limit takes `limit` for its share and fill on the gauges' rule. A plan without a session limit reads "No session limit" with no bar. Under them, Extra usage reads "Off, out of credits", "Off", "$12.40 of $50.00 used" or "On", and the section leaves when the answer says nothing about it. Opening asks the login for a fresh reading under the spacing and backoff of 11.12, taking Claude Code's kept reading where 11.12 says to, and the card shows it when it comes. Before any reading the rows read "No reading" and the foot "not updated yet".
- **Stats.** Claude Code's own stats file in the room's config folder, which it computes through the day before. An activity grid, one 12 pt cell per day on a 15 pt pitch, weeks as columns ending on the last computed day's week, as many weeks as fill the card: an empty day in `hairline`, an active one in `text` at 0.22, 0.42, 0.66 or 1 by which quarter of the shown active days its messages fall in, with the first and last dates under it. Then a table of Sessions, Messages, Tool calls and Active days for 30 days and all time, and Current streak, Longest streak, Busiest day and Peak hour. A login with no file reads "No stats for this login yet".
- **Models.** The models of the last 30 days, busiest first, at most five: the name ("Opus 5.5"), its share of those days' tokens, a bar of that share, and "17.5B tokens · 28.2B all time" under it, then "Token counts include cached context." Cached context is most of every count, so the share is the number to read.
- **A room's card.** The room on screen gives the card its tabs, its limit rows and the line under them. Work and Personal show the three tabs and three limits above. A room may show fewer: with one tab the tabs leave the title row and focus starts on Done. A row's caption, such as an amount of a budget, stands in for "N% used". A row's reset names the date for a window longer than a week, "Resets Dec 31 at 7:00 PM", the time alone for a daily one, and the weekday for a week. A room may put a breakdown of its reading, its three largest parts, in the extra-usage line's place. Only Claude's models count, found by "claude" anywhere in the id, so one named through a cloud provider's prefix counts and another provider's model in the same login's folder does not.
- **Keys.** The card opens with focus on the tab shown. Left and Right move along the tabs and choose as they go, Tab and Shift-Tab move between the tabs and Done, Return or Space presses, Escape leaves.
- **The gauges as a button.** The dials' band takes the click, with a pointing hand, and each face steps to the plate's `rowHover` while the pointer is over it, as a row does (11.8). Its labels step to `textDim` with it, since `textFaint` never sits on `rowHover` (15.1).
- **Left out.** Claude Code's answer also carries a breakdown by skill, agent, plugin and MCP server for the day and the week, and its stats file a longest session and an estimated API cost per model. The breakdown was empty on the one login read, so its shape is unconfirmed; the longest session on this Mac runs 30 days, a session left open, which reads as noise; and a cost on a subscription that pays none misleads. Each can come in once the owner asks.

## 12. Motion

The motion doctrine decides every value here. Chapter slugs cite the corpus.

### 12.1 Primitives

| Primitive | Used for | Value | Core Animation |
|---|---|---|---|
| Relayout spring | every change to a frame's geometry | perceptual 0.25 s, bounce 0; 99 percent at 264 ms | `CASpringAnimation(perceptualDuration: 0.25, bounce: 0)`, which is mass 1, stiffness 631.7, damping 50.27 |
| Mark transition | a state mark changing shape or brightness | 150 ms on the swift curve | `CAMediaTimingFunction(controlPoints: 0.23, 0.88, 0.26, 0.92)` |
| Lift | a folder's frames rising on hover or focus, and settling back | up on the relayout spring, after a 100 ms dwell for a hover, and back on the exit fade's spring (provisional) | additive springs in one `CATransaction`: the rise on each frame view's `sublayerTransform`, and tone, edge, scrim and shadow as opacities of fixed layers |
| Exit fade | a frame leaving the canvas, the palette closing | perceptual 0.18 s, bounce 0; 99 percent at 190 ms | stiffness 1218.5, damping 69.81, `allowsOverdamping` |
| Instant | the palette and settings opening, closing and filtering, the room switch, pinning, list changes, the accent | no animation | actions disabled |

Sources: `simulating-physics` (no bounce without momentum; a keystroke has none), `line-minimap` (the relayout spring), `nextjs-dev-tools` (the swift curve, and skipping animation when updates outrun it), `motion-choreography` (exits run faster than entrances), `responsive-interfaces` (frequent keyboard actions stay short and never block input), `contained-gestures` (a short grace before an unintended trigger).

### 12.2 Rules

- No overshoot anywhere. A frame that overshoots breaks the even 10 pt gap.
- The accent never animates. It cuts to the new active frame on the keystroke, rides that frame's spring, and two accents never share the screen.
- Nothing animates at launch but the splash (12.5). It is the only motion before the interface, it plays once, and the first real draw of a frame is the reveal that follows it.
- Every transition is interruptible. A new command retargets the springs in flight with additive animations, keeping position and velocity.
- A retarget mid-lift starts from the presentation value and never jumps.
- A hover lifts a folder's frames only after the pointer stays 100 ms in its row (provisional), so a pointer on its way elsewhere lifts nothing. A one-shot timer counts the 100 ms and exists only until it fires or the pointer leaves. Once a folder is lifted, moving to another switches at once: the old frames settle while the new ones rise. Keyboard focus lifts with no wait, and a folder's frames rise together, with no stagger. The depth research's motion note (`depth-motion.md` in the effort folder) sets these timings.
- The 2 pt rise rides each frame view's `sublayerTransform` on an additive spring, so a reversal keeps its velocity. AppKit resets a backing layer's own `transform` on the next frame change, so the lift never uses it.
- Sidebar rows track the pointer with `mouseEnteredAndExited`, `activeInKeyWindow` and `inVisibleRect`, never `mouseMoved`. The lift drops when the window resigns key. A hover band cuts in and out (11.8).
- The sidebar card hiding or showing rides the relayout spring with the frames, and its view leaves the tree once the spring settles (11.7). Under Reduce Motion it cuts.
- Updates that arrive faster than 150 ms apart skip their animation and land on the final state.
- Nothing loops. A waiting ring appears in one mark transition and then holds still, so idle stays at zero.
- A frame that crosses the text floor keeps its image and scales it with its card on the relayout spring, so the cascade moves as one surface: the layer that showed its last frame becomes the miniature's image at once, and the compositor scales it as the card moves, with no scrim and nothing held at 1:1. A miniature growing back shows its image, scaled up with the card, until its first draw at the new size, which waits for the grid to reach the helper, and the image goes at that draw. Both cut under Reduce Motion. Nothing runs once the move settles.
- Nothing animates once a move settles.
- Under Reduce Motion every frame move is instant, and the lift changes tone and shadow at once, with no rise. The doctrine has no reduced-motion chapter, so Apple's guidance is the floor here.

### 12.3 Snapshots

During a transition each moving frame shows its last presented IOSurface as layer contents, drawn at 1:1 with nearest filtering, clipped to the moving bounds and anchored at the edge nearer the cursor (12.4). Scaling a snapshot softens text and pops at the end; crossfades ghost. Each moving frame carries its shadow in the same transaction (15.4). The live renderer resumes when the frame lands.

### 12.4 The resize

One resize at the end of a transition, as the brief locks it, so a TUI redraws once. Measured on Claude Code 2.1.330 over 640 resizes, the redraw lands inside one synchronized block in a median of 4 to 9 ms and at worst 28 ms; an earlier draft moved the resize to the start, which sent two resizes in 10 of 10 retargeted bursts and saved only one display frame. The frame stays frozen on its last image through the motion and the redraw, then reveals on the first render hold that starts and ends after the resize, or after 4 ms of quiet, capped at 50 ms. The held image anchors at the edge nearer the cursor, so the prompt stays put while the frame grows or shrinks.

A frame whose size is about to change makes the surface its first frame at that size draws into one turn after the move starts, with a clear of it queued that nothing waits for, so the GPU has taken the surface up by the time the move ends. Without it the first frame at a new size waited 5.7 ms for the GPU to schedule a 14.7 MB surface it had never seen, in the same turn as the redraw, and the turn that ended the first swap of a run took 6.2 to 8.0 ms. A live resize never prepares, because it takes a new size on every frame.

### 12.5 The launch splash

Every launch shows the owner's chosen photograph in a window of its own for 4.0 s, from its first frame to its last (K23), and the interface follows it. This is the one exception to a launch without motion. Behind the splash the main window is built and held out of sight: the helpers reconnect, the sessions restore and the first grids wait for the window's full screen size, as they do at every launch. When the splash's fill has warmed, the main window shows and enters native full screen while the splash fades out over it, so the interface takes keys at once when the splash goes.

The window is the image, 720 x 408 pt, centered on the screen that holds the pointer and above other windows, with continuous corners of 16 pt (provisional). Clear margin of 64 pt surrounds it so the shadow can fall: the overlay depth's three layers from 15.4 in Graphite's black, each cast from a `shadowPath` of the image's outline. The image is `Resources/splash.png`, 1440 x 816 px, which draws two pixels to a point and so fills a Retina display at full density. The window has no title and no other chrome. The logo is its progress bar.

The photograph is a rooftop view across Brooklyn to the Manhattan skyline, by Joshua Armstrong on Unsplash, free under the Unsplash License. It is cropped to the source's full width, 2880 px, and drawn down to 1440 x 816 px, with the crop set so the image's center falls on the stone band under the building's cornice. Logo A stands at the image's exact center, by the owner's call, 360 pt from its left and 204 pt from its top, as the progress bar (11.4). It is drawn two points to a unit of its drawing, 173.03 pt wide, its box centered across the image and its letters' body, cap line to baseline, centered down it, so the descender hangs below the center as it would on a line of type. The track is the logo itself, and its ink is white at 0.28. The fill is `#FFD2AB`, the mean of the brightest 3 percent of the image's pixels, and it warms to `#FEC295`, the mean of the low sky just above the skyline. The fill sweeps across the logo from the p's foot to the frame's right edge, its edge leaning at the letters' slant. While it fills, the frame runs its session: the command types one key at a time during the slow eighth and runs as it ends, the output prints during the fast part, and the square, the circle and the triangle land last in Day's terminal red, blue and yellow, `#7A3528`, `#416F9E` and `#8A6419`, each 3.35 to 1 or more on both fills. The triangle settles as the fill completes. Everything in the frame but the shapes is cut from the logo, so the photograph shows through it. Nothing blooms around the logo, by the storyboard the owner approved on 2026-12-11: the shapes landing is the moment that means done.

| From | To | What happens |
|---|---|---|
| 0.0 s | 0.2 s | The splash fades in |
| 0.2 s | 2.2 s | The logo fills its first eighth, slowly, on the slow curve, while the command types |
| 2.2 s | 2.9 s | The logo fills the rest, fast, on the swift curve, which lands softly, while the output prints and the shapes land |
| 2.9 s | 3.4 s | The fill warms and the logo holds |
| 3.4 s | 4.0 s | The main window shows and enters full screen as the splash fades out |

Core Animation plays every motion from keyframes that `PliDesign.Splash` and `PliDesign.Logo` hold as data: the sweep's two masks, the frame's screens as discrete path keyframes, each shape's landing, the fill's color and the splash's opacity. No timer runs per frame. One one-shot wake at 4.0 s ends the splash, and the warmth's own completion, at 3.4 s, hands over to the main window. If it never arrives, ending the splash hands over. The swift curve is the mark transition's (12.1), which `nextjs-dev-tools` sets as the one short curve for state changes. The slow curve is `controlPoints: 0.42, 0, 0.58, 1`, a named gap, because the doctrine's system holds no symmetric curve. The fade out is longer than the fade in, against `motion-choreography`'s rule that exits run faster: the owner's table gives it the whole of the full screen entry.

- Any key or a click skips straight to the interface (provisional). The splash cuts, the main window shows and enters full screen at once, and the key or click goes no further. Command-Q still quits.
- If the app is not the active app when the splash hands over, because the owner switched to another app during the hold, the main window is ordered front without taking the keys from that app, and it enters full screen when the app is next activated and the window becomes key. The launch smoke run (16.3) fails on a handover that ends with the main window not key, and on a run that never reaches full screen.
- Under Reduce Motion the fades become cuts and the logo shows its last frame, filled, warm and holding its shapes, from the splash's first frame to its last at 4.0 s. Nothing moves.
- Once the splash ends its window, its layers and its image are released, and nothing of it is left in memory or in the layer tree.
- Tests, the smoke run and the captures skip the splash through one switch: the controller shows it only when launched as the app.

## 13. Command palette

Another card can take the palette's card, field and ranking with a header, a field hint and an empty line of its own, and its rows may carry a right-hand column in the data face where a shortcut would sit, such as a price.

`Cmd-Shift-P` opens it, as in Ghostty and Zed; `Cmd-K` stays the terminal's clear-scrollback. A New York header, then a field, then rows of action, target and shortcut. Ranking: exact prefix, then fzy's score, then recent use, where each use adds one and the sum halves every 10 days. Every action in the keyboard map is in the palette with its shortcut shown, Settings among them (11.5), and so are the folder commands (11.2) and Rename Frame (11.1). Frame, folder, worktree and favorite names are targets. It opens and filters with no animation, and it sits at the overlay depth (15.4).

## 14. Keyboard map

| Shortcut | Action |
|---|---|
| `Cmd-1` to `Cmd-9` | make frame N of the room on screen active (swap, or promote from off canvas) |
| `Cmd-J` | jump to the next session that needs you, in either room; a frame in the hidden room brings its room forward |
| `Cmd-Shift-J` | swap back to the frame active before the jump |
| `Cmd-T` | new frame running the login shell in a folder picked from the New Frame list, in the room on screen (6.2) |
| `Cmd-Shift-T` | new Claude Code frame in a folder picked from the New Frame list, in the room on screen (6.2) |
| `Cmd-N` | new worktree and a frame in it |
| `Cmd-Shift-N` | new folder holding the active frame, or the selected rows |
| `Cmd-W` | close the active frame |
| `Cmd-D` | pin or unpin the active frame's worktree |
| `Cmd-Shift-L` | switch rooms, Work to Personal and back (11.13) |
| `Cmd-Option-1`, `Cmd-Option-2` | show Work, show Personal; a build with more rooms gives each the next number, up to `Cmd-Option-9` (11.13) |
| `Cmd-S` | hide the sidebar, or show it again (11.7) |
| `Cmd-L` | focus the sidebar |
| `Cmd-Shift-P` | command palette |
| `Cmd-F` | find in the active frame |
| `Cmd-K` | clear the active frame's scrollback |
| `Cmd-C`, `Cmd-V` | copy, paste |
| `Cmd-+`, `Cmd--`, `Cmd-0` | font size up, down, reset; the cap updates |
| `Cmd-,` | settings |
| `Cmd-Q` | ask first (11.10), then quit; every session in both rooms keeps running |

Shortcuts act on key down. Every shortcut acts on the room on screen, and Cmd-J and the room keys alone reach across rooms. The sidebar's own keys are in 11.3. Cmd-S is a command in the registry like the rest: the View menu lists it as Hide Sidebar or Show Sidebar, whichever it will do next, and the palette lists it the same way. Switch Room works with the sidebar hidden, since the canvas changes with the room, and so do the room keys. Each room key is a command titled with its room's name, as the owner has named it, in the View menu after the sidebar's commands and in the palette, and it puts an open rename away as Switch Room does. The View menu holds no appearance choice: the room sets the palette (11.13). Rename Frame (11.1) is in the palette and the frame row's menu and has no shortcut. The palette lists "Show Usage" (11.14), "Quit and End Every Session" and "Connect Frame to Remote Control"; the second sends `/remote-control <repo>/<worktree> frame N` to a Claude session that is idle or done, and waits otherwise.

## 15. Tokens

### 15.1 Color

pli has two palettes, Graphite and Day. Palettes are registered values, each with its darkness, its opposite, its tokens, its terminal colors, its depth and its scrims, so a build may register another for a room of its own; one registered as unlisted, as a test's is, stays out of every list of palettes. It follows the system appearance by default, and a setting pins Graphite or Day (provisional). Every color is a semantic token with one value per palette.

| Token | Graphite | Day | Use |
|---|---|---|---|
| `bg` | `#131211` | `#ECE6DE` | the window's ground, under the dot grid |
| `grid` | `#2B2926` | `#D2CABF` | the dots |
| `surface` | `#1A1917` | `#F6F1EA` | the sidebar card and the frame cards, and the terminal's default background, which the card's fill supplies |
| `surfaceRaised` | `#25231F` | `#E8E1D7` | the active sidebar row, the room switch's current segment, the count pill, Graphite's overlay card |
| `surfaceLifted` | `#22201D` | `#FCF9F5` | a frame lifted by a folder hover, Day's overlay card |
| `rowHover` | `#1F1E1B` | `#EFE9E0` | the band under a hovered sidebar row that is not active, about halfway from `surface` to `surfaceRaised` |
| `hairline` | `#2C2A26` | `#DDD5CA` | the 1 pt inside edge of every card, the room switch's outline |
| `hairlineActive` | `#3D3A35` | `#C9BFB2` | the edge of the active frame and of lifted frames |
| `text` | `#ECE7E0` | `#38342F` | primary text, the terminal's default foreground |
| `textDim` | `#A7A198` | `#59554D` | secondary text and any text on `surfaceRaised` |
| `textFaint` | `#8C867F` | `#746D65` | labels, second lines, off-canvas names, numbers; never on `surfaceRaised` or `rowHover` |
| `accent` | `#D4BC82` | `#C4623B` | the active frame's top edge |
| `accentText` | `#D4BC82` | `#87400B` | the active frame's number in the sidebar |
| `diffAdd` | `#8EAE8A` | `#446F41` | added lines |
| `diffDel` | `#CF8F82` | `#9F4D39` | removed lines |
| `limit` | `#CF8576` | `#682418` | the printed last fifth of a usage gauge's scale, and its reading once its limit runs ahead of the week or is spent (11.12) |

The accent means one thing, the active frame, and it never animates. The owner turned down the orange edge in Graphite and kept it in Day. Graphite takes brass, `#D4BC82`, oklch(0.802 0.080 88.0) (the owner's call, K13), because under the owner's Trunk theme every other hue already has a job inside a frame: blue for permission (`#779BF2`) and plan mode (`#0F93BC`), green for success and added lines, red for errors and removed lines, amber for accept-edits. Brass clears the accent study's bars: the edge at 9.47 to 1 on `surface`, the number at 8.45 to 1 on `surfaceRaised`, and at least 10.2 CIEDE2000 from Claude Code's two oranges, `diffDel` and the three text greys under normal vision, deuteranopia and protanopia. In Day the edge `#C4623B` reads 3.62 to 1 on `surface`, over the 3 to 1 a graphic needs, but only 3.14 to 1 as 11 pt text on `surfaceRaised`, the active row's fill. So Day's number takes `#87400B` (the owner's call, K13), a deeper orange ink, at 5.85 to 1 on `surfaceRaised`.

Every text token clears the 4.5 to 1 that text needs on every ground it sits on. Text on `surfaceRaised`, which fills the active row, the room switch's current segment and the count pill, takes `textDim` or stronger, so `textFaint` never sits there and the active row's second line takes `textDim`. A hovered row's `rowHover` band takes the same rule. Day's `textFaint` reads 4.54 to 1 on `surface` and 4.23 on `rowHover`, and no band dark enough to see keeps it over 4.5, so a hovered row sets its faint text in `textDim`, which reads 6.15 on Day's band and 6.50 on Graphite's. The values the owner kept on the canvas left five tokens under the floor, so each moved the smallest step in OKLCH lightness that clears it, at its own hue and chroma: Graphite's `textFaint` from `#78736C`, and Day's `textFaint` from `#9C958C`, `textDim` from `#6E6961`, `diffAdd` from `#4E7A4B` and `diffDel` from `#A6533F`. The owner kept the moved values. Day's `textDim` moved a step further, so its three text greys keep visible tiers, at OKLCH L 0.327, 0.451 and 0.539. On `surface`, `text` reads 14.28 to 1 in Graphite and 10.99 to 1 in Day, `textDim` 6.86 and 6.60, and `textFaint` 4.88 and 4.54, where the canvas values read 3.74 and 2.64. Three pairs sit at the floor with almost no margin: Day's `diffAdd` and `diffDel` on `surfaceRaised`, both 4.50 to 1, and Graphite's `textFaint` on `surfaceLifted`, at 4.51. The suite checks every pair (16.1).

`limit` is the terminal's bright red in each palette, so a warning reads in the hue programs already use for one. It reads 6.08 to 1 on Graphite's `surface` and 10.08 on Day's, and it stays off the accent's job: it marks a gauge, never a frame.

Graphite's ground is near black and never pure black. Every neutral in both palettes carries a slight warm tint, at OKLCH chroma 0.021 or less. No glows, gradients, blur or glass; shadows carry depth (15.4).

Each palette carries its own terminal colors (provisional), and the helper's terminal and the app's mirrors take the palette of the current appearance. The table gives ANSI 0 to 15, the selection fill and the cursor. Entries 16 to 255 keep the xterm cube, on the steps 0, 95, 135, 175, 215 and 255, and the grey ramp from `#080808` to `#EEEEEE` in steps of 10, the 240 values libghostty-vt draws by default.

| Index | Graphite | Day |
|---|---|---|
| 0 black | `#0C0B09` | `#E8E1D7` |
| 1 red | `#BB7365` | `#7A3528` |
| 2 green | `#8FB593` | `#497850` |
| 3 yellow | `#AB7A07` | `#8A6419` |
| 4 blue | `#7EA6CF` | `#416F9E` |
| 5 magenta | `#C28FB0` | `#8E567C` |
| 6 cyan | `#65AFB7` | `#29777E` |
| 7 white | `#D5D0C8` | `#4B4741` |
| 8 bright black | `#78736C` | `#807B73` |
| 9 bright red | `#CF8576` | `#682418` |
| 10 bright green | `#A1C8A6` | `#386640` |
| 11 bright yellow | `#CD7D09` | `#755411` |
| 12 bright blue | `#90B8E3` | `#305E8B` |
| 13 bright magenta | `#D6A2C3` | `#7C456B` |
| 14 bright cyan | `#78C3CA` | `#10656D` |
| 15 bright white | `#ECE7E0` | `#38342F` |
| selection | `#383530` | `#D4CDC2` |
| cursor | `text`, glyph in `surface` | `text`, glyph in `surface` |

Every chromatic color reads 4.5 to 1 or more on its palette's `surface`, the lowest Graphite's yellow at 4.62 and Day's green at 4.57. Bright black, the grey programs use for secondary text, reads 3.74 to 1 in both, over a bar of 3 to 1. ANSI red and yellow, in both forms, keep at least ΔE 2000 20 from that palette's accent, so no terminal color reads as the accent. Brass sits where a terminal yellow usually lives, so Graphite's yellow is a deep ochre and its bright yellow an amber. A selection keeps each cell's text color, and `text` reads 9.93 and 7.83 to 1 on the fill, which carries the warm tint that version 0.2's `#3A3A3A` lacked. The cursor is a block in `text` with the glyph under it in `surface`, so the accent keeps its one job, and OSC 10, 11 and 12 answer `text`, `surface` and `text` (8.6).

Day turns the grey ladder over: 0 sits near the ground, and 7 and 15 near `text`, so programs written for dark terminals keep reading on paper. Claude Code's light-ansi theme assumes the other order, and dark-ansi lays ANSI 7 over ANSI 1 and 2 in its diffs, so neither ANSI theme follows pli into Day. Its Auto theme does, through the handshake in 8.6, and the owner took it. Claude Code paints its own colors inside every frame. Trunk, the custom theme Auto replaces, lays ANSI 10 and 9 behind changed words in a diff, where the code's Monokai text reads 1.74 and 2.71 to 1, and no terminal color can fix that: one that reads 4.5 to 1 on Graphite's `surface` holds Monokai's near-white text at 3.66 to 1 at most. Auto fills changed words with Claude's own colors, so those fills go with Trunk. The owner chooses Claude's theme; pli never writes Claude's settings.

### 15.2 Type

| Role | Face | Color |
|---|---|---|
| The terminal grid | SF Mono 13 pt | `text` until the program sets its own |
| Label strip name | SF Mono 11 pt | `textDim` |
| Frame number, in the label strip and the sidebar | SF Mono 11 pt | `textFaint`; `accentText` for the active frame in the sidebar |
| Sidebar frame and folder names | SF Pro 13 pt | `text`; `textFaint` for a frame off canvas |
| A sidebar row's second line, "repo · state" | SF Mono 11 pt | `textFaint`; `textDim` on the active row |
| A section label, in settings and the usage card | SF Pro 11 pt, 2 percent tracking | `textFaint` |
| A usage gauge's label, in capitals | SF Pro Medium 8.5 pt, 10 percent tracking | `textFaint`; `textDim` under the pointer |
| A usage gauge's reading | SF Mono Medium 14 pt | `text`; `limit` once it warns |
| The room switch | SF Pro 13 pt | bright for the current segment, dim for the other |
| A folder's count | SF Mono 11 pt | `textDim` |
| Menus and settings body | SF Pro 13 pt, 11 pt | `text`, `textDim` for secondary text |
| Empty states, settings titles, the palette header | New York 20 pt | `text` |
| The writing | New York 20 pt on a 31 pt line | `textDim` |
| A first heading | New York 31 pt on a 62 pt line | `text` |
| Second and third headings | New York 20 pt, with 62 and 31 pt above | `text` |
| Gutter labels | SF Mono 11 pt | `textFaint` |
| Code on the page | SF Mono 13 pt on a `surfaceRaised` plate with a 6 pt radius | `textDim` |
| Faint and done lines, and the marks of a mark | the writing's face | `textFaint` |

SF Mono carries the grid, numbers, the label strip's names, a row's second line, branches, paths and counts. Two sizes per family at most. Brightness carries hierarchy, never weight. pli declares itself a system-native interface, which is why system faces carry its display role.

### 15.3 Space

The window inset and every gap are 10 pt. Every card has a 12 pt radius with continuous corners. Each frame keeps 20 pt of padding on the left, right and bottom, below a 48 pt label strip whose midline sits 24 pt below the frame's top edge. The sidebar card keeps 16 pt of inner padding. Frame rows are 46 pt tall on a 48 pt pitch, and folder rows are 34 pt with their frames indented 14 pt. The room switch is 30 pt tall with an 8 pt radius, and its current segment is 24 pt with a 6 pt radius. The active row's fill and a hovered folder's band take an 8 pt radius, and the active row's fill sits 8 pt in from the card's sides. Inside the sidebar card, the room switch sits at the card's padding, and the list starts 16 pt below the switch. A folder's members start 4 pt below its row, the next folder starts 8 pt below the last member, and the loose frames start 14 pt below the last folder. A frame row's two lines center 15 pt and 32 pt below the row's top. The rename field is 22 pt tall and its text sits 2 pt inside its edge, so its edge starts 2 pt before the name it covers. A mark sits 7 pt before its name, a folder's count pill 9 pt after its name, and the focus ring is 1.5 pt (provisional, measured from the round 5 render). A hidden sidebar rests 12 pt past the window's left edge, which clears its rest shadow. The hidden room's mark sits 8 pt from its segment's right edge, where a folder row's mark sits from its row's. The dot grid is 1.5 pt dots on a 16 pt pitch. Icons are Lucide at 12 pt, template images, with no arrow, chevron or move glyphs.

### 15.4 Depth

The owner struck the brief's no-shadow lock: subtle, physically convincing shadows are allowed. Glows, gradients and glass stay out, and blur stays out except for the settings scrim (11.5). Depth has three levels, rest, lifted and overlay, lit by one light straight overhead. Rest and lifted each take a tight contact layer and a soft key layer, and the overlay adds a third layer. The values are the depth research's tuned set (`depth-systems.md` in the effort folder) and are provisional. The set keeps the character of the canvas round's first pass, which the owner liked, and fixes three faults the research measured in it: its ambient layer shaded the 10 pt gaps at rest, its Day shadow was redder than the ground, and its spreads were negative.

| Level | Graphite | Day |
|---|---|---|
| rest, every card | 0 1 2 0 black 0.40; 0 3 6 0 black 0.30 | 0 1 2 0 `#38342F` 0.10; 0 3 6 0 `#38342F` 0.06 |
| lifted, a hovered folder's frames | 0 2 4 0 black 0.36; 0 5 10 0 black 0.45 | 0 2 4 0 `#38342F` 0.08; 0 5 10 0 `#38342F` 0.10 |
| overlay, the palette and any popover | 0 2 4 0 black 0.36; 0 8 16 0 black 0.40; 0 16 32 0 black 0.50 | 0 2 4 0 `#38342F` 0.08; 0 8 16 0 `#38342F` 0.08; 0 16 32 0 `#38342F` 0.10 |

Each layer reads offset x, offset y, blur and spread in points, then color and alpha, as in CSS and Figma. Every layer falls straight down: x is 0, and y is half the blur. Graphite casts black. Day casts its own ink, `#38342F`, the Day `text` token, so its shadow keeps the ground's warm hue and is never black.

- A 1 pt highlight sits inside every card's top edge, with no blur: white at 4 percent in Graphite and 55 percent in Day, as in the first pass. Light appears only inside a card, so nothing reads as a glow.
- At rest a shadow stays inside half the gap, so resting frames never shade each other. A lifted frame may shade its neighbors, so lifted frames stack above the rest.
- Elevation marks height, never state. The active frame rests like the others, and its accent edge carries active.
- An inactive frame fades its content, not its card. A scrim in the card's tone lies over the content at 0.48 in Graphite and 0.30 in Day, and at 0.15 while the frame is lifted. The owner kept these two scrims: at half strength in both palettes, faded Day text read under 3 to 1, and these keep faded `text` at 4.72 and 4.57 to 1, so the palettes fade to the same legibility. The card and its shadow stay whole.
- The overlay's card fills with `surfaceRaised` in Graphite and `surfaceLifted` in Day (provisional).

The build follows the depth notes' measurements on an M5 Pro:

- Every shadow comes from an explicit shape: a `shadowPath` with the card's 12 pt radius, or a baked nine-slice image where a frame resizes. pli never takes a shadow from layer alpha, so it never uses `NSView.shadow` or a layer shadow without a path. An alpha shadow cost 2 to 3 times a redraw.
- In Core Animation, `shadowRadius` is half the blur.
- Rest and lifted shadows are fixed layers that crossfade by opacity, and a lift never changes their shape. A nine-slice image follows its frame's bounds and position on the frame's own spring, with the same additive retargeting as the rest of the move (12.2).
- pli never rasterizes a frame, a shadow layer or the sidebar card. Rasterizing doubled the lift's cost and held 65 MB.
- The terminal's default background draws clear, so the card's fill carries the tone (8.2). The terminal surface sits at least 4 pt inside the card edge, so it needs no rounded clip.
- Shadow properties go on a view's backing layer only after the view joins its superview, because AppKit resets ones set earlier.

## 16. Verification

### 16.1 Tests

`swift test` runs the suite. It covers the layout engine's golden tables and its properties (frames tile the canvas, never overlap, keep the gap, and survive any input), the protocol codec round trip and fuzzing, the state reducer over recorded OSC 7501 streams, the git parsers on fixture output and on temporary repositories, the removal safety check, the fuzzy scorer against fzy's own cases, the design constants against their contrast floors and this page's tables, a helper integration test that spawns a helper on `/bin/sh`, sends input, kills the client, and re-attaches to the same session, and the shell frame tests: every route that opens a frame starts a shell, Cmd-Shift-T starts Claude Code, the account's login shell starts as a login shell in the worktree, a scripted OSC 7501 program started from a shell frame moves the frame's mark, Claude records survive a load and save unchanged, and a shell frame after a simulated reboot starts a fresh shell in its worktree. The rooms tests hold each room to its own canvas, list and folders, keep the hidden room's helpers running across a switch, carry a session that needs the owner to the hidden room's segment, bring a hidden frame's room forward when Cmd-J or a click reaches it, keep both rooms and the room on screen across a relaunch, and launch each room on its own login. An end-to-end test reads the palette and the login through the real helper in both rooms, and the command line's tests hold `pli open` to an absolute folder or a refusal.

### 16.2 Captures

`PliCapture` renders scenes offscreen to PNG at both geometries and in both palettes: one to four frames, four, seven and ten frames with miniatures, a folder hover that holds a named frame, the Personal room, the Work room and Personal with a Work session waiting, in the sidebar and in the window in each room's own palette on both displays (`sidebar-states`, 11.13), the third frame active with its row where it was, a hovered frame row, a folder hover with its frames lifted, a collapsed folder with its mark, every mark, the palette, settings in each palette, the empty canvas, a swap as a strip of stills sampled from the spring, the launch splash at 1.0, 2.2, 2.5, 2.8, 3.2 and 3.6 s and once under Reduce Motion, and five frames in a window that holds one beside the same five at both full sizes (`canvas-refill`, 6.3), four and ten frames with the sidebar shown and hidden on both displays (`sidebar-states`, 11.7 and 11.8), a shell frame idle on the canvas beside two Claude Code frames (`shell-frames`, 6.2), the wordmark's plate in each palette, the sidebar alone and the window, at rest and hovered, on both displays (`wordmark-plate`, 11.4), and renaming a frame: the list with the editor open over the third frame's name and after the rename with one name too long for its row, the window the same two ways on both displays, and the third and fourth frames' label strips cropped before and after, each in both palettes (`frame-rename`, 11.1), and the spiral past the text frames: four, seven and ten frames in both palettes on both displays with the sidebar shown and hidden, and a miniature swapped into slot 0 as a strip of stills (`spiral-cascade`, 5 and 8.5). A shadow-only layer draws nothing under `layer.render(in:)`, so captures render through `CARenderer` (`depth-motion.md` in the effort folder). The settings scenes put the card and its scrim over a canvas scene through the same renderer, which draws the scrim's backdrop blur. The quit confirmation is captured over the three-frame canvas in each palette on both displays, with focus on Quit and with focus on Cancel, and as a crop of the card alone (`quit-confirm`, 11.10). The usage gauges are captured over the frames list in each palette at rest, ahead, spent, with no reading and waiting, on synthetic readings at a fixed time (`usage-gauges`, 11.12). The usage card is captured over the three-frame canvas on both displays: each tab in Personal's Graphite and Work's Day, a reading running ahead, a refused reading, a login with no stats and Done focused, on synthetic readings and stats at the same fixed time (`usage-card`, 11.14). Captures run on synthetic sessions only. They never show a live session or a core-app worktree's output.

### 16.3 Budget

Measured on the 14-inch, release build, `pli --smoke` with synthetic `/bin/sh` sessions in a 1800 x 1131 window that is never shown, so the compositor's own work is not in these numbers. Footprints and wakeups come from `proc_pid_rusage` (`ri_phys_footprint`, `ri_interrupt_wkups`, `ri_pkg_idle_wkups`), and every run is a fresh process. The smoke run's PNG captures are on unless a row says otherwise. A scratch change to the smoke run, not in the tree, adds the wakeup counters, types `seq 10000` into each session on request, makes swaps through `SessionManager.activate(number:)` 450 ms apart, and times the main thread's run loop turns with a run loop observer from the wake to the next sleep. The numbers are from 7826245, except the footprint row and the mirror scrollback row, which were measured at 46a9752, the commit that added the mirror's compression, with the same binary and harness plus a `turns` mode that records the main thread's turns from the start of the rest, and recorded in the footprint row at 08cd627. Rows that two rounds measured keep the later round's numbers.

| Item | Budget | Measured | Result |
|---|---|---|---|
| 0% CPU at idle | Every frame visible: under 0.1 percent for the app and each helper; no repeating timer in a profile | 4 sessions, 60 s, 3 runs: app 1.8 to 2.3 ms of CPU (0.003 to 0.004 percent), each helper 0.2 to 0.4 ms. Wakeups over the same 60 s: app 26, 26 and 27, each helper 1; `ri_pkg_idle_wkups` read 0 everywhere. No frame was presented during the rest in any run, and the display link was paused with no refresh due. Time Profiler on the app for 15 s at rest took no sample at all. System Trace for 20 s at rest shows two libdispatch worker threads that wake together every 3.0 s and run for under 100 microseconds, with no repeating timer of pli's in the tree. A bare AppKit program with a window that is never shown made 4 wakeups in 30 s, and one that also holds a Metal device and a command queue made 12, against about 13 in 30 s for pli, so the 3 s beat comes with the Metal device and not from pli's code | pass on CPU time; wakeups about 0.43 per second, the same as a process that only holds a Metal device |
| Ten sessions cost about three | Footprint at rest and CPU over 60 s within noise of each other, the display link off, and the peak since launch reported beside them | `--sessions 3` and `--sessions 10`, 60 s rest, 3 runs each. Three sessions: app 49.2 to 49.3 MB, 1.8 to 1.9 ms of CPU, 24 wakeups, peak since launch 229.1 MB. Ten sessions: app 49.6 to 49.7 MB, 2.2 to 2.4 ms, 28 wakeups, peak 308.9 to 338.7 MB. Each helper 2.7 to 2.9 MB and 1 wakeup. No frame presented and the display link off in all 6 runs | pass; the peak grows with the sessions opened in turn and is reported |
| Under 150 MB with four and with ten sessions | Under 150 MB with four sessions, three on canvas, after 10,000 lines each, measured 5 s after the last draw; the peak while one frame streams is reported beside it. A research harness measured 77.9 MB on the 14-inch and 62.6 MB on the external at rest, and a 191.6 MB streaming peak on an all-GPU path. The row also holds at ten sessions since 08cd627 | `phys_footprint` read as `ri_phys_footprint` from `proc_pid_rusage`, the app plus every helper, programs inside sessions excluded, after 10,000 lines in each (`seq 10000`), 5 s after the last draw (4 s at ten sessions), `--sessions 4` and `--sessions 10`. Four sessions, 5 runs: app 64.1 to 68.6 MB plus 13.8 to 14.0 MB of helpers, 78.0 to 82.4 MB. After the same flood and 10 swaps among the four (`PLI_SCR=flood,swap`), 3 runs: app 67.0 to 71.8 MB, 81.1 to 85.9 MB with helpers. Ten sessions after the same flood and swaps, 3 runs: app 69.4 to 80.3 MB plus 36.4 to 37.4 MB of helpers, 106.7 to 117.4 MB. The mirrors' history was the app's growth with sessions, about 7 MB each after 10,000 lines, and it was never compressed. Before each mirror compressed its own (6.3), the same runs read 105.1 to 110.1 MB at four sessions (5 runs), 112.9 to 117.4 MB after the swaps (3 runs) and 196.1 to 203.8 MB at ten (3 runs), so the 150 MB budget held for four sessions and not for ten. The app now reads about 5 MB more at ten sessions than at four. Peak of the app since launch is reported and not bounded, and compression does not change it: 208.5 to 229.5 MB at four sessions and 291.2 to 323.7 MB at ten, before and after | pass at both counts, 32 MB under at ten sessions in the worst run |
| No dropped display frames in a swap | No hitch over one refresh at 120 Hz | 4 sessions on canvas, 10 swaps 450 ms apart cycling frames 1 to 4, main thread run loop turns from wake to sleep, `activate(number:)`. Swaps alone, 6 runs (60 swaps): about 758 turns per run, longest turn 3.09 to 3.16 ms, none over 4 ms, none over 8.33 ms, 3 to 7 turns over 2.9 ms. After `seq 10000` in each session, 6 runs: longest 3.20 to 3.60 ms, none over 4 ms, none over 8.33 ms. With ten sessions on canvas after the flood, 3 runs: longest 3.16 to 3.29 ms, none over 4 ms. These are the margins after the surface is prepared during the move and the refresh waits once. The window is never shown, so the compositor's work is not in them, and `xctrace` Animation Hitches was not run | pass, with 4.7 ms of margin at the worst |
| Draw on damage only | No presented frame over 60 s idle | Frames presented between the start and the end of the rest, counted in the smoke run: 0 in 60 s for each of 9 runs (4, 3 and 10 sessions, 3 runs each), 0 in 20 s for each of 3 runs with settings open, and 0 in the 4 s rests of 10 runs after `seq 10000`. The display link was paused and no refresh was due at the end of every run | pass |
| Shadows add no offscreen passes | No card or shadow layer renders offscreen, at rest or in a move | `CardLayerTests`, `ShadowSliceTests` and `LeafCardTests` pass (43 tests), which read the `shadowPath` of the shadow layers and that none rasterizes. Instruments was not run | pass by test |
| Launch | No timer runs per frame and no animation runs once the splash is gone; the splash adds nothing to the footprint 5 s after it and nothing to idle CPU; the time to keys is reported, with the 4.0 s of the splash counted in it | Not measured. The full launch with the splash cannot be measured from an agent session, because the app is not the active app there, and the launch smoke mode reports that as a failure by design: it ends with "the main window was not key when the splash ended". `--launch` was run once, on the owner's screen, and not again. Launch to first prompt, below, is the number taken in its place | not measured |
| Scrollback | 10 MiB per session, set in bytes; the helper compresses its history once, 2 s after output stops, through a one-shot `kevent` timeout that exists only while compression is pending (11.3 MB down to 3.3 MB per helper); each mirror in the app does the same after the same delay, one bounded step per main-thread turn (6.3) | Helper footprint after 10,000 lines: 3.2 to 3.5 MB each (13.4 to 13.6 MB for four, 10 runs). After `seq 1000000` it is 3.8 to 4.0 MB each, and after 30 MB of base64 text 7.1 to 7.2 MB each, 2 runs | pass for the helper |
| Mirror scrollback | The rule in 6.3: a mirror compresses its own history 2 s after output stops, as the helper does, one bounded step per main-thread turn. No number is set | The scratch smoke change, 4 sessions, `PLI_SCR=flood` types `seq 10000` into each, 5 s rest, app footprint at the end of the rest, release build. Before, 5 runs: 87.0 to 95.3 MB. After, 5 runs: 60.2 to 68.5 MB. With `PLI_CMD="head -c 30000000 /dev/urandom \| base64"`, 3 runs each: 104.4 to 109.0 MB before, 82.2 to 83.3 MB after. The same after 10 swaps among the four (`flood,swap`, 3 runs each): 99.7 to 110.7 MB before, 66.8 to 72.1 MB after, so a swap's resize does not bring the history back. App CPU over the rest rose from 0.8 to 0.9 ms to 7.1 to 7.5 ms for `seq 10000`, and from 0.9 to 1.0 ms to 56.4 to 57.8 ms for the base64 text, which is the one compression. Longest main-thread run loop turn from the start of the rest, `flood,turns`, 3 runs each: 0.54 to 0.58 ms for `seq 10000` and 3.29 to 3.41 ms for base64, none over 4 ms. Swaps among the four after `seq 10000` (4 runs before, 6 after): longest turn 3.17 to 3.27 ms before, 4.14 to 4.63 ms after, one turn over 4 ms in each of the 6 runs, none over 8.33 ms. The swap window overlaps the compression, and which turn takes the extra 1 ms was not isolated | pass |
| Settings open and still | None set; the row reads the open against one refresh at 120 Hz, 8.33 ms, and the CPU and wakeups at rest after it | The main-thread time of `SettingsPresenter.open()`, 4 sessions, captures on, 12 runs: 2.5 to 2.9 ms, none over one refresh. Open and still for 20 s, 3 runs: 21.4 to 22.6 ms of CPU, app footprint 52.7 to 56.8 MB, 13 or 14 wakeups, 0 frames presented, display link paused with no refresh due. The same open held for 5 s and for 60 s took 21.6 and 21.7 ms, so the CPU is the card's one opening animation and not a rate | pass |
| Quit confirmation open and still | None set; the row reads the open against one refresh at 120 Hz, 8.33 ms, the CPU at rest after it, and what the card leaves in the tree | The main-thread time of `QuitPresenter.open()` with the fonts made, in a 1800 x 1131 host, 4 fresh processes: the first open 3.8 to 4.1 ms, later opens 0.4 to 0.9 ms, none over one refresh. The real app, `pli --smoke <folder> --launch --quit-confirm --sessions 2`, release build, assembled as a bundle and started through LaunchServices so the system lets it activate, with Cmd-Q posted as a key event through the menu: the card showed 18.1 to 19.6 ms after the event was posted, which counts the event loop, the menu and AppKit's terminate. CPU of the app over the rest after Cmd-Q: 15.7 to 16.2 ms over 5 s in 3 runs, 35.8 ms over 20 s and 38.7 ms over 40 s. The same runs with no card: 2.1 to 2.4 ms over 5 s in 3 runs, 21.1 ms over 20 s and 26.7 ms over 40 s. The gap is 12.0 to 14.7 ms at every length, so the card costs its opening once and nothing runs while it shows. While it showed the window held 216 layers, none animating, one with a filter (the scrim) and none rasterized, and the display link was paused with no refresh due. Escape posted as a key event closed the card 8.3 to 8.8 ms later, leaving 182 layers, none animating, none filtered, none rasterized, with the keys back in a leaf view. A second Cmd-Q and Return each ended pli. | pass |
| A screen of new glyphs | None set; the row reads the longest main-thread turn against one refresh at 120 Hz, 8.33 ms | The scratch smoke change, 1 session after settle, types `perl -CS -e 'print chr($_),q( ) for 0x4e00..0x4e00+N; print qq(\n)'`, and times the main thread's run loop turns for 3 s. 3 runs for each N, the same release binary with the allowance of 32 and with it raised to 1,000,000, which is the tree before the change: longest turn at N=500 6.0 to 6.8 ms against 24.9 to 25.4 ms, at N=1,000 6.3 to 8.0 ms against 39.5 to 45.6 ms, at N=2,000 5.8 to 6.8 ms against 71.8 to 75.5 ms. Turns over one 120 Hz refresh: 0 in 9 runs against 1 in each of 9. A screen of 500 new glyphs completes in 16 refreshes. A first turn also carries about 4 ms that does not follow the glyphs, which an allowance of 25 shows (5.0 to 7.5 ms in 8 runs of two bursts), so an allowance of 40 reached 7.8 ms and one of 100 reached 8.2 to 12.1 ms in the same two-burst runs, and the cause of that 4 ms is not isolated | pass, by 0.4 ms at the worst |
| First swap after a flood | No hitch over one refresh at 120 Hz, as in the swap row above | The scratch smoke change, 4 sessions, `seq 10000` in each, 3 s wait, then 10 swaps 450 ms apart, main thread run loop turns, release build, the same binary with the preparation switched off and on. Longest turn: 6.2 to 8.0 ms without it in 10 runs, 3.1 to 5.7 ms with it in 19. Timing inside the turns found two of them at about 408 and 424 ms after the first swap: the relayout that ends the move, 5.6 to 5.7 ms, of which `manager.setSize` took 1.7 and 2.3 ms for the two resized leaves (it resizes the mirror and sends the grid) and `driver.show` 0.5 and 0.7 ms (releasing and resizing the surfaces), and the first redraw, 6.0 to 7.5 ms, of which `waitUntilScheduled` took 4.8 to 5.8 ms on the first surface at a new size, 1776 x 2077 pixels, and 0.6 ms on the second, 1056 x 1240. Later swaps in the run made the same surfaces fresh and waited 1.1 to 1.8 ms and 0.3 to 0.6 ms, so the first wait is a cost of the first use of a surface that size, and its cause below the wait is not isolated. With the surface prepared the wait is 0.7 to 0.8 ms and the redraw no longer appears among the turns over 2.9 ms. What remains is the relayout, 3.0 to 4.5 ms, almost all of it `manager.setSize`. Making the surface earlier adds nothing to the peak since launch, which is reported and not bounded: 211.5 to 229.5 MB with it, 215.0 to 235.9 MB without, 5 runs each | pass, with 2.6 ms of margin at the worst |
| Footprint after a size change | None set; reported | The scratch smoke change, 4 sessions, `seq 100000` in each, 6 s wait, then `canvas.setFrameSize` through 1500, 1800, 1300, 1800, 1500 and 1800 wide, each with `relayout()`, the app's footprint from `proc_pid_rusage` read at a fixed time after each `relayout()`, 3 runs of 6 resizes for each time. +300 ms: 167.2 to 185.3 MB in 18 of 18 reads. +800 ms: 167.2 to 183.6 MB in 18 of 18. +1,100 ms: 168.6 to 183.2 MB in 12 of 18 and 94.5 to 109.0 MB in the other 6. +1,300 ms: 94.1 to 119.0 MB in 18 of 18. +1,600 ms: 88.0 to 109.7 MB. +3,000 ms: 92.5 to 111.1 MB. So about 70 MB is held for 1.1 to 1.3 s after a size change and then goes with no action, and the settled readings do not grow over 6 resizes. `footprint` on the process, 2 runs, puts the 70 MB under "Owned physical footprint (unmapped) (graphics)": 77 MB at +500 ms, against 9 MB before the resize and 9 MB at +3 s, while the IOSurface rows fall from 19 MB to 16 MB, so these are surfaces pli has already released that something else still holds. Three attempts to shorten it changed nothing: marking the old presented surface volatile as the new frame lands (1 run: 166.1 to 178.3 MB at +1,100 ms), committing an empty command buffer on a queue of its own and waiting for it, and `CATransaction.flush()` (1 run each, read at +300 ms: 166.7 to 177.7 MB and 172.6 to 185.9 MB). Which holder it is was not found. A pool of surfaces by size would not take the old ones either, because the old image stays on screen until the new one lands, so no fix was made | reported, not bounded; the 5 s row is unaffected |
| Launch to first prompt | None set | From exec to the first frame with a prompt, 1 session, 16 runs: 217.2 to 298.0 ms, median 253.9 ms, of which 153.6 to 209.4 ms follows the smoke run's start. With `PLI_NO_SPLASH` set, 4 runs: 237.5 to 277.7 ms from exec. `--launch` could not be measured: its run reports that the main window was not key when the splash ended, and it puts the window on the owner's screen, so it was run once and not again. The earlier 193.5 to 210.5 ms was read at another tip and on another day, and the difference is not isolated | reported, no budget set |
| Miniatures cost no more than name rows did | Footprint at rest and CPU at ten sessions against three, within noise, the display link off, the peak since launch reported, and the held images bounded by the four-surface cap if they cost more than the budget allows | Release build assembled in `build.noindex`, `pli --smoke` with synthetic `/bin/sh` sessions, the harness opening each session once the last shows its prompt. Three sessions, 60 s rest, 3 runs: app 29.7 to 30.0 MB, 1.9 to 3.0 ms of CPU, peak since launch 135.0 to 137.4 MB. Ten sessions with every miniature keeping its image (`pictureLimit` 10), 60 s rest, 3 runs: app 56.8 to 57.9 MB, 2.8 to 3.4 ms, peak 148.8 to 154.2 MB. With the limit at 4 (a scratch environment override, not in the tree), 30 s rest, 3 runs: 45.6 MB in each, 2.0 to 2.5 ms, peak 142.1 to 142.2 MB. With the limit at 0, which holds no image and is what a name row cost: 30.5 to 30.6 MB, 2.4 to 3.1 ms, peak 137.1 to 137.2 MB, the same as three sessions. A held image is one surface at its frame's last text size, about 6.7 MB each here, and a displayed surface cannot be marked volatile, so the footprint grows by 6.7 MB for each miniature that shows its image. CPU over the rest is within noise at every limit, and in all 12 runs the display link was off with no refresh due, since a miniature owns no timer and no draw. The app plus helpers at ten sessions after 10,000 lines was 106.7 to 117.4 MB before this change, so adding 15 MB or 27 MB gives about 132 MB or 144 MB at most, against the budget of 150 MB. That sum was not measured after a flood. The limit is 4, so ten sessions cost 15 MB more than three at rest and a miniature past the four nearest slot 0 shows its card's ground. The harness's sessions were each text frames in turn, so the images were as large as their frames' text sizes, 6.7 MB on average and larger for slot 0's. The compositor's work to scale the images is not in these numbers, since the window is never shown | pass at four images; at ten the rest footprint is 27 MB over three sessions, reported |
| Bumped frames return | Every session the owner wants on canvas is on canvas when the canvas has room, and a cap that falls and recovers never rewrites the saved canvas | `pli --smoke <folder> --sessions 5 --squeeze`, release build, 4 runs: the window narrows to 700 x 900 and 1 of 5 sessions stays on canvas, the saved canvas read at that moment holds 5 of 5, and after the window returns to 1800 x 1131 and settles 5 of 5 are on canvas, 0 off, each showing its prompt. The same run with the refill and the wanted canvas switched off fails at the narrow step: the saved canvas holds 1 of 5, so a full screen cap of ten had nothing to restore. At rest 5 s after the squeeze, 4 runs: app 59.4 to 64.5 MB, 1.1 to 1.4 ms of CPU, each helper 2.9 to 3.2 MB, display link off and no refresh due | pass |
| Both rooms in use | Under 150 MB, the app plus every helper, with ten sessions split across the two rooms, and the room switch inside one display frame on both displays (8.33 ms at 120 Hz) | Release build, `pli --smoke <folder> --rooms --sessions 10 --rest 60`: synthetic `/bin/sh` sessions, five opened in each room, no network, 60 s rest, the owner's own pli running beside it. The switch, 12 round trips a run, main-thread time of `setRoom` there and back and of the first `refresh()` after a return, signposted as `switchAway`, `switchBack` and `firstDrawAfterReturn`. 14-inch layout, 2 runs: at rest the app 77.7 and 53.6 MB, with helpers 112.0 and 87.6 MB, 1.5 and 1.6 ms of CPU; to Work the first 3.3 to 4.7 ms, then a median of 0.7 to 0.9 ms and a longest of 1.6 to 2.1 ms; back to Personal a median of 1.5 to 1.8 ms and a longest of 2.0 to 2.2 ms. The Odyssey layout, 2560 x 1440 in this machine's 2x window, 1 run: the app 52.9 MB, with helpers 86.7 MB, 4.2 ms; to Work the first 8.7 ms, then a median of 1.4 ms and a longest of 5.2 ms; back a median of 2.7 ms and a longest of 3.8 ms. The display link stops at rest in every run. The first refresh after a return reads 0.0 ms, because the shown room's snapshots arrive on a later turn of the run loop, so that number measures nothing yet | pass: the heaviest run is 112.0 MB with helpers against 150, and every switch, the first included, lands inside one 120 Hz frame on both layouts; the first draw after a return stays open until the smoke run waits for its snapshots |

## 17. Persistence

One versioned file, `~/Library/Application Support/pli/state.json`, readable by its owner alone (0600, set after every write, since the folder may predate pli's 0700), written atomically on structural change after 500 ms of quiet: favorites, the room on screen (`room`, Personal when absent or unreadable), the canvas order of every room, the frames the owner parked in each, whether the sidebar is hidden (`sidebarHidden`, false when absent or unreadable), the folders with their frames, open state and room, each session's record, which holds the frame's name (11.1), its room (Personal when absent) and any field this build does not know, carried through every save as it was read, and each palette entry's recent use (13). The saved canvas lists every frame the owner wants on canvas, the bumped ones included, in the order they return, so what the screen has room for never rewrites it. The parked list names the frames that stay off. A file with no parked list, as every earlier one, parks nothing, so its live sessions all return. Each save drops a palette entry whose weight has fallen under 1/1,024, as a single use does after 100 days, and keeps at most the 512 heaviest. Recent use only orders ties, so a palette that would take the file past its 4 MiB cap is left out of that save instead of failing it. The file carries `format`, 2 since rooms were kept: a file without it was written through 0.5.1, so a room id other than Work's and Personal's reads as Personal, and a stamped file keeps such a room as it was written (11.13). User defaults hold only font size, the Option key (`optionKey`) and the app icon (`appIcon`), under `com.chasegobble.pli`. Nothing has shipped, so no migration exists: a file from before rooms reads as Personal, and its `sidebarView`, `repositories` and `searchFolder` keys go at the next save.

## 18. Distribution

MIT. `Resources/licenses` carries one notice for each outside piece the app ships, and the bundle carries the folder: Ghostty's MIT notice for libghostty-vt, the five libraries linked into it (Highway under BSD-3-Clause, simdutf, translate-c, uucode with the Unicode license, Wuffs), Zig's compiler_rt, Sparkle's notices, fzy's MIT notice for the ported scorer, and the splash photograph's credit under the Unsplash License. Nothing from Lucide or Chromium ships: the only drawn glyph is the owner's logo, and keys translate from Apple's own key codes. Local builds sign with the owner's personal Apple Development identity, which the build script looks up at build time and never writes into the repo, and install by atomic swap to `~/Applications/pli.app`. An ad hoc signature cannot hold a privacy grant, because its designated requirement is the build's own hash, so every rebuild would ask again for each protected folder and cut live helpers off from worktrees under `~/Desktop` until someone answers. pli never runs from `build/`, and a running helper's binary is never unlinked.

Releases follow Bedford's protocol (the owner's ask, 2026-12-05), signed with his own Developer ID, never a company team.

- **Version.** `CFBundleShortVersionString` in `Resources/Info.plist` is the version people read, and `CFBundleVersion` is a whole build number, one higher each release: 0.1.0 is build 1 and 0.2.0 build 2. Sparkle compares the feed's `sparkle:version`, the build number, with the running app's `CFBundleVersion`, so a build number written as a version such as "0.2.0" would read as older than 1 and no 0.1.0 install would update. A release commit titled "pli <version>" changes both and nothing else.
- **The release.** `scripts/release.sh` builds in a clone of the public repository, `Chase235/pli`, with nothing uncommitted, so a release is a commit anyone can read. It builds arm64 alone, drops the debug map (`strip -S`), whose entries name the build Mac's folders, stops before signing if any file in the app holds a word from the file `PLI_SCAN_TERMS` names, signs every piece inside out under the hardened runtime with the Developer ID Application identity (helper, command line tool, Dock tile plug-in, Sparkle's parts, then the app), puts it in a disk image with an Applications link, notarizes and staples it, and writes `dist/pli-<version>-arm64.dmg`, `dist/pli.dmg` and `dist/appcast.xml`. `dist/notes.md`, written first as `- ` lines, becomes the release notes and the notes in the update window. The owner publishes: a full GitHub release tagged `v<version>` on `Chase235/pli` carrying `pli.dmg` and `appcast.xml`. `--install` swaps the notarized app into `~/Applications/pli.app` as the build script does, and never replaces an app with no update feed, since that one was built on a Mac rather than released. The public copy comes from `scripts/public-copy.sh`, which leaves out what stays in the owner's repository, stops before writing if a private term would go out, and stages the copy only once it builds and passes its tests.
- **Updates.** Sparkle 2, linked into the app target alone, with its XPC services left out since pli is not sandboxed. Only a release build carries the feed, `https://github.com/Chase235/pli/releases/latest/download/appcast.xml`, and the EdDSA public key, so a build made on this Mac never checks and is never replaced by a released one. The key is the one Bedford signs with, kept by Sparkle's `generate_keys` in the login Keychain. A release build checks once a day, sends no system profile, shows Sparkle's own window and installs only when told to. The pli menu lists "Check for Updates…" under About pli in such a build alone. Install and Relaunch quits without the quit card (11.10), since the owner has answered already, and the sessions carry on in their helpers as through any quit.
- **Usage counts.** The owner's ask (2026-12-05): downloads and daily, weekly and monthly users, and nothing deeper (`docs/analytics-design.md`). Downloads come from GitHub's own count of `pli.dmg` on each release, which `scripts/downloads.sh` prints and which includes Sparkle's update downloads. A release build sends two events to the owner's PostHog project, "pli", on US Cloud: `installed` on its first launch on a Mac, and `active` the first time pli is used on a calendar day in the Mac's time zone. Each carries a random install id as the distinct id, `version`, `macos` (major.minor) and `$process_person_profile: false`, and nothing else. pli checks at launch, when it becomes the active app and when the Mac wakes, never on a timer, and nothing on the typing or drawing path checks. One JSON POST to `https://us.i.posthog.com/i/v0/e/` on an ephemeral session with no cookies or cache and a 15 s timeout, off the main thread. A count is marked sent only on a 2xx answer, and nothing is queued: a failure waits for the next check, and missed days are not sent later. The defaults keys are `usageID`, `usageInstalledSent`, `usageLastActiveDay` and `shareUsage`. Only a release build carries `PliUsageToken` in its Info.plist, and without it pli never sends, so tests, the smoke run and captures never count. Nothing from inside a terminal ever leaves the Mac: no text, input, path, folder, repository, branch, worktree or frame name, environment value, or account.
- **Moving to releases.** Done with 0.1.0: the installed copy is the Developer ID release, which Sparkle keeps current. A local `build-app.sh --install` puts back a build that no longer updates, and `release.sh --install` will not replace it until it is moved aside, since a build with no update feed was made on a Mac rather than released.
- **Open.** The feed and the download link need a public repository: `Chase235/pli` is private, and its commits carry the owner's personal email.

## 19. Open for the owner

1. The rendering call in 2.1, and the hybrid CPU and GPU drawing in 8.2 that follows from it.
2. Reading the memory budget at rest, with the streaming peak reported beside it (16.3).
3. Frame 4 on the external display: cap 3 (built), or a stacked last split.
4. The idle mark: a smaller dim dot (built), an empty slot, or brightness alone with a recorded exception.
5. Whether a done-and-unseen session shares the ring (built) or gets a mark of its own.
6. Claude Code's theme (8.6): answered. The owner took Auto, so sessions follow pli between Graphite and Day, and Trunk's custom colors and diff-word fills go (K14, K15).
7. The verbs fold, unfold and refold (docs/naming.md).
8. One effort, one PR, against a PR per milestone.
9. Option as Alt by default (8.4).
10. Whether a turn that ends with background tasks still running shows working or done. pli follows Claude Code's own OSC 7501 report, and the notes disagree on what it sends.
11. The Dock badge for a waiting session: macOS draws it in system red, outside the one-accent rule, and only after notification permission. The fallback is one Dock bounce.
12. The word for a session's place (docs/naming.md): answered. The owner kept frame in everything a person reads and `Leaf` as the code's noun (K12).
13. Graphite's accent (15.1): answered. The owner kept brass, `#D4BC82`, with `#87400B` for Day's active number (K13).
14. Folder order (11.2): answered. The owner kept folders first, in the order made (K17). Loose frames list in the order they were made, so no row moves when a frame becomes active (item 24).
15. Text contrast and the inactive fade (15.1, 15.4): answered. The owner kept the five tuned tokens, which clear 4.5 to 1 on every ground, and the fade per palette, 0.52 in Graphite and 0.70 in Day (K16). Auto retires Trunk's diff-word fills (item 6).
16. Depth (15.4): the depth research's tuned set with the first pass's top highlight (built), or the canvas round's first pass.
17. The hover dwell before a lift (12.2): 100 ms, then instant between folders (built), or no dwell, as the depth motion note sets them out.
18. Retired with the Worktrees view, 2026-12-05.
19. The terminal colors (15.1, 8.6): the terminal palette note's sixteen colors, selection fill and cursor in each palette (built), or libghostty-vt's default palette.
20. The wordmark (11.4): answered. The owner drew it, set it at the foot of the sidebar card and kept it centered (K18, K19). It opens settings, and since 2026-11-22 it sits on a plate (K30, item 25). Since 2026-12-11 it is logo A, the wordmark with a terminal frame, which the owner picked from two rounds in Figma.
21. Settings (11.5): the three icon names, the scrim's blur and tint, the hover in brass, whether opening and closing should move, and the two sections added on the lead's judgment, text size and Option key.
22. The launch splash (12.5): the 16 pt corner radius, the skip on any key or click, and the lead's calls in the logo loader the owner approved as a storyboard on 2026-12-11: two points to a unit, the body centered down the image, the sweep's lean, the session's beats, the shapes' hues, the glow dropped, the hover run's 1.2 s, and the last frame shown whole under Reduce Motion.
23. Name rows (5, 8.5): answered by K34. Name rows, their height, floor and columns are gone, and every frame takes its slot in the spiral. Whether a frame the count adds turns the last text frame into a miniature, as the 14-inch's fourth frame turns its third, stays: it is the rule that a slot is the one its cut makes, and it follows from keeping the spiral whole.
24. The sidebar's active row and hover (11.8), and Cmd-S (11.7): the `rowHover` values, `#1F1E1B` in Graphite and `#EFE9E0` in Day, each about halfway between the card and the active fill, and so close to the active fill that the number's color and the text carry the difference as much as the band does; loose frames listing in the order they were made, with a folder's frames in the order they joined it in; whether a folder row's band should take `rowHover` too; and the slide out to the left on the relayout spring, against a cut.
25. The wordmark's plate (11.4): the owner's brief sets the size, the bleed, the palette and the behavior. Left to the lead: the optical center, which is the centroid of the filled area, against the box's center (with logo A's frame the two are 4.57 pt apart across and 2.17 pt down, and one constant, `Metrics.Plate.opticalCenter`, reverses it); the plate's top edge moved to the nearest device pixel, which trades up to half a pixel of height for a crisp edge; the focus ring inset 8 pt inside the plate in the plate's `text`; and `accentText` on hover where 11.5 had `accent`, as the brief says.
26. The quit confirmation (11.10), asked for in K31: the card's form, which is settings' at a smaller size with Quit as the one filled control in the ink and not the accent, its words, whether Return should quit while Cancel holds focus (built: it does, as a default button does, and Space chooses the focused one), and whether a quit that the system asks for with a reason should ever stop (built: never).
27. Renaming a frame (11.1), asked for in K32: the owner picked the double-click and the context menu, and the strip showing a given name alone. Open: whether an empty name restores the worktree's own (built) or is refused, so the field stays open. Left to the lead: the caret in `text` and the selection in `hairlineActive`, as the palette's field has them, in place of the system's colors. Decided on review: Cmd-1 to Cmd-9, Cmd-J and Cmd-Shift-J commit the edit with what was typed and then act, where the first build left the edit open on its row while the active frame changed.
28. The spiral cascade (5, 8.5, 12.2), asked for in K34: whether the gap should shrink with the smallest frames rather than hold at 10 pt, and whether ten stays the ceiling. Built: the gap holds at 10 pt, and ten is the ceiling on both displays with the sidebar shown or hidden. Left to the lead: the label forms, a strip miniature while it is 48 pt tall and its mark clears the right and foot edges by a gap, the mark alone below that, and no label below that, so the 14-inch's last three frames carry no text; the image area's inset, the padding or a quarter of the shorter side when that is less; the image never scaled past 1:1; the name going under 24 pt; slot 0 keeping its text, so a canvas whose first slot cannot keep the floor holds one frame; and the picture limit, four (16.3), against ten, which cost 27 MB more at rest at ten sessions.
29. Retired with the Scraps room, 2026-12-05. Its open calls went with it to the Scraps repository.
