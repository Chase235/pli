# Interface research

This page is the build brief's phase 1 output. It records the details strong terminals, agent tools, git clients, Linear, Raycast, Teenage Engineering and Braun get right, at a level an engineer can build from, and filters each one through SPEC 0.2 and docs/constraints.md. The research ran on 2026-11-20 and 2026-11-21. The apps studied were read, not run; the few measured figures come from probes on synthetic sessions and repositories, and each one says so. SPEC 0.3 has since changed several of the calls this page filters against. A session's place is now a frame, and this page keeps version 0.2's word, leaf (docs/naming.md). Frames are now rounded cards 10 pt apart on a dot grid, with shadows (SPEC 5, 15.4). The palettes are Graphite and Day (15.1), and the Leaves view is the Frames view, with folders (11). A row that cites a 1 pt gap, no shadows, `#111111`, `#E8590C`, the Leaves view, 24 pt rows across the whole sidebar or version 0.2's column counts records version 0.2.

## 1. What the research changed

| Change in pli | What the research found | SPEC |
|---|---|---|
| Agent state arrives in band from Claude Code's OSC 7501 reports, read by the helper's libghostty-vt terminal. No hook, plugin or title parsing. | Claude Code 2.1.295 and later reports working, blocked, done, error and idle once the terminal answers its probe. Ghostty's app runtime drops the reports and never answers; libghostty-vt hands them to its embedder. Every hook-based tool pays a process per event and misses an Esc interrupt. | 9.1 |
| pli names itself to programs: `TERM_PROGRAM=pli`, an XTVERSION reply of `pli`, and three documented Claude Code variables. | Under that identity Claude Code turns on OSC 7501, kitty keys, synchronized output, scroll regions, links and strikethrough, and drops its title glyph, its OSC 9;4 progress and its own notifications. A Ghostty identity would break pagers, `top` and `vim` on hosts without Ghostty's terminfo. | 6.2 |
| The ring means "needs you": blocked, error, or done and not yet seen. Idle is a smaller dim dot. Exit is a dash. | Nine surveyed tools mark a finished turn apart from idle. kitty and iTerm2 keep done and error until the window is focused or typed into. The Braun ET 66 codes power with a filled dot and an open ring. RUL-A11Y-002 rules out marks that differ by brightness alone. | 9.2 |
| `Cmd-J` walks a queue: blocked, then error, then done, oldest first in each class. `Cmd-Shift-J` swaps back. | cmux and Calyx jump to the newest unread, which can starve an older wait. Interruption research favors negotiated cues and short jobs first. | 9.3 |
| The visible leaf cap comes from a 45-column, 8-row floor: 3 on both displays at 13 pt. | A fourth spiral leaf gets 27 columns on the 14-inch and 39 on the QHD display. Claude Code targets about 40 columns for its narrow dialogs. | 5 |
| pli draws its own cells, with SF Mono from `NSFont.monospacedSystemFont` and a fallback that honors text presentation. | libghostty cannot find SF Mono by family name and falls back to JetBrains Mono without an error. Core Text's default fallback draws four of Claude Code's status symbols as color emoji. | 2.1, 8.2 |
| Focus is one accent border. No veil, no dimmed content, no inactive borders, no hover fill. | Ghostty, Tern, iTerm2 and WezTerm dim inactive panes by default, and Warp and Zed offer it. Each dim is a second focus marker that lowers the contrast of prompts the user must read. | 15.1 |
| The active sidebar row sets its text in the field color. | White on the accent measures 3.58 to 1. The ET 66 puts a dark legend on its one bright key. | 11, 15.1 |
| Ahead and behind print as `+N` and `−M`, nothing at zero. | lazygit, GitButler, Fork, Zed and Worktrunk draw arrows. git's own porcelain v2 format uses signs. | 10.1 |
| The palette opens on `Cmd-Shift-P`, and `Cmd-K` stays clear scrollback. | Ghostty and Zed both open their palettes on `Cmd-Shift-P`. Linear and Raycast spend `Cmd-K` on menus, a key a terminal already owns. | 13 |
| Option sends Alt by default. | Claude Code binds Meta+P, Meta+O and Meta+T. With Option composing on a U.S. layout they arrive as π, ø and †. | 8.4 |
| A moving leaf shows its frozen image anchored at the edge nearer the cursor, and the terminal gets one resize at the end. | Claude Code parks its hidden cursor on the prompt row. A top-left anchor hides that row through a shrink and jumps it up to 45 rows at a grow. kitty holds resize notices through a drag and sends one. | 12.4 |

## 2. How to read this

Each section opens with a few sentences on the app, then a table. A row names the detail, its source, where it lands in pli, and a verdict.

Verdicts:

- **Borrow** takes the detail as it is.
- **Adapt** takes the idea and changes the form.
- **Reject** leaves it out; the reason follows in one clause.
- **Defer** waits for a later version or a measurement.
- **Fact** is context with no verdict.

"Lands in" names one of canvas, leaf, label strip, sidebar, favorites, palette, keyboard map, agent state, git, motion and tokens. A SPEC section number means SPEC 0.2 already holds the detail. "Proposed" means the research recommends it and SPEC 0.2 does not hold it yet. "Open" means SPEC section 19 lists it for the owner.

Open source code is cited as repository and path at the commit listed in section 15. Web sources carry their URL. Claude Code behavior read from the shipped 2.1.330 bundle says so. Design knowledge cards appear by ID and the motion doctrine by chapter slug only. GPL, AGPL and FSL projects lend ideas only; none of their code enters pli's MIT repository.

## 3. Ghostty and other libghostty apps

### 3.1 Ghostty

Ghostty stays quiet by subtraction. It draws no focus border and no title bar per split, and its overlays appear only on demand. pli embeds libghostty-vt and draws its own cells (SPEC 2.1), so Ghostty's macOS app is read here as interface precedent and its renderer as a cost record. Paths are ghostty-org/ghostty at v1.4.0 unless marked main.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Focus shows as a hollow cursor on unfocused surfaces; no ring, no border | `src/renderer/cursor.zig:51-63` | leaf (SPEC 8.2) | Borrow. Claude Code hides its cursor and parks it on the prompt row, so in Claude leaves the accent border carries focus alone. |
| Unfocused splits sit under a 30 percent wash of the background color (`unfocused-split-opacity` 0.7) | `macos/Sources/Ghostty/Surface View/SurfaceView.swift:151-161`; `src/config/Config.zig:1059-1077` | canvas | Reject: a second focus marker and a blended fill over content. |
| A click that only moves focus between splits never reaches the program | `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:700-718` | leaf (proposed) | Borrow: the click that swaps a leaf into the active slot is focus only. |
| Focus reports (mode 1004) reach programs that ask for them | `src/termio/Termio.zig:680-699` | leaf (SPEC 7.3) | Fact: every swap sends focus lost to one leaf and focus gained to another. |
| A 1 pt divider with a 6 pt hit area; drop zones filled with the accent at 0.3; a drag handle revealed on hover | `macos/Sources/Features/Splits/SplitView.swift:27-36`; `macos/Sources/Features/Splits/TerminalSplitTreeView.swift:200-256`; `macos/Sources/Ghostty/Surface View/SurfaceGrabHandle.swift:6-10` | canvas | Reject: the spiral has no divider to drag, and the accent marks only the active leaf. |
| Splits are an immutable value tree; every edit returns a new tree | `macos/Sources/Features/Splits/SplitTree.swift:4-36, 139-190` | canvas (SPEC 5) | Adapt: pli's layout is one pure, total function. |
| Padding is 2 pt per side; 1.4.0's `equal` balance centers the grid in its slot | `src/config/Config.zig:1989-2048`; `src/renderer/size.zig:46-80` | leaf (SPEC 5) | Borrow the 2 pt. Adapt the balance: splits that snap to whole cells move leftover space to the canvas edge instead. |
| A cell is the widest ASCII advance and the line height, each rounded to a whole pixel; columns and rows round down | `src/font/Metrics.zig:265-266`; `src/renderer/size.zig:36-38, 253-261` | canvas, tokens (SPEC 5) | Borrow: SPEC 5's golden tables use these rules, 8 x 15 pt cells at 1x and 8 x 15.5 pt at 2x for 13 pt. |
| 13 pt is the macOS default size; the default background is #282C34 | `src/config/Config.zig:255-276, 605` | tokens (SPEC 15) | Borrow the size. Reject the background: a blue cast, where pli's field is a neutral #111111. |
| The focused surface wakes every 600 ms for its cursor timer, blink or not, and draws a full frame each time | `src/renderer/Thread.zig:239-246, 654-688` | leaf (SPEC 2.1) | Fact: one of four reasons pli draws its own cells. pli's cursor never blinks in version 1. |
| Programs can turn blinking on through DECSCUSR even when the config turns it off | `src/config/Config.zig:885-902` | leaf (SPEC 8.2) | Reject: a program's blink request would wake pli twice a second for good. |
| The palette opens on `Cmd-Shift-P`, anchored 5 percent from the top and at most 500 pt wide, with a 48 pt query field in 20 pt light type, rows padded 8 pt and set 4 pt apart, and "No matches" when empty | `src/config/Config.zig:7120-7124`; `macos/Sources/Features/Command Palette/CommandPalette.swift:154, 222-225, 259-262, 266, 286-288`; `macos/Sources/Features/Command Palette/TerminalCommandPalette.swift:41` | palette (SPEC 13) | Borrow the key and the top anchor. Ranking comes from the fzy port, not Ghostty's substring-then-initials matcher (SPEC 4). |
| Every terminal appears in the palette as "Focus:" and its title, with the working folder as subtitle | `macos/Sources/Features/Command Palette/TerminalCommandPalette.swift:144-183` | palette (SPEC 13) | Borrow: leaves, worktrees and favorites are palette targets. |
| Palette chrome: an personal-thin material, a 32 pt shadow, the selected row filled with the accent at 0.2, matched letters bold in the accent | `macos/Sources/Features/Command Palette/CommandPalette.swift:155-170, 315-325, 395-401` | palette | Reject: material, shadow and accent fills. Selection and matches show by brightness (proposed). |
| `performable:` bindings consume a key only when the action can run, so copy passes through with nothing selected | `src/config/Config.zig:1783-1799` | keyboard map (proposed) | Adapt: `Cmd-C` copies a pli selection or passes to the leaf, where Claude Code's fullscreen view copies its own. |
| Leader sequences, modal key tables, and a floating capsule with three animated dots for pending keys | `src/config/Config.zig:1668-1704, 1888-1940`; `macos/Sources/Ghostty/Surface View/SurfaceView.swift:688-731, 875-901` | keyboard map | Reject: pli binds direct `Cmd` chords (SPEC 8.4), and the capsule loops. |
| Global keybinds need Accessibility permission and poll for trust once a second until it arrives | `src/config/Config.zig:1810-1815`; `macos/Sources/Features/Global Keybinds/GlobalEventTap.swift:41-63` | keyboard map | Reject for version 1: a permission and a timer for a key pli does not need. |
| The bell bounces the Dock icon once, badges it with the count of windows that rang, puts a bell emoji in the title and can draw a yellow border; focus or any key clears it | `src/config/Config.zig:3288-3315`; `macos/Sources/App/AppDelegate.swift:722-725, 801-809`; `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:469-470, 1126-1127` | agent state (SPEC 9.1, 9.2) | Borrow clear on focus. The badge and the bounce stay open (SPEC 19.10). Reject the emoji and the border, which put state in color. |
| The badge needs notification authorization that includes badges; one informational bounce needs none | `macos/Sources/App/AppDelegate.swift:733-780`; https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/requestauthorization(options:completionhandler:) | agent state (open, SPEC 19.10) | Fact: no permission, no badge. |
| Banners post only when the window is not key or the surface is not focused, are withdrawn when it gains focus, and focus their surface on click. The app allows one a second and no repeat of the same text within 5 s, across every surface | `macos/Sources/Ghostty/Ghostty.App.swift:550-564`; `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:472-479, 1833-1857`; `src/Surface.zig:6619-6644` | agent state (open, SPEC 19.10) | Borrow the routing if pli posts. Adapt the limit to one per session, so one session's notice never hides another's. |
| OSC 9;4 progress draws a 2 pt bar in the accent, red or orange, bounces forever while indeterminate, and expires after 15 s | `macos/Sources/Ghostty/Surface View/SurfaceProgressBar.swift:9-15, 49-111`; `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:23-37` | agent state | Reject: hue for state and a loop with no end. Claude Code sends pli no OSC 9;4 anyway (SPEC 6.2). |
| Title changes coalesce for 75 ms; a title the user sets pins the name; an untitled surface shows a ghost emoji after 0.5 s | `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:296-300, 613-660` | label strip (SPEC 6.1) | Adapt: the strip redraws only when the name changes. Reject the emoji: no emoji in chrome. A rename that pins the name is proposed. |
| An exited process leaves a bottom bar, "Process exited. Press any key to close the terminal.", tinted red for a nonzero exit or a run under 250 ms | `macos/Sources/Ghostty/Surface View/ChildExitedMessageBar.swift:7-48`; `src/config/Config.zig:1356-1363` | label strip (SPEC 6.4, 9.2) | Adapt: the exit dash, with `Return` to restart. Reject the red bar: hue for state. A "failed to start" line for a run under 250 ms is proposed. |
| A failed renderer shows the app icon, "Oh, no." and a crying emoji | `macos/Sources/Ghostty/Surface View/SurfaceView.swift:166-208` | leaf | Reject: no emoji or app icons in error states. |
| Idle: the render thread sleeps on events; the display link runs only while cells changed; a hidden surface frees its swap chain (385 MiB down to 18 MiB in the 1.4.0 notes); hidden scrollback pages compress after 250 ms | `src/renderer/Thread.zig:46-50, 306-331`; `src/renderer/generic.zig:1218-1311`; https://ghostty.org/docs/install/release-notes/1-4-0 | leaf (SPEC 8.3, 16.3) | Borrow the model in pli's own renderer: draw only when dirty, no renderer off canvas, history compressed 2 s after output stops. |
| The surface layer has no implicit actions, keeps top-left gravity so a resize never stretches stale pixels, and drops images drawn at the old size | `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:885-916`; `src/renderer/metal/IOSurfaceLayer.zig:31-33, 104-117` | leaf, motion (SPEC 8.2) | Borrow. |
| Splits appear and resize at once; only overlays move | `macos/Sources/Features/Splits/SplitView.swift:38-69` | motion (SPEC 12) | Fact: the swap has no Ghostty precedent. The doctrine owns it. |
| A terminal reached from the palette or a notification flashes a highlight with gradients, glows and a pulsing border | `macos/Sources/Ghostty/Surface View/SurfaceView.swift:922-975`; `macos/Sources/Features/Terminal/BaseTerminalController.swift:795-807` | motion | Reject: the swap itself shows where the session went. |

### 3.2 Other macOS apps on libghostty

awesome-libghostty lists more than 40 macOS entries (https://github.com/Uzaaft/awesome-libghostty). Thirteen were read. Most embed the full libghostty API, so their rules reach pli as principles, not as calls.

| App | Detail | Lands in | Verdict |
|---|---|---|---|
| Supacode, supabitapp/supacode (FSL-1.1-ALv2) | State attaches to the surface the bytes arrived on, never to an id inside a payload (`supacode/Features/Terminal/BusinessLogic/AgentSignal.swift:42-61`). It notifies only when the root record turns done, blocked or error, at most once per 3 s per surface (`AgentSignal.swift:15-17, 123-148`). Its OSC 7501 patch adds about 390 lines to Ghostty (`patches/ghostty/ghostty-osc7501-program-status.patch`). | agent state (SPEC 9.1) | Borrow the ideas: each helper owns the state of its own PTY, and any notice is rate limited per session. Reject the patch: pli reads reports in the helper. |
| Vesta, vestaterm/Vesta (MIT) | A dormant session is data only; no surface exists until its first activation (`Sources/Vesta/PaneTree.swift:124-129, 204-215`). | leaf (SPEC 6.5) | Borrow: after a reboot, dormant leaves start nothing until opened. |
| Calyx, yuuichieguchi/Calyx (MIT) | After a decision, the approval cursor steps to the next pending request, else the nearest earlier one (`Calyx/Features/ApprovalInbox/ApprovalBannerModel.swift:258-268`). Its wrapper names a flag "occluded" and passes libghostty's "visible" (`Calyx/GhosttyBridge/GhosttyFFI.swift:252-255`). | keyboard map (SPEC 9.3) | Borrow the stepping for a repeated `Cmd-J`. The naming trap is a warning for any flag that crosses a seam. |
| Zentty, dedene/zentty (GPL-3.0) | Focus and visibility reach the library only on a change, and becoming visible forces one layout and refresh (`Zentty/Terminal/LibghosttyAdapter.swift:246-277`). Its spring runs on a 120 Hz main-thread timer (`Zentty/UI/PaneStrip/SpringAnimator.swift:4-10, 41-47`). | leaf, motion (SPEC 12.1) | Adapt the change-only rule, idea only. Reject the timer: Core Animation runs pli's springs in the render server. |
| Aster, rambocode/aster (MIT) | Showing applies at once; hiding waits one main-queue turn to absorb reparenting. The display id is rebound on a screen change and on wake, because a display link can report running and never fire (`Sources/Aster/Ghostty/GhosttySurfaceView+Visibility.swift:12-51, 74-78`). | leaf (proposed) | Borrow: rebind pli's display link on a screen change and on wake. cmux hit the same stuck link. |
| agterm, umputun/agterm (MIT) | Hide only after the first present, clear stale layer contents once on hide, and on reveal draw once synchronously (`agterm/Ghostty/GhosttySurfaceView+Visibility.swift:26-103`). A 30 s janitor timer sweeps behind it. | leaf (SPEC 6.3) | Adapt: a leaf goes off canvas only after it has presented. Reject the janitor timer: a periodic wake at idle. |
| Farol, snowztech/farol (MIT) | A hidden view must stop redrawing on bounds changes (`Sources/GhosttyTerminal/TerminalView.swift:158-165`). Its change count shows "only while there is something to see" (`README.md:56`). | sidebar (SPEC 10.1) | Borrow nothing at zero. |
| agtmux-term, g960059/agtmux-term (no license found) | Surfaces wait 5 s in a pending-collection state before release, with a timer only while one waits (`Sources/AgtmuxTerm/SurfacePool.swift:8-17, 135-160`). | leaf (SPEC 6.3) | Reject the grace period: a promote reaches its first frame in under 11 ms warm and 16 ms cold, so pli releases off-canvas resources at once. |
| OmniWM, BarutSRB/OmniWM (GPL-2.0) | Each transition takes a generation number, and a completion acts only if its generation is still current (`Sources/OmniWM/QuakeTerminal/QuakeTerminalAnimator.swift:12-21, 49, 81`). | motion (SPEC 12.2) | Adapt the idea: an interrupted swap never finishes the old move. |
| Mux0, 10xChengTu/Mux0 (source available) | A zero size from a transient layout tears down the renderer and leaves the pane blank (`mux0/Ghostty/GhosttyTerminalView.swift:524-537`). It also draws its front surface on every refresh (`:479-520`). | canvas (SPEC 5) | Borrow the guard: no leaf ever gets a zero or tiny size. Reject the draw per refresh: pli draws on damage only. |
| Mori, vaayne/mori (MIT) | A lock file pins the source commit, base, Zig version and archive hash (`ghosttykit-lock.json:1-24`). It polls git status in batches (`Sources/Mori/App/GitStatusCoordinator.swift:5-26`). | git | Fact for pinning, which SPEC 4 does by checksum. Reject the polling: pli never polls git (SPEC 10.2). |
| Vertty, SunRunAway/vertty (no license found) | Reads Claude Code's title glyph for working and idle, and takes waiting from the Notification hook (`Sources/Vertty/Model/AppStore.swift:603-645`). | agent state | Reject: once the probe is answered Claude Code draws its title with no prefix, and its waiting prefix matched its idle one anyway. |
| Muxy, muxy-app/muxy (Apache-2.0; libghostty-vt under Rust and GPUI) | Hidden panes keep their last screen and show it first when reattached (`docs/tech/architecture.md:131-134`). | leaf (SPEC 6.3) | Borrow: a promoted leaf shows its last image until the snapshot draws. |

## 4. Zed

Zed keeps every structural change instant and spends motion on transient feedback only. Its Terminal Threads run Claude Code's TUI and know one bit of state. Paths are zed-industries/zed at 2f808b3. The UI crates are GPL-3.0 and lend ideas only; `gpui` is Apache-2.0. Row heights here are computed from source, not measured in a running app.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| On macOS 14 and later a window paces itself with a `CAMetalDisplayLink` that pauses after any update with nothing drawn, presented or requested. Idle CPU fell from about 1 percent and 30 to 40 wakeups a second to 0.00 percent and about 0.1; a link left running cost 1.93 to 2.19 percent | `crates/gpui_macos/src/display_link.rs:297-302, 348-356`; https://github.com/zed-industries/zed/pull/65472 | leaf (SPEC 8.3) | Borrow: pli's display link runs only while a leaf is dirty or a transition moves. |
| An occluded window never starts a frame source | `crates/gpui_macos/src/window.rs:878-886, 3171-3183` | leaf (SPEC 8.3) | Borrow. |
| Throttles: an inactive window draws at about 30 fps, Low Power Mode at 30, a serious thermal state at 60 | `crates/gpui/src/platform.rs:2681-2697`; `crates/gpui/src/window.rs:1373-1399` | leaf (SPEC 8.3) | Adapt: when pli is not key, no leaf draws. Lower caps for secondary leaves under Low Power Mode or heat are proposed. |
| After 60 or more inputs a second, GPUI keeps presenting for 1 s so the display does not underclock | `crates/gpui/src/window.rs:1402-1411` | motion | Reject: swaps run as Core Animation springs, which ask the render server for their own rate. |
| On base M-series chips under macOS 26 and later, `nextDrawable` blocked about 33 ms a frame unless input was arriving | https://github.com/zed-industries/zed/pull/65472 | leaf | Fact: pli presents by setting layer contents, so this stall does not apply. Its counterpart is a buffer still in use (SPEC 8.2). |
| Spinners and pulses advance in the GPU scene with no re-render, every spinner on one phase | `crates/gpui/src/scene.rs:97-123`; `crates/ui/src/traits/animation_ext.rs:5-12` | agent state | Reject: pli's marks hold still (SPEC 12.2). |
| `reduce_motion` is an app setting, off by default and not tied to the macOS setting | `assets/settings/default.json:332`; `crates/gpui/src/elements/animation.rs:76-82` | motion (SPEC 12.2) | Adapt: pli follows macOS Reduce Motion and adds no setting. |
| Springs step in closed form, so a retarget keeps position and velocity | `crates/gpui/src/spring.rs:39-50` | motion (SPEC 12.2) | Adapt: additive Core Animation springs retarget the same way. |
| Motion tokens of 50, 150 and 300 ms; toasts rise 40 px in 150 ms; modals, the palette, docks, splits and zoom carry no animation call | `crates/ui/src/styles/animation.rs:7-12, 53-60`; `crates/workspace/src`, `crates/command_palette`, `crates/picker` | motion (SPEC 12.1) | Fact: the doctrine sets pli's values, and pli's palette opens with no animation. |
| PTY events: the first is handled at once, later ones gather for 4 ms or up to 100 | `crates/terminal/src/terminal.rs:1413-1475` | sidebar (SPEC 12.2) | Adapt: state and git events coalesce before they touch a row, and the first lands at once. |
| Unfocused terminals draw a hollow cursor in every shape | `crates/terminal_view/src/terminal_element.rs:1508-1517` | leaf (SPEC 8.2) | Borrow. |
| Blink defaults to "terminal controlled": off until the program asks | `assets/settings/default.json:2140-2149` | leaf (SPEC 8.2) | Reject: pli never blinks. |
| A bell marks its tab until the next keystroke, and a bell from the visible, active terminal is ignored | `crates/terminal_view/src/terminal_view.rs:1241-1245`; `crates/agent_ui/src/agent_panel.rs:2751-2760` | agent state (proposed) | Borrow the guard: a bell from the active leaf makes no ring. |
| Terminal Threads carry one bit, notified or not, and Zed tells Claude Code users to set `preferredNotifChannel` to `terminal_bell` | `crates/sidebar/src/sidebar.rs:6773-6779`; `docs/src/ai/terminal-threads.md:63-82` | agent state | Fact: a bell cannot tell blocked from done. OSC 7501 can. |
| Thread rows: a spinner while running, a yellow warning while waiting, a red X on error, an accent dot when finished and unseen | `crates/ui/src/components/ai/thread_item.rs:307-347` | sidebar | Reject the hues, the accent and the spinner: state is shape and brightness, and nothing loops. Adapt the vocabulary into the ring. |
| The notified rule: a turn that completes while its thread is not active sets the mark, and activation clears it | `crates/sidebar/src/sidebar.rs:1906-1920` | agent state (SPEC 9.2) | Borrow. |
| A collapsed group shows its most urgent child: the spinner, then a warning with a count in its tooltip, then the unseen dot | `crates/sidebar/src/sidebar.rs:2539-2577` | sidebar (proposed) | Adapt: a worktree row could carry its most urgent session's mark. SPEC 11 does not collapse rows yet. |
| An MRU switcher on `Ctrl-Tab` opens on the previous thread, previews each step and confirms on release | `crates/sidebar/src/thread_switcher.rs:206-214, 302-307, 355-371` | keyboard map | Reject for version 1: `Cmd-Shift-J` covers the previous leaf, and a preview by swap would resize leaves on every step. |
| No action jumps to the next waiting thread | `assets/keymaps/default-macos.json` | keyboard map (SPEC 9.3) | Fact: `Cmd-J` fills that gap. |
| Palette ranking: every matching used command outranks every unused one, by recency, then count; usage lives in SQLite, trimmed to 1,000 rows | `crates/command_palette/src/command_palette.rs:605-640`; `crates/command_palette/src/persistence.rs:60-72, 131-136` | palette (SPEC 13) | Adapt: pli ranks exact prefix, then fzy's score, then recent use, so a weak match on a used action cannot pass a strong unused one. |
| The picker blocks up to 4 ms for its first results, so it never opens empty | `crates/picker/src/picker.rs:233-245` | palette (proposed) | Borrow: pli's lists are small enough to rank before the first draw. |
| Each palette row shows its binding; used rows carry a remove-from-history control; aliases exist; the Up key walks recent queries | `crates/command_palette/src/command_palette.rs:224-260, 586-589, 761-858` | palette (SPEC 13) | Borrow the bindings. Reject aliases, query history and the binding editor until use proves a need. |
| Keymap contexts form a tree; the deeper node wins, and at equal depth the later definition wins | `docs/src/key-bindings.md:120-172` | keyboard map (proposed) | Adapt: palette over sidebar over leaf over app, on the responder chain. |
| Chords wait 1 s and show a pending indicator | `docs/src/key-bindings.md:174-196` | keyboard map | Reject: a timer and a delay on every prefix key. |
| `cmd-1` to `cmd-9` activate pane n; `cmd-shift-p` opens the palette | `assets/keymaps/default-macos.json:717, 725-733, 760` | keyboard map (SPEC 14) | Borrow. |
| List rows always reserve a 1 px border with a 2 px right edge; focus changes only its color, and the ring hides while the mouse is down | `crates/project_panel/src/project_panel.rs:6195-6215, 6286-6291` | sidebar, canvas (SPEC 11, 15.1) | Borrow: geometry never shifts with focus. Hiding pli's own ring during a mouse down is proposed. |
| Pane focus by tab brightness alone: the focused pane's tabs at full and muted text, an unfocused pane's at muted and hidden (One Dark: 10.57, 6.37 and 4.08 to 1) | `crates/workspace/src/item.rs:141-154`; `assets/themes/one/one.json` | label strip (SPEC 15.1) | Adapt: the active label in the accent, other labels at `textDim`, off-canvas rows dimmed. |
| An inset border on the active pane and a field-color wash over inactive panes ship off | `assets/settings/default.json:88-94`; `crates/workspace/src/pane_group.rs:1402-1450` | canvas | Reject: a blended fill on every redraw. |
| Focus follows the mouse after 250 ms, off by default | `assets/settings/default.json:334-337` | canvas | Reject: a focus change in pli is a swap. |
| Density: the UI line height is the golden ratio; a thread row pads 4 px top and bottom and 6 px at the sides around a 24 px title line; lists indent 12 px; three density modes | `crates/gpui/src/style.rs:494`; `crates/ui/src/components/ai/thread_item.rs:426-446`; `crates/ui/src/components/list/list_item.rs:78`; `crates/ui/src/styles/spacing.rs:5-44` | sidebar, tokens (SPEC 11, 15.3) | Fact: pli's rows are 24 pt on a 4 pt grid. Reject density modes: one tuned density, no setting. |
| The agent sidebar defaults to 300 px, between 200 and 800 | `assets/settings/default.json:1199-1205` | sidebar (SPEC 5) | Fact: pli's 263 and 373 pt sit inside that range. |
| The git panel dims deleted files rather than painting them red, because "We don't want a bunch of red labels in the list" | `crates/git_ui/src/git_panel.rs:9269-9283` | sidebar | Borrow: brightness, not hue. |
| Ahead and behind show as up and down arrow icons with counts, only above zero | `crates/git_ui/src/git_ui.rs:1234-1268` | sidebar (SPEC 10.1) | Borrow nothing at zero. Reject the arrows: pli uses signed figures. |
| A branch query that matches nothing becomes a "create branch" row | `crates/git_ui/src/branch_picker.rs:1445-1560` | palette (proposed) | Borrow: a palette query that names no worktree offers to create one. |
| The worktree picker creates detached worktrees with adjective-noun names; removal asks to force only after git refuses, and nothing checks for unpushed commits | `docs/src/git.md:200-229`; `crates/git_ui_core/src/worktree_picker.rs:471-566` | git (SPEC 10.3) | Adapt: pli creates a branch through `wt` and checks unpushed work before it removes anything. |
| Empty states: a centered column with one muted sentence, a primary button showing its key, an "or" rule and a second button; an empty group keeps the row rhythm with "No threads yet"; "Restoring terminals" beside a spinner | `crates/ui/src/components/project_empty_state.rs:47-90`; `crates/sidebar/src/sidebar.rs:2640-2658, 7462-7476`; `crates/terminal_view/src/terminal_panel.rs:1495-1520` | canvas, sidebar (SPEC 11, 15.2) | Adapt: one New York line, one muted sentence, one action with its key. Reject the second button and the spinner: one action, and nothing that turns. |
| Icons are Lucide, redrawn on a 16 px canvas with a 1.2 stroke and tinted at draw time | `assets/icons/LICENSES`; `assets/icons/load_circle.svg`; `crates/gpui/src/scene.rs:940-951` | tokens (SPEC 15.3) | Adapt: pli tunes Lucide for 12 pt (section 12). |
| While a thread generates, Zed holds off idle system sleep, and it releases the hold while the thread waits | `docs/src/ai/agent-panel.md:101-107`; `crates/gpui_macos/src/platform.rs:1119-1124` | agent state (proposed) | Adapt: hold the narrow `NSActivityIdleSystemSleepDisabled` only while some session works. |

## 5. Tern, Overseer and Worktrunk

Tern is a closed-source Rust terminal from Stencil Labs, with its own terminal core, a CSS-like UI engine, Luau plugins and a session daemon (https://www.bitdoze.com/tern-terminal/; plugin SDK at https://github.com/stencil-hq/tern-sdk, MIT). It is not built on libghostty, though it borrows Ghostty's setting names. Overseer is an MIT plugin for it that lists repositories, worktrees and sessions and drives Worktrunk. Only public facts appear here: Tern's documentation, the release notes and settings reference that ship with Tern 0.9.18, and the Overseer and Worktrunk repositories.

### 5.1 Tern

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Density is Compact by default: panes flush against each other with hairline dividers. Islands pads every pane as a card with a gutter | Tern 0.9.18 settings reference | canvas (SPEC 5) | Borrow Compact, which is pli's 1 pt seam. Reject Islands: padding and gutters cost columns. |
| An unfocused pane sits under a translucent veil; pane headers are off, because "the tab names what runs, the veil marks the unfocused pane" | settings reference | canvas, label strip | Reject the veil: a tinted fill. pli keeps a one-cell label strip and no header. |
| Focus rings appear only for keyboard movement; a clicked row shows its highlight alone | 0.9.15 release notes | sidebar (proposed) | Borrow: pli's sidebar ring shows for keyboard movement only. |
| Opening a popover takes the keys, Esc steps back one layer, and closing returns the keys to their last owner | release notes | palette, sidebar (SPEC 11) | Borrow: `Esc` returns focus to the active leaf. |
| Close asks only when a program other than an idle shell or an agent between turns would end | settings reference | leaf (SPEC 6.4) | Borrow. |
| A pane that starts waiting posts a system notification while Tern is not frontmost, on by default; a finished turn notifies only when turned on | settings reference | agent state (open, SPEC 19.10) | Borrow the policy if pli posts. |
| Closing every tab shows "No terminals open" and a New tab button instead of a blank window | 0.9.15 release notes | canvas (proposed) | Adapt: the empty canvas names `Cmd-T` and `Cmd-N`. |
| Tern's own agent protocol is OSC 7501; plain programs report only `busy` to plugins, and only for shell-integrated commands | 0.7.0 release notes; https://docs.stencil.so/tern/ (guides, hooks) | agent state (SPEC 9.1) | Fact. |
| A working tab's icon pulses and its title shimmers; cursors trail, glide and ripple; blink is on by default | release notes; settings reference | agent state, leaf | Reject: endless motion keeps the GPU awake. |
| Counts roll only the digits that change | 0.4.2 release notes | sidebar | Reject for version 1: list changes are instant (SPEC 12.1). |
| Reduce Motion follows the system: animations jump to their end and pulses hold still | settings reference | motion (SPEC 12.2) | Borrow. |
| Four chrome layouts, cycled by one key | settings reference | canvas | Reject: one canvas, one layout. |
| Plugins get 50 ms per window handler, 4 ms for chrome formatters and 2 s per host call; a handler that overruns is paused | https://docs.stencil.so/tern/ (concepts, architecture) | sidebar | Fact: a sidebar drawn by plugin code competes with the UI thread. pli's rows are native views that redraw one row at a time. |
| Keys: `Cmd-K` and `Cmd-Shift-P` open the palette, `Ctrl-Cmd-K` the session switcher, `Cmd-1` to `Cmd-9` the tabs; `Shift-Cmd-K` clears scrollback | release notes; settings reference | keyboard map (SPEC 13, 14) | Adapt: pli keeps `Cmd-K` for clearing and the digits for leaves. |

### 5.2 Overseer

Paths are mmnavarr/overseer at 2.4.3, released 2026-11-11.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Each worktree binds to one session by path; a click switches to it or creates one in the worktree's folder | `window.luau:1133-1144` | sidebar, favorites (SPEC 11) | Borrow. |
| A repository's identity is the physical path of its shared git folder, so linked checkouts collapse into one repository | `worktrunk.luau:157-210` | git (proposed) | Borrow: one `git rev-parse --git-common-dir`. |
| The primary checkout sorts first, then branches by name; session rows drop what the worktree row already says | `worktrunk.luau:335-342`; `view.luau:215-256` | sidebar (proposed) | Borrow: stable order, shorter rows. |
| The most urgent state wins per session, tab and folded parent: waiting, then failed, then done, then working | `window.luau:159` | agent state (SPEC 9.3) | Adapt: pli's queue runs blocked, error, done. |
| A turn that ends or fails out of sight keeps its mark until its tab is opened | `README.md:76-85`; `AGENTS.md:140-157` | agent state (SPEC 9.2) | Borrow. |
| For Claude Code in a plain terminal it reads only the pane's `busy` flag, so it never shows waiting | `AGENTS.md:112`; `window.luau:122-125, 245-248` | agent state | Reject as a source: waiting is the state that matters most. |
| Every mark fills the same 12 px square so names align; session dots are 6 px; text is 13 px on an 18 px line; worktree rows pad 4 by 8 px | `styles.css:7-11, 60-76, 169-185, 282-291` | label strip, sidebar (SPEC 9.2) | Borrow the fixed mark slot. |
| The active worktree takes the accent at 9 percent as a fill and a 28 percent accent inset ring | `styles.css:68-71` | sidebar | Reject: a tinted fill. pli fills the row with the opaque accent and sets dark text on it. |
| A working row pulses: a box-shadow ring grows to 6 px over 1.6 s, forever, and holds still under reduced motion | `styles.css:208-275` | agent state | Reject: a glow and a loop. |
| Dirty is an amber asterisk; "Conflicts" and "Worktree gone" are badges; ahead and behind live in a hover, in words | `view.luau:123-129, 158-192, 359-362` | sidebar (SPEC 10.1, 11) | Adapt: one neutral dirty mark by brightness, counts on the row, words kept for prompts. |
| A worktree removed outside Overseer keeps its session open and flagged, because an agent that removes its own worktree "would be killed before you read its reply" | `AGENTS.md:100` | leaf, sidebar (proposed) | Borrow. |
| Creation runs `wt switch --create --base <base> --no-cd <branch>` in a visible tab, never with `--yes` or `--no-hooks`; a `[y/N]` on the last line, or 60 s without output, turns the row to "Needs you?" | `worktree-operation.sh:108-111`; `AGENTS.md:108, 247`; `view.luau:294-304` | git (SPEC 10.3) | Adapt: hook prompts must stay visible. Running the create inside the new leaf's terminal is proposed. |
| Removal rechecks the path, the branch and cleanliness right before it runs, lists what would go, forces only after confirmation, never deletes a branch, never touches the primary checkout, and warns that ignored files go with the folder | `AGENTS.md:253-259`; `worktree-operation.sh:71-106`; `worktrunk.luau:549-577` | git (SPEC 10.3) | Borrow. |
| Every git call passes `--no-optional-locks` | `worktrunk.luau:49` | git (SPEC 10.1) | Borrow: pli sets `GIT_OPTIONAL_LOCKS=0`. |
| The panel redraws only when its model's signature changed | `window.luau:631-650` | sidebar (proposed) | Borrow: compare the model before drawing. |
| A 750 ms tick, `wt list` per project every 15 or 60 s, `gh` every 2 minutes, and a `/bin/sleep 5` process every 5 s | `window.luau:688, 2892, 2920-2930, 2956, 2988-2989` | git | Reject: pli never polls (SPEC 10.2). |
| A plugin cannot pin a sidebar to a window, so the panel moves into each tab and resizes the terminals in both tabs on every switch | `AGENTS.md:102, 325` | sidebar | Reject: pli's sidebar is window level and never resizes a leaf. |
| Empty states say what the surface holds and offer one action: "Your repositories, in one place." with "Add your first project"; "No worktrees found" with Refresh; a shimmer line while loading; errors as a card with Retry | `view.luau:541-581, 618-625` | sidebar (SPEC 11) | Borrow the pattern. Reject the shimmer and the card: a loop, and an error needs one line, not a surface. |

### 5.3 Worktrunk

Paths are max-sixty/worktrunk at 5a38af8, with docs at https://worktrunk.dev.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| `wt list --format=json`, schema 2, names the facts cleanly: branch, head, worktree path and flags, staged, modified, untracked and conflicted changes, ahead and behind the default branch and the upstream | `docs/src/content/docs/list.md:240-371`; https://worktrunk.dev/schema/list-v2.json | git | Borrow the vocabulary. pli computes the facts with its own git reads (SPEC 10.1). |
| On a synthetic repository with seven worktrees, measured for this research, `wt list --format=json` took 133 to 217 ms, one `git status` about 17 ms, and one `for-each-ref` with ahead and behind 26 ms for every branch | Worktrunk 0.81.0 against git | git (SPEC 10.1) | Fact: why live status comes from git and lifecycle from `wt`. |
| `wt list` writes `worktrunk.default-branch` into the repository's config and caches under `.git/wt/` | `src/cache.rs:41-48` | git (SPEC 10.2) | Fact: SPEC excludes `.git/wt/` from watching. |
| `display.state` collapses a branch's relation to the default branch into one word, and the table dims rows that are `empty` or `integrated`, safe to remove | `docs/src/content/docs/list.md:186-200` | sidebar | Defer: dimming a merged worktree is a candidate once removal ships. |
| The table draws ahead and behind with arrow glyphs and shortens large counts to C, K and an infinity sign | `docs/src/content/docs/list.md:97, 184-211` | sidebar | Reject: no arrows, and pli prints exact counts. |
| `wt switch` runs pre-switch and pre-start hooks, which block, then post hooks in the background; since 0.81 a foreground hook can prompt | `docs/src/content/docs/switch.md:40-48`; `docs/src/content/docs/hook.md:13-66` | git (SPEC 10.3) | Fact: a create can stop and ask. |
| Its picker filters as you type; `Return` switches, Option-C creates a worktree named as typed, Option-X removes without forcing, and `wt switch -` returns to the previous one | `docs/src/content/docs/switch.md:96-135` | palette, keyboard map (SPEC 14) | Adapt: create from the palette's typed name (proposed). `Cmd-Shift-J` is pli's "previous". |
| The Claude Code plugin sets a marker per branch, folds waiting and idle into one state, and starts `wt` on every hook event | `src/commands/config/plugins.rs:183-194, 264-285` | agent state | Reject: per branch, two states folded, a process per event. |
| 0.82 backs up uncommitted work to `refs/wt-backup/<branch>` before a forced removal | `docs/src/content/docs/remove.md:85` | git (proposed) | Borrow when present: the force prompt says whether a backup exists. |
| Hooks can drive a terminal's own command line, as in its cmux recipe | `docs/src/content/docs/tips-patterns.md:396-428` | keyboard map, git | Defer: `pli list` and `pli attach` ship in version 1; a `pli open` for hooks waits. |
| `wt step diff` shows everything since the branch point, piped to a pager | `docs/src/content/docs/step.md:396-426` | git, leaf (proposed) | See the quick diff in section 13. |

## 6. Warp

Warp's client became open source on 2026-04-28, under AGPL v3 with MIT UI crates (https://www.warp.dev/blog/warp-is-now-open-source). It is the clearest public record of what a multi-agent terminal shows, and of what that costs. Client paths are warpdotdev/warp at f2ca97a. Docs paths are warpdotdev/docs at 5aea356, under `src/content/docs/`. Plugin paths are warpdotdev/claude-code-warp at b32182f.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Agents are detected by command name, with patches for false hits such as `claude auth` | client `app/src/terminal/cli_agent.rs:215-243, 470, 504-546`; docs `changelog/2026.mdx:17` | agent state | Reject: pli launches every Claude session itself. |
| Claude Code state arrives only through a plugin: seven hooks, each running bash and two to six `jq` processes, sending OSC 777 with a JSON body; the Stop hook sleeps 0.3 s, then reads the transcript twice | plugin `plugins/warp/hooks/hooks.json:3-76`, `plugins/warp/scripts/build-payload.sh:40-57`, `plugins/warp/scripts/on-stop.sh:28-57` | agent state | Reject: OSC 7501 needs no install and no process (SPEC 9.1). Warp does not implement OSC 7501. |
| State rules: an idle prompt never overwrites done; a stop with background tasks pending is a pause; a tool finishing while blocked returns to running; a resumed turn clears a stale alert; timers carry an epoch | client `app/src/terminal/cli_agent_sessions/mod.rs:241-311, 378-391`; `app/src/ai/agent_management/agent_management_model.rs:151-157` | agent state (SPEC 7.3, 9.2) | Borrow. Claude Code's own OSC 7501 reports give the first three, and every pli Event carries an epoch and a sequence. |
| An alert raised for a visible session is born read; focusing a session, or refocusing the window on it, marks its alerts read | client `app/src/ai/agent_management/agent_management_model.rs:487-494`; docs `agents/capabilities/agent-notifications.mdx:65` | agent state (SPEC 9.2; first half proposed) | Borrow: seen on focus is SPEC's Ack. A turn that ends in the active leaf while pli is key is born seen (proposed). |
| Ctrl-C arms a 2 s grace window before a session resolves to Cancelled | client `app/src/terminal/cli_agent_sessions/mod.rs:21, 601-660` | agent state | Reject: Claude Code reports idle on an interrupt through OSC 7501. |
| Six attention surfaces: a tab icon with a 12 pt status badge in five hues, an 8 pt unread dot in the accent, corner toasts (two at most, 8 s), a mailbox, and system alerts only in the background | docs `terminal/windows/vertical-tabs.mdx:113-132`; client `app/src/workspace/view/vertical_tabs.rs:111-129, 3423-3433`; docs `agents/capabilities/agent-notifications.mdx:26-75` | sidebar, agent state | Reject the hues, the accent dot, the toasts and the mailbox: pli's sidebar is always on screen and lists every session. Warp needs six places because its tab bar hides in full screen and vertical tabs ship off. |
| Each status glyph differs in shape as well as hue | same | agent state (SPEC 9.2) | Borrow, reduced to pli's marks. |
| One derivation from session state to icon feeds every surface, after Warp found per-surface logic drifting | client `specs/REMOTE-1458/PRODUCT.md:13, 49-50` | label strip, sidebar (proposed) | Borrow: one function from state to mark. |
| "Jump to latest agent task" on `Cmd-Shift-G`, newest first | client `app/src/workspace/mod.rs:1502-1511` | keyboard map (SPEC 9.3) | Adapt: `Cmd-J` takes the class order, oldest first. |
| Attention never moves focus; Warp fixed agents and queued prompts that stole it | docs `changelog/2026.mdx:482, 848` | canvas (SPEC 6.3) | Borrow (PAT-COPILOT-006). |
| Every session carries `WARP_TERMINAL_SESSION_UUID` and a focus URL in its environment | client `crates/warp_terminal/src/focus_env.rs:6-12` | leaf (SPEC 6.2) | Adapt: pli sets `PLI_SESSION` and `PLI_SOCKET`. A focus link only if pli posts notifications. |
| Worktree creation: names autogenerate by default; loading text sits inside the dropdown "so the modal layout does not shift"; Warp watches the worktree folder and the shared `.git` folder; nothing lists or removes worktrees | client `specs/APP-3679/PRODUCT.md`; docs `code/git-worktrees.mdx:12-18` | git, sidebar (SPEC 10.2) | Borrow the no-shift rule and the dual watch. Reject the modal, a TOML file per worktree, and git commands typed into the user's shell: weight, stored state git already holds, and fragile input. |
| Blocks: a grid per command, built from shell hooks, capped at 50,000 rows each | client `app/src/terminal/model/block.rs:954-969`; `app/src/terminal/settings.rs:153-161` | leaf | Reject: a Claude Code session is one long block, and blocks add a grid model and memory (issue #12694). |
| Palette on `Cmd-P`: 640 x 464 pt, 28 pt rows, a 1 pt outline plus a drop shadow; an empty query shows Recent, then Suggested; sessions are searchable by state words such as "Running" | client `app/src/search/palette_styles.rs:8-57`; docs `terminal/command-palette.mdx:10-43`, `terminal/sessions/session-navigation.mdx:13-19` | palette (SPEC 13) | Adapt: an empty query leads with leaves that need you, then recent targets, and state words are searchable (both proposed). Reject the shadow and the prefix filters: no shadows, and one mixed list covers pli's few actions. |
| One registry entry per action feeds both the keymap and the palette | client `app/src/workspace/mod.rs:1502-1511` | keyboard map, palette (SPEC 13) | Borrow. |
| Holding the tab modifier for 750 ms reveals each tab's number key | client `app/src/tab.rs:65, 133-224` | label strip | Reject: leaf numbers show at all times. |
| Rich Input takes `Ctrl-G` over an agent, the key Claude Code uses to open its prompt in an editor | docs `agents/cli-agents/rich-input.mdx:9-46`; https://code.claude.com/docs/en/interactive-mode | keyboard map (SPEC 8.4) | Reject: Ctrl and Option belong to the program in the leaf. |
| Density: Hack 13 pt at a 1.2 line height; Roboto 12 pt for the UI; vertical tabs 248 pt wide, 200 at least; 1 pt pane dividers with a 4 pt hit area each side; the tab strip now matches the terminal background | docs `terminal/settings/all-settings.mdx:67-71`; client `app/src/workspace/view/vertical_tabs.rs:91-93`, `app/src/pane_group/tree.rs:28-39`; docs `changelog/2026.mdx:505` | tokens, sidebar | Fact: Warp landed on the same 1 pt seam and an untinted strip. pli's 373 pt sidebar on the QHD display is half again Warp's default. |
| Focus: an accent triangle on the active pane; dimming off by default, the foreground at 10 percent over each inactive pane when on; hover and active rows at 5 percent; tab colors at 15 percent | client `app/src/pane_group/pane/view/header/mod.rs:1005-1023`, `app/src/pane_group/pane/view/mod.rs:424-437`, `app/src/workspace/view/vertical_tabs.rs:118-119, 2384-2403` | canvas, sidebar | Reject all four: second marks, tinted fills, and an accent spent on four meanings. |
| Closing the active item makes the next item below it active | docs `changelog/2026.mdx:788` | canvas (proposed) | Borrow: closing the active leaf promotes leaf 2. |
| Empty states: the first launch shows the common keys; empty filters disappear; every new session opens on an AI "zero-state block" | docs `getting-started/keyboard-shortcuts.mdx:10`, `agents/capabilities/agent-notifications.mdx:48`, `terminal/settings/all-settings.mdx:177` | canvas, palette | Adapt the key screen into the empty canvas. Borrow "no empty sections" for the palette. Reject the zero-state block: promotion inside the work surface. SPEC 11 keeps an empty Favorites section on purpose, because its one line teaches `Cmd-D`. |
| Efficiency: drawing happens on demand with no display link, but every change lays out the whole window; the cursor blinks every 500 ms with no idle stop; the app samples itself every 5 s, pings its crash reporter every 5 s, runs watcher threads that wake every 50 to 125 ms, repaints a duration label every second, and checks for updates every 10 minutes | client `crates/warpui/src/platform/mac/window.rs:1187-1199`, `app/src/editor/view/mod.rs:7556-7601`, `app/src/system/info.rs:20-23`, `app/src/crash_reporting/sentry_minidump.rs:37-41`, `crates/watcher/src/lib.rs:48-54`, `app/src/autoupdate/mod.rs:211` | leaf, sidebar (SPEC 16.3) | Borrow drawing on demand. Reject every timer and every counter that ticks: each one breaks zero CPU at idle. Read from source, not measured. |
| Memory is judged by footprint, not resident size | client `app/src/system/info.rs:20, 189-193` | tokens (SPEC 16.3) | Borrow the metric. |

## 7. WezTerm, kitty and iTerm2

kitty is the strongest model for pli's engine. iTerm2 is the strongest model for attention and the riskiest for cost. WezTerm contributes keyboard grammar and two warnings. Paths are prefixed wezterm (wezterm/wezterm at ee6f304, MIT), kitty (kovidgoyal/kitty at 2a0f5a6, GPL-3.0) and iTerm2 (gnachman/iTerm2 at b66b3b9, GPL-2.0-or-later). kitty and iTerm2 lend ideas only.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| WezTerm's leader is a virtual modifier with a 1,000 ms expiry that swallows every other key | wezterm `docs/config/keys.md:118-142`, `wezterm-gui/src/termwindow/keyevent.rs:328-334` | keyboard map | Reject: a mode and a timeout in front of Claude Code's input. |
| WezTerm's PaneSelect has a SwapWithActive mode; kitty's `swap_with_window` overlays a label on each window | wezterm `docs/config/lua/keyassignment/PaneSelect.md:5-37`; kitty `kitty/options/definition.py:4323-4338` | keyboard map (SPEC 14) | Borrow the meaning: `Cmd-1` to `Cmd-9` swap a leaf with the active one. Reject the overlay, since label strips already show numbers. |
| `kitty_mod` is one alias behind every default shortcut | kitty `kitty/options/definition.py:3775-3782` | keyboard map (SPEC 8.4) | Adapt: every pli action sits on `Cmd`. |
| A kitty mode can end on any key it does not know | kitty `docs/mapping.rst:363-430` | keyboard map (SPEC 11) | Adapt: the sidebar's focus scope keeps its letter keys inside it and ends on `Esc`. |
| iTerm2's plain hotkey registers through Carbon; a double-tapped modifier needs an event tap and Input Monitoring or Accessibility | iTerm2 `sources/Hotkey/iTermCarbonHotKeyController.m:157`, `sources/Hotkey/iTermEventTap.m:389-400` | keyboard map | Defer: SPEC 14 has no global chord. If one comes, a `Cmd` chord through `RegisterEventHotKey`, which a library maintainer reports raises no permission dialog; Apple's own statement covers only macOS 15.0 refusing Option-only hotkeys. |
| kitty's swap trades the active group with the target and leaves every other group in place | kitty `kitty/window_list.py:808-826` | canvas (SPEC 6.3) | Borrow. |
| WezTerm trades two panes in a fixed tree and gives both PTYs their new sizes at once | wezterm `mux/src/tab.rs:1815-1858` | canvas, motion (SPEC 12.4) | Adapt: geometry stays and contents trade. Reject the immediate resize: the TUI would redraw while the leaf is still moving. |
| kitty holds resize notices to every child through a divider drag and sends the last size once | kitty `kitty/boss.py:3121-3156`, `kitty/window.py:1133-1141` | motion (SPEC 12.4) | Borrow as precedent for one resize at the end. |
| kitty prepares only the active tab's windows for rendering | kitty `kitty/child-monitor.c:940-945` | leaf (SPEC 6.3, 8.3) | Borrow: an off-canvas leaf parses in its helper and draws nothing. |
| kitty's tall layout with a 62 bias is the nearest built-in to the spiral | kitty `docs/layouts.rst:42-84` | canvas (SPEC 5) | Fact: kitty splits the remainder evenly, where pli recurses at 0.618. |
| iTerm2 buries sessions: they keep running in no window, and a buried one can swap in place | https://iterm2.com/documentation-buried-sessions.html; iTerm2 `sources/BuriedSessions/iTermBuriedSessions.m:51-64` | leaf, sidebar (SPEC 11) | Adapt: off-canvas leaves live in the Leaves view, not a menu. |
| OSC 7501 in kitty 0.50 ranks blocked, error, done, working, idle; done and error stay until the window is focused or a key other than a modifier is pressed in it | kitty `kitty/program_status.py:58-63`, `kitty/boss.py:1915-1917` | agent state (SPEC 9.2, 9.3) | Borrow the order and the lifetime. Reject the colored glyph set: hue for state. |
| OSC 7501 in iTerm2 3.7.5 uses the same order; while Claude Code reports, the records drive the display and hook writes only support them | iTerm2 `sources/VT100/iTermProgramStatus.swift:439-446, 509-521` | agent state (SPEC 9.1) | Fact. |
| iTerm2's Session Status lists every session with a colored dot, status text and a jump key, ranked waiting, done, error, working, idle; Snooze moves a row to the bottom and dims it until its status changes | iTerm2 `sources/Toolbelt/ToolStatus.swift:489-530` | sidebar | Reject the dots and the reordering: rows never move under the keys. Read from source only. |
| iTerm2's Claude Code integration installs ten hooks that call `it2` over its API socket; Claude Code rewriting its settings can strip them, and two builds sharing one settings file took each other's entries | iTerm2 `sources/ClaudeCode/ClaudeCodeOnboarding.swift:2102-2115`, `sources/Settings/iTermUserDefaults.h:86-92`, `sources/ClaudeCode/CCStatusHookCommand.swift:52-56` | agent state | Reject: pli never writes Claude's settings (SPEC 15.1). |
| The Cockpit is a floating panel of every Claude Code session, with a composer that sends to several sessions through @ mentions | iTerm2 `sources/ClaudeCode/CockpitWindowController.swift:8-60` | sidebar | Reject: the sidebar is the session list, and broadcast input is a second input path. |
| Badges print large text over a session; triggers match output line by line; Alert on Marks in Offscreen Sessions | https://iterm2.com/documentation-badges.html; https://iterm2.com/documentation-triggers.html; iTerm2 `sources/MainMenu/Base.lproj/MainMenu.xib:955-1010` | label strip, agent state (SPEC 9.3) | Reject badges and output scraping: the label strip carries the name, and scraped text drifts. Adapt the offscreen alert: an off-canvas session that needs you keeps its ring bright in a dimmed row. |
| Notices: WezTerm can suppress them for the focused pane; kitty's OSC 99 can ask for `o=unfocused` or `invisible`, and `a=focus` focuses the source on click; WezTerm notes the app must be code-signed | wezterm `config/src/config.rs:2166-2173`, `wezterm-toast-notification/src/macos.rs:17-18`; kitty `docs/desktop-notifications.rst:102-131` | agent state (open, SPEC 19.10) | Adapt if pli posts: only when pli is not frontmost or the session is off canvas, never for the active leaf, and a click promotes the leaf. Notices come from `pli.app`; a helper outside a bundle cannot post. |
| Every session carries an id in its environment: `KITTY_WINDOW_ID`, `WEZTERM_PANE`, `ITERM_SESSION_ID` | kitty `docs/glossary.rst:168-171`; wezterm `mux/src/domain.rs:482`; iTerm2 `sources/PTYSession/PTYSession.m:3683` | leaf (SPEC 6.2) | Borrow: `PLI_SESSION`. |
| Persistence: WezTerm's mux server keeps a second copy of terminal state; iTerm2's servers hand PTY descriptors back over a socket; kitty restores scrollback text and never reruns a program; tmux hides OSC 7501 from Claude Code | https://iterm2.com/documentation-restoration.html; kitty `docs/sessions.rst:268-319`; https://code.claude.com/docs/en/terminal-config | leaf (SPEC 3, 6.5) | Borrow kitty's rule for reboots: dormant leaves start only when opened. Reject tmux: Claude Code reports no OSC 7501 inside it. |
| WezTerm's `update-status` fires every 1,000 ms per window; iTerm2's git component polls every 2 s | wezterm `wezterm-gui/src/termwindow/mod.rs:2095-2110`; iTerm2 `sources/StatusBar/iTermGitPoller.m:60-65` | sidebar | Reject both timers: pli updates rows on events. |
| kitty's tab title template offers index, title, progress and program status; iTerm2's status bar drops its lowest-priority components first when space runs out | kitty `kitty/options/definition.py:2457-2530`; https://iterm2.com/documentation-status-bar.html | label strip, sidebar (proposed) | Adapt: the label strip holds number, name and mark; a narrow sidebar row drops its counts first and its mark never. |
| All three count scrollback in lines: WezTerm 3,500, kitty 2,000, iTerm2 1,000 | wezterm `config/src/config.rs:1705-1712`; kitty `kitty/options/definition.py:537-548`; iTerm2 `sources/Settings/iTermProfilePreferences.m:1189-1192` | leaf (SPEC 16.3) | Fact: pli counts bytes, 10 MiB per session. |
| kitty arms one main-loop timer for the earliest deadline, and none without one; iTerm2 ticks every idle session once a second | kitty `kitty/child-monitor.c:1676-1706`; iTerm2 `sources/PTYSession/iTermUpdateCadenceController.m:17-20, 141-151` | leaf (SPEC 7.4, 10.2) | Borrow kitty's rule: a timer exists only while its deadline does. Reject the per-session tick: it breaks zero CPU at idle. None of the three publishes an idle figure. |
| None of the three animates a layout change; kitty's shader rules start and stop animation on named events, never tick a static effect, and coalesce several focus changes into one draw | kitty `kitty/tabs.py:1418-1435`, `docs/custom-shaders.rst:120-201, 460-471, 709-713`; wezterm `mux/src/tab.rs:1855-1857` | motion (SPEC 12.2) | Borrow the rules. The values come from the doctrine. |
| Claude Code reads `Cmd-Left` and `Cmd-Right` as line start and end under the kitty keyboard protocol, and its Option shortcuts need Option sent as Meta | https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md (2.1.116); https://code.claude.com/docs/en/terminal-config | keyboard map (SPEC 8.4) | Fact. |

Focus treatment compared:

| App | Inactive panes by default | Active marker | Source |
|---|---|---|---|
| Ghostty | a 30 percent wash of the background color | hollow cursor | ghostty-org/ghostty `src/config/Config.zig:1059-1077` |
| Tern | a translucent veil | no veil | Tern 0.9.18 settings reference |
| WezTerm | saturation 0.9 and brightness 0.8 in the shader | none | wezterm `config/src/config.rs:1902-1908` |
| iTerm2 | every color averaged 40 percent toward gray | tab and pane chrome | iTerm2 `sources/Settings/iTermPreferences.m:138-146`, `sources/ExternalSessionState/iTermColorMap.m:352-361` |
| kitty | none; borders only with two or more windows | `#00ff00` border, 0.5 pt | kitty `kitty/options/definition.py:1781-1800, 1934-1971` |
| Warp | off; the foreground at 10 percent when on | an accent triangle in splits | warpdotdev/warp `app/src/pane_group/pane/view/mod.rs:424-437` |
| Zed | off; a field-color wash when on | tab text brightness | zed-industries/zed `crates/workspace/src/pane_group.rs:1402-1450` |
| pli | none | the accent's 1 pt border (SPEC 15.1) | |

## 8. Linear and Raycast

Linear and Raycast agree on five things. One command surface reaches everything. Every action shows its shortcut wherever it is listed. Ranking learns from use, but exact matches win. Chrome recedes so content leads. Motion is short, sparse, and stops when nothing changes. They differ on hover. Both assume the keyboard is free; in pli the canvas is a terminal, so bare letters, Ctrl chords and Esc belong to the program in the leaf. Neither app was run; Linear's app values come from its website and changelog, and Raycast's geometry from one screenshot.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| One command menu reaches everything, and its groups follow the current view | https://linear.app/changelog/2019-12-18-new-command-menu; https://manual.raycast.com/search-bar | palette (SPEC 13) | Borrow. |
| Ranking runs exact alias, alias prefix, fuzzy title, subtitle and keywords, then frecency; Raycast 2.7 favors complete words and exact titles; Linear ranks an exact command above an issue with the same title | https://manual.raycast.com/search-bar; https://www.raycast.com/changelog; https://linear.app/changelog | palette (SPEC 13) | Borrow: exact prefix first, then fzy's score, then recent use. |
| Frecency as one stored timestamp per item: a 10-day half-life, 100 points per visit, visited items before unvisited ones | raycast/utils `src/useFrecencySorting.ts:15-32, 155-181` | palette (SPEC 13) | Adapt: SPEC's "use in the last 10 days" can be this one number per item, about ten lines with no timer. |
| Learning per query prefix, with a Reset Ranking action | https://www.raycast.com/changelog/macos-v1/1-40-0 | palette | Defer. |
| A fuzzy sensitivity setting with three levels | https://manual.raycast.com/search-bar | palette | Reject: a tuned default does. |
| Shortcuts on every menu row, tooltip and context menu; a missing one is filed as a defect | https://linear.app/changelog/2020-08-26-better-menus-and-view-options; https://linear.app/changelog | palette, sidebar (SPEC 13) | Borrow. |
| A shortcut trainer and a practice mode that turns the pointer off | https://linear.app/changelog | none | Reject: extra parts for a one-person tool. |
| Letter sequences (G then I for the inbox, O then F for favorites) and bare letters on the highlighted row (C creates, X selects) | https://linear.app/docs/inbox; https://linear.app/docs/favorites; https://linear.app/docs/creating-issues | sidebar (SPEC 11) | Adapt: letters act only while the sidebar or palette owns focus, never on the canvas. |
| Raycast moves through lists with `Ctrl-N` and `Ctrl-P` and removes with `Ctrl-X` | https://manual.raycast.com; https://developers.raycast.com (common shortcuts) | palette (proposed), keyboard map | Adapt `Ctrl-N` and `Ctrl-P` inside the palette only. Reject `Ctrl-X`, which belongs to the terminal; nano exits on it. |
| `Esc` clears the query first and closes only an empty one | https://manual.raycast.com | palette (proposed) | Borrow. |
| Highlight is one row and selection is a set; nothing is selected when a list opens | https://linear.app/docs/creating-issues | sidebar (SPEC 11) | Adapt: one cursor, no multiple selection. |
| Hover moves Linear's highlight, on at once and off over 150 ms; Raycast 2 dropped hover highlights because Mac list items do not highlight on hover | https://linear.app/now/quality-wednesdays; https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast | sidebar | Reject hover: a second fill beside the accent row. |
| No pointer cursor on controls | https://linear.app/changelog; https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast | sidebar, palette | Borrow. |
| The sidebar sits a few notches dimmer than content, with fewer separators and fewer, smaller icons | https://linear.app/now/behind-the-latest-design-refresh | sidebar, tokens (SPEC 15) | Borrow. |
| Themes come from three variables in LCH, base, accent and contrast, with the brand hue kept out of the neutrals; the 2026 refresh warmed the grays | https://linear.app/now/how-we-redesigned-the-linear-ui; https://linear.app/now/behind-the-latest-design-refresh | tokens (SPEC 15.1) | Adapt: zero chroma in the base, one accent, contrast as the only knob, which suits an Increase Contrast variant. Reject warm grays: a warm gray is a tint. |
| Status shapes: a dashed ring for backlog, a ring for todo, a half-filled ring for started, a filled disc with a check for done, a filled disc with an X for canceled, each tinted by status | raycast/extensions `extensions/linear/src/helpers/states.ts:12-35` | agent state (SPEC 9.2) | Adapt the shapes without color. Reading risk: a filled disc means done in Linear and working in pli. |
| Linear's agent sessions run pending, active, error, awaitingInput, complete and stale; an agent is "unresponsive" after 10 s and stale after 30 minutes; state should read at a glance | https://linear.app/developers/agent-interaction; https://linear.app/developers/agent-best-practices; https://linear.app/developers/aig | agent state (SPEC 9.2) | Fact: pli maps OSC 7501's five states, and stale has no mark. |
| A pulsing mark for new features became static because the animation cost too much; loading icons were reworked to use less CPU | https://linear.app/changelog | agent state (SPEC 12.2) | Borrow: the ring holds still. |
| An animated tab indicator and an endless 2 s shimmer for working agents | https://linear.app/changelog; Linear website stylesheet, keyframes `agentBorderSweep` | agent state | Reject: a redraw for as long as an agent runs. |
| Content already present does not animate in; sidebar notifications arrive together to cut flicker | https://linear.app/changelog | motion, sidebar (SPEC 12.2) | Borrow: one transaction per burst, and nothing animates at launch. |
| A closing draft animates toward its home in the sidebar | https://linear.app/changelog | motion | Reject the direction: SPEC 12.1 fades a leaf that leaves the canvas. |
| The reduced-animation preference was removed in favor of the system setting | https://linear.app/changelog | motion (SPEC 12.2) | Borrow. |
| Animated digits blurred on displays at 1x until fixed | https://linear.app/changelog | label strip, motion (SPEC 12.3) | Borrow: moving glyphs snap to device pixels at 1x. |
| Empty states tell the truth: an error when too many items match, `0` when nothing matches, and an empty view's action inherits the view's context | https://linear.app/changelog | sidebar, palette | Borrow. |
| Never render an empty list before data arrives; the store guidelines call a flickering empty view a common mistake | https://developers.raycast.com (List, EmptyView, store guidelines) | sidebar (proposed) | Borrow: no flash of "no worktrees" at launch. |
| Fallback commands fill the list when nothing matches; with an empty query, time-sensitive items come first, then favorites, then recent ones | https://manual.raycast.com | palette (proposed) | Adapt: no match offers "New worktree" with the query as its branch; an empty query lists leaves that need you, then favorites, then recent targets. |
| Arguments typed inline in the search bar, up to three | https://manual.raycast.com | palette (proposed) | Adapt: `Cmd-N` takes the branch name in the field, with no form. |
| A footer bar holds the context on the left and the primary action and "Actions" with its keys on the right; toasts live in that bar | https://www.raycast.com/blog/a-fresh-look-and-feel | palette | Defer the footer. Reject floating toasts: an overlay with its own timer. |
| Destructive actions in red | https://manual.raycast.com | git (SPEC 10.3) | Reject: plain words and a typed name instead. |
| Holding `Cmd` reveals number keys | https://manual.raycast.com | label strip | Reject: numbers always show. |
| `Cmd` plus a digit failed on layouts other than U.S. until Linear's 2026-03-12 release; Raycast records hotkeys as physical keys | https://linear.app/changelog/2026-03-12-ui-refresh; https://manual.raycast.com | keyboard map (proposed) | Adapt: match `Cmd-1` to `Cmd-9` by key code. |
| Menu defects worth testing: two fast `Cmd-K` presses closed the menu, navigation is announced to screen readers, and CJK input froze the field | https://linear.app/changelog | palette (SPEC 16.1) | Borrow as tests: a double `Cmd-Shift-P`, VoiceOver, an input method. |
| Raycast 1 was AppKit with custom rows at 200 to 300 MB; Raycast 2 on WebKit and Node runs 350 to 450 MB; SwiftUI was passed over twice, for performance and control; an empty web view costs about 50 MB | https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast; https://www.raycast.com/blog/how-raycast-api-extensions-work | tokens (SPEC 4, 16.3) | Fact: support for AppKit with no SwiftUI on hot paths. |
| Raycast orders its window front at alpha 0 and waits for drawing to finish, so no stale image flashes; animated window resizes stalled its drawing | https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast | leaf, motion (SPEC 6.3, 12.3) | Fact: support for showing a leaf only once its image exists, and for animating snapshots. |
| Extension UI arrives as a tree; Raycast diffs each render against the last and patches only what changed | https://www.raycast.com/blog/how-raycast-api-extensions-work | sidebar (proposed) | Adapt: diff the model and touch only changed rows. |
| Liquid Glass in Raycast 2; custom glass in Linear's mobile app | https://manual.raycast.com; https://linear.app/now/linear-liquid-glass | sidebar, palette | Reject: no blur or translucency. |
| Commands are verb plus noun with no articles; submenu titles end in an ellipsis; the placeholder says what can be searched | https://developers.raycast.com | palette (SPEC 13) | Borrow. |
| Linear's website motion tokens: highlight in at 0 s and out at 0.15 s, quick 0.1 s, regular 0.25 s; dialogs scale from 0.96 over 175 ms | https://static.linear.app/web/_next/static/css/DDy1qB57.css | motion | Fact, website only; the app's values are unconfirmed. The doctrine sets pli's values. |

Sizes compared:

| App | Sidebar or list column | Palette | Rows | Source |
|---|---|---|---|---|
| Ghostty | none | at most 500 pt wide, 5 percent from the top, 48 pt query field | padded 8 pt, 4 pt apart | section 3.1 |
| Zed | 300 px default, 200 to 800 | 544 px wide, at most 384 px tall, 5 rem from the top, 36 px search row | 24 px title line plus padding, computed | zed-industries/zed `crates/picker/src/picker.rs:45-46`, `crates/picker/src/render.rs:107-125` |
| Warp | vertical tabs 248 pt, 200 at least | 640 x 464 pt | 28 pt | section 6 |
| Raycast | action panel 350 pt | window 750 x 475 pt, 64 pt search area | 38 pt list rows, 36 pt action rows | measured from the manual's `mac-core-switchwindows.png`, assumed 2x, unconfirmed |
| Overseer | a plugin panel | none | 13 px text on an 18 px line, rows padded 4 by 8 px | section 5.2 |
| pli | 263 pt on the 14-inch, 373 pt on the QHD display | not yet specified | 24 pt | SPEC 5, 11, 15.3 |

pli's sidebar on the 14-inch is three quarters of one Raycast action panel. A row that carries number, mark, name, branch, dirty mark and counts will be tight there.

## 9. lazygit, GitButler and other git clients

### 9.1 lazygit

Paths are jesseduffield/lazygit at 54cc6af, MIT, release v0.66.3.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Number keys address panels, and the focused panel's border is the only focus mark | `pkg/config/user_config.go:908-910, 1047` | canvas, keyboard map (SPEC 14, 15.1) | Fact: the same rules pli locks. |
| A bottom row lists the focused context's actions; disabled bindings drop out; every hint uses one color, and a second color is allowed only for the key the user is likely to press next | `pkg/gui/options_map.go:32-141` | palette | Reject the row: pli has no spare row. Borrow the one-color rule. |
| "If a keybinding is disabled, give a reason why"; disabled menu items stay listed, struck through; a disabled key answers with "Disabled:" and the reason | `VISION.md:38, 76`; `pkg/gui/context/menu_context.go:175-182`; `pkg/gui/keybindings.go:393-412` | palette (proposed) | Adapt: an action that cannot run stays listed at `textFaint` with its reason. |
| One "New worktree for branch" prompt classifies its input: a local branch is checked out, a remote branch gets a tracking branch, anything else becomes a new branch. A branch another worktree holds is refused, with an offer to switch to that worktree | `pkg/gui/controllers/helpers/worktree_helper.go:59-110`; `pkg/gui/controllers/branches_controller.go:438-450` | git, palette (SPEC 10.3; classification proposed) | Adapt: `Cmd-N` takes one name, and opening a branch held elsewhere opens that worktree's leaf. |
| The prompt restates the plan, for example "New branch '{name}' from '{base}':" | `pkg/i18n/english.go:2229-2234` | palette (proposed) | Borrow: one line before `Return`. |
| `d` opens a three-scope menu (the worktree, the worktree and its branch, or both and the remote branch); the main and current worktrees cannot be removed; force is asked for only after git refuses | `pkg/gui/controllers/helpers/branches_helper.go:234-292`; `pkg/gui/controllers/helpers/worktree_helper.go:122-169` | git (SPEC 10.3) | Adapt: pli states what would be lost before it acts. Two different keys, never one key twice. |
| A worktree's name is the shortest path suffix that tells it apart | `pkg/commands/git_commands/worktree_loader.go:108-114, 202-251` | sidebar (proposed) | Borrow. |
| Branch status: a check mark when in sync, arrows with counts in yellow; a divergence that comes only from a rewritten upstream dims, because it needs no decision | `pkg/gui/presentation/branches.go:208-243` | sidebar (SPEC 10.1) | Borrow the dimming. Reject the arrows and the hues: no arrows, and state is brightness. |
| Files refresh every 10 s, fetches every 60 s, outside ref changes every 2 s | `pkg/config/user_config.go:47-56`; `pkg/gui/background.go:42-80` | git | Reject: pli never polls (SPEC 10.2). |
| One `for-each-ref refs/heads` gives every branch's upstream and counts; `%(ahead-behind:<base>)` gives counts against a base on git 2.41 and later | `pkg/commands/git_commands/branch_loader.go:384-403`; `pkg/commands/git_commands/ahead_behind.go:88-103` | git (SPEC 10.1) | Borrow. |
| "Avoid storing Lazygit-specific session state that could instead be stored in git" | `VISION.md:89` | favorites (SPEC 17) | Borrow: pli stores favorites, the view, the canvas order and session records only. |

### 9.2 GitButler

Paths are gitbutlerapp/gitbutler at 9939b47, FSL-1.1-MIT, ideas only.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| The 0.23 native app runs on GPUI with a libghostty-vt 1.0.1 terminal per checkout and agent status from OSC 7501 or OSC 9;4; OSC 7501 wins when both arrive | `crates/but-tty/Cargo.toml:8, 29-32`; `crates/but-tty/src/vt.rs:120-189, 1466-1489`; https://github.com/gitbutlerapp/gitbutler/releases/tag/release/0.23.2 | agent state (SPEC 9.1) | Fact: pli's nearest neighbor. |
| One mark for several terminals ranks Blocked, Failed, Working, Done, Idle; the picker orders Blocked, Failed, Done, Working, Idle; the overview lists working terminals last, "as it needs nothing until it's done" | `crates/but-tty/src/vt.rs:134-155`; `crates/but-gpui/src/palette.rs:196-238`; `crates/but-gpui/src/navigator/terminals.rs:53-61` | agent state (SPEC 9.3) | Adapt: the queue holds only what needs the user. |
| "A result is no news while the terminal has the keys": Done and Failed return to Idle in the terminal that has focus | `crates/but-tty/src/lib.rs:175-190` | agent state (proposed) | Borrow: a turn that ends in the active leaf while pli is key is born seen. |
| Rows sort when the query or group changes, never when a program's status does, and the overview holds still under the pointer | `crates/but-gpui/src/palette.rs:240-243`; `crates/but-gpui/src/navigator/terminals.rs:177-178` | sidebar (SPEC 11) | Borrow: only a user action reorders rows. |
| Titles and statuses live in a store, so rows never read a terminal; terminals out of sight read and answer their shells but do not draw | `crates/but-gpui/src/state/terminals.rs:131-134, 681-699` | sidebar, leaf (SPEC 6.3) | Borrow. |
| The spinner steps at 10 Hz and only while drawn, because faster drawing kept the window from going idle; pushes pulse on a 1.6 s loop; a new commit gets a faint wash | `crates/but-gpui/src/ui/mod.rs:532-613` | agent state, motion | Reject: pli's marks are static. |
| A count is an icon, a 3 pt gap and an 11 pt number, absent at zero and pressable; ages sit in a column as wide as the longest value | `crates/but-ui-gpui/src/meta_count.rs:7-20`; `crates/but-gpui/src/navigator.rs:394-402, 3343-3410` | sidebar (SPEC 10.1) | Adapt: nothing at zero and fixed slots. Drop the icons, the color and the click targets. |
| The branch shows only when it differs from the worktree's name | `crates/but/src/command/worktree/list.rs:76-82` | sidebar (proposed) | Borrow: it saves width in a narrow sidebar. |
| Delete copy names the loss: the folder goes, with N uncommitted files, and the branch stays; a detached worktree warns that commits no branch holds are lost | `crates/but-gpui/src/navigator/menu.rs:167-211` | git (SPEC 10.3) | Borrow the plain statement of loss. |
| Compare and delete: the prompt records each uncommitted file's path, write time and size, and refuses if anything changed while the question was up, so an agent's edit during the prompt is never lost | `crates/but-gpui/src/navigator/menu.rs:185-188`; `crates/but-gpui/src/backend/worktrees.rs:307-343` | git (proposed) | Borrow: agents write while prompts are open. |
| A dirty refusal offers two ways out: commit in that worktree, or force | `crates/but/src/command/worktree/remove.rs:62-95` | git (SPEC 10.3) | Borrow the copy. |
| A clean worktree untouched for two days folds under an Inactive heading | `crates/but-gpui/src/backend/model.rs:179-197` | sidebar | Defer. |
| Lanes, virtual branches and hunk assignment; Claude Code hooks that mapped sessions to lanes, removed in 0.20.0 | https://docs.gitbutler.com/features/branch-management/virtual-branches; https://github.com/gitbutlerapp/gitbutler/releases/tag/release/0.20.0 | canvas, git | Reject: the worktree is pli's unit, and leaves rank by size. |
| File events gather until three 100 ms ticks of quiet, capped at 60 s; a change to refs, HEAD or the index flushes at the next quiet point; git folders are watched first | `crates/gitbutler-filemonitor/src/file_monitor.rs:23-44`; `crates/gitbutler-filemonitor/src/watch_plan/mod.rs:39-50` | git, sidebar (SPEC 10.2) | Adapt into SPEC's fold timers. On a synthetic repository the worktree fold fired 320 to 345 ms after a git operation. |

### 9.3 Fork, GitHub Desktop, Tower and Sublime Merge

| Client | Detail | Lands in | Verdict |
|---|---|---|---|
| Fork | Worktrees in the sidebar since 2.31; create and delete since 2.41; creation in Quick Launch, its palette, since 2.63; ahead and behind as arrow symbols since 2017 (https://fork.dev/releasenotes) | palette (SPEC 13), sidebar | Borrow creation from the palette. Reject the arrows: pli uses signed figures. |
| GitHub Desktop | One name field derives the path and shows it under the field before commit; the branch field is optional and classified; a second dialog offers force only if git refuses (https://docs.github.com/en/desktop/making-changes-in-a-branch/managing-worktrees-in-github-desktop) | palette (proposed) | Borrow: the palette row shows the derived path before `Return`. |
| Tower 15 | "Fully Merged" means every commit is in the parent branch and the tracked remote branch is gone (https://git-tower.com/blog/tower-mac-15) | git (proposed) | Fact: after a pruning fetch, an upstream that is gone is the mark a squash merge leaves. How Tower treats a squash merge is unconfirmed. |
| Sublime Merge | Worktree management in the locations bar since build 2130, 2026-09-14; its counter glyphs are unconfirmed (https://www.sublimemerge.com/download) | none | Fact. |

### 9.4 Ahead and behind without arrows

Every client that shows these counts draws them with arrows, and git-prompt's terse form uses the greater-than and less-than signs, which read as arrows too. git's own machine format does not.

| Form | Example | For | Against | Verdict |
|---|---|---|---|---|
| Signed figures, git's porcelain v2 form | `+3 −2` | git's own format (git/git `Documentation/git-status.adoc:317`); no legend; the shortest | the same signs mean lines added and removed | Adopted (SPEC 10.1); rows never show line counts, so the signs keep one meaning |
| Position on either side of a fixed slot | `2 · 3` | GitHub's 2010 branch list | needs learning; a lone count is ambiguous | Reject: a lone count is ambiguous |
| Raised and lowered figures | none | no new glyph | weak at 11 pt; untested in a one-row strip | Reject: weak at 11 pt |
| Words | `3 ahead 2 behind` | needs no learning | too wide for the sidebar | Prompts only |
| Verbs | `push 3 pull 2` | names the next action | wide, and reads as buttons | Reject: it reads as buttons |

Rules carried with the form: nothing at zero (GitButler); `+N` at full brightness because it is work at risk, and `−M` dim because it asks for an update, not a decision (lazygit's dimming, proposed). The dirty mark is open: git-prompt's `*` (git/git `contrib/completion/git-prompt.sh`) or a Lucide square-dot, in brightness only.

## 10. Tools for parallel coding agents

Eighteen tools were surveyed. cmux is pli's closest relative and its clearest warning. Paths are prefixed by repository at the commits in section 15.

### 10.1 cmux

manaflow-ai/cmux at b75a975: GPL-3.0-or-later, with BUSL-1.1 server parts. Ideas only.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| A native AppKit terminal on a private libghostty fork: a 2,469-line fork document with 78 sections, 155 pinned archive checksums, 636,832 lines of Swift, and a changelog of idle CPU loops at 88 to 100 percent, several of them SwiftUI update loops | cmux `docs/ghostty-fork.md`, `scripts/ghosttykit-checksums.txt`, `CHANGELOG.md:1272, 1570, 1744, 2470, 3168` | tokens (SPEC 4) | Fact: pli pins upstream libghostty-vt by checksum and keeps SwiftUI off its hot paths. |
| Sidebar rows show branch, pull request status and number, folder, listening ports and the latest notification text | cmux `README.md:150` | sidebar (SPEC 11) | Reject most: pli's rows carry number, mark, name, branch, dirty mark and counts. |
| A compact mode puts one glyph before the title, loudest first; dots draw at 0.6 scale so they read as status, not icons | cmux `Sources/Sidebar/SidebarCompactStatusGlyph.swift:4-49, 178-190` | sidebar (SPEC 9.2) | Adapt: drawn marks smaller than icons. Reject the hues: state is shape and brightness. |
| An optional mode moves a workspace to the top of its tier on agent activity, deferred while the pointer is in the sidebar | cmux `Sources/Sidebar/WorkspaceActivityReorderController.swift:6-12` | sidebar | Reject: rows never move on their own (DEC-2026-10-23-03). |
| A waiting pane gets a 2 pt ring at a 2 pt inset with a 6 pt radius, in the cmux accent, with a glow and a 0.6 s flash | cmux `Sources/Panels/Panel.swift:181-191, 226-284` | canvas | Reject: the accent marks only the active leaf, and glows are out. |
| The running dot pulses opacity from 1.0 to 0.3 over 0.9 s, forever, every dot on one phase | cmux `Sources/Sidebar/SidebarCompactStatusGlyphView.swift:10-11, 168-181` | agent state | Reject: a loop that runs as long as an agent works. |
| `Cmd-Shift-U` jumps to the newest unread, `Ctrl-Cmd-U` marks the current one oldest and moves on, and focusing a pane marks it read | cmux `docs/notifications.md:117-119` | keyboard map (SPEC 9.3) | Adapt: oldest first in each class avoids the starvation the defer key works around. |
| State comes from hooks injected per launch with `--settings`; a builtins-only zsh path spools events without starting a process; Claude Code's own notification channel is turned off | cmux `CLI/CMUXCLI+ClaudeHookSettings.swift:11-94`, `Packages/macOS/CMUXAgentLaunch/Sources/CMUXAgentLaunch/AgentHookSpoolProducer.swift:3-60` | agent state | Fact: careful work around a cost pli avoids by reading OSC 7501. |
| After a focus change cmux reasserts the display id, because a display link started during reparenting can run with no callbacks | cmux `Packages/macOS/CmuxTerminal/Sources/CmuxTerminal/Surface/TerminalSurface+Renderer.swift:36-72` | leaf (proposed) | Borrow, with Aster's rule: rebind pli's display link on a screen change and on wake. |
| A rollback refuses a path whose checkout was replaced, comparing the device and file ids captured at creation | cmux `Sources/ExtensionWorktreePrototype.swift:13-16` | git (proposed) | Borrow for removal. |
| Per-shell git watchers on managed Macs: one user's report of about 160 `sleep` launches a second across 166 panes, and an extrapolated 12 GB an hour of security-agent logs that cmux's own audit could not tie to the watcher | https://github.com/manaflow-ai/cmux/issues/15067; cmux `docs/performance/15067-bash-watcher-churn.md:17-30`, `docs/shell-integration.md:3-8` | git (SPEC 10.2) | Reject shell watchers: pli runs FSEvents streams in the app, one per git folder and worktree root. |
| `Cmd` chords run the app and `Ctrl` chords run surfaces; palette keys such as `Ctrl-P` can be cleared so they reach the terminal | cmux `README.md:177-264` | keyboard map (SPEC 8.4) | Reject `Ctrl` for the app: it belongs to the program in the leaf. |

### 10.2 The field

| Tool | Running | Needs you | Finished, not seen | Idle | Route to the next one | Source |
|---|---|---|---|---|---|---|
| cmux | pulsing gray dot | amber dot, blue ring on the pane | blue dot | gray check | `Cmd-Shift-U`, newest first | cmux `Sources/Sidebar/SidebarCompactStatusGlyph.swift:23-47` |
| Claude Code agent view | animated "Working" | yellow "Needs input", sorted to the top | green "Completed", meaning the task finished | dimmed "Idle" | needs-input rows first; Alt-1 to Alt-9 attach | https://code.claude.com/docs/en/agent-view |
| Codex in the ChatGPT app | Running | Needs input, Blocked | unread in the Activity view | Ready | `Cmd-Option-U` opens Activity | https://learn.chatgpt.com/docs/notifications |
| Paradev, formerly Superset | working | permission | review | none | no jump key | superset-sh/superset `packages/shared/src/agent-status.ts:1-37` |
| Crystal, now Nimbalyst | running | waiting | completed_unviewed | stopped | none found | stravu/crystal `main/src/types/session.ts:6` |
| herdr | working | blocked | done, kept until viewed | idle | a picker filtered by state | herdrdev/herdr `docs/next/website/src/content/docs/agents.mdx:123`, `keyboard.mdx:65` |
| Warp | working | blocked | completed, with a badge until visited | none | `Cmd-Shift-G`, newest first | https://docs.warp.dev/agents/capabilities/agent-notifications/ |
| Vibe Kanban | Running | Needs Attention | a filled dot, filed under Needs Attention | Idle | none | BloopAI/vibe-kanban `packages/ui/src/components/WorkspaceSummary.tsx:152-158` |
| Conductor | working | needs input | unread messages | idle | a jump between chats that need you; key unpublished | https://www.conductor.build/changelog/0.36.4-next-workspace |
| Calyx | working | blocked, with an approval inbox | none: Stop maps to idle | idle | `Cmd-Shift-U`, newest first | yuuichieguchi/Calyx `Calyx/Features/AgentMonitor/AgentStateResolver.swift:1303-1310`, `README.md:149` |
| supacode | busy | awaiting input | none stated | idle | hoists worktrees that need you | supabitapp/supacode `README.md:19-21, 45` |
| Claude Squad | spinner | a string match on one prompt | none | green "Ready" | j and k | smtg-ai/claude-squad `ui/list.go:15-28` |
| Claude desktop app | dots, by cmux's reading only (unconfirmed) | system notification when not viewing | unconfirmed | unconfirmed | no jump key | https://code.claude.com/docs/en/desktop |

Nine tools give a finished turn its own mark: cmux, the agent view, Codex, Paradev, Crystal, herdr, Warp, Conductor and Vibe Kanban. Calyx, Claude Squad and supacode do not, and the Claude desktop app is unconfirmed. The words differ in meaning, so pli defines "needs you" itself: the ring (SPEC 9.2). Two tools bind one key to the next session that needs you, and both take the newest first.

Worktree removal across the field:

| Tool | Behavior | Verdict |
|---|---|---|
| Claude desktop app | worktrees in `<repo>/.claude/worktrees/`; archiving with changes asks "Archive anyway" (https://code.claude.com/docs/en/desktop) | Borrow the ask. |
| Claude Code agent view | deleting a session removes its worktree, uncommitted changes included; `claude rm` keeps a dirty one; unpushed commits are refused once, then discarded on a second delete (https://code.claude.com/docs/en/agent-view) | Reject the second-delete discard: a repeated key must never lose work. |
| Codex | a snapshot before delete; pinned or running chats protected (https://learn.chatgpt.com/docs/environments/git-worktrees) | Borrow the protection of running work. |
| herdr | `git worktree remove` without force first (herdrdev/herdr `src/worktree.rs:175-215`) | Borrow. |
| Claude Squad | `git worktree remove -f`, then deletes the path (smtg-ai/claude-squad `session/git/worktree_ops.go:43-45`) | Reject: no safety check. |
| Vibe Kanban | a 30-minute timer deletes worktrees idle for 72 hours; no dirty check was found (BloopAI/vibe-kanban `crates/local-deployment/src/container.rs:275-317`) | Reject: a timer that deletes work. |

Together the safe ones make data loss take two explicit choices, which is what SPEC 10.3's check and typed name do.

### 10.3 Where agent state can come from

The first pass of this research said Claude Code does not emit OSC 7501. Its claim check found that it does, from 2.1.295, once the terminal answers `OSC 7501 ; ?`, and that a stock Ghostty app surface never answers, so Claude Code sends nothing there. The table carries the correction.

| Source | What it gives | Cost | Failure modes | Verdict |
|---|---|---|---|---|
| OSC 7501 from Claude Code | working, blocked with a kind, done, error, idle, and child records for background work | no process; the helper parses bytes it reads anyway | needs the probe answered; silent inside tmux and in background sessions | Adopted (SPEC 9.1) |
| The PTY's foreground process group, read on output | running or idle for any program | no timer | cannot see waiting | Fallback (SPEC 9.1) |
| Bell, OSC 9 or OSC 777 | a needs-you hint | none | no state words | Fallback (SPEC 9.1) |
| OSC 9;4 progress | working until a turn ends | none | Claude Code sends it only to Ghostty 1.2.0+, iTerm2 3.6.6+ or ConEmu; no word for blocked | Not sent to pli's identity (SPEC 6.2) |
| Claude Code's own desktop notification | a permission prompt after about 6 s without typing; a finished turn after about 60 s without typing | none | late by design | Not sent to pli's identity |
| Command hooks | exact events | a process per event | Esc fires no Stop; settings rewrites strip hooks | Reject: a process per event, blind to an interrupt |
| `http` hooks | exact events, no process | one local request | managed settings can block them | Reject: OSC 7501 covers the need without touching Claude's settings |
| `terminalSequence` hook output | OSC 0, 1, 2, 9, 99, 777 or BEL through Claude's own writes | a process per event | not from async hooks; OSC 7501 not allowed | Reject: a process per event, and no OSC 7501 |
| `claude agents --json` | busy, waiting, idle and what a session waits for | a process per read; the docs say to poll | a research preview | Reject for version 1: a preview read by polling |
| Title glyph | working or idle | none | glyphs changed at 2.1.228; once the probe is answered the title carries no prefix | Reject: no prefix to read under pli's identity |
| Screen manifests | blocked, working, idle | a pattern pass per redraw | drift with each release; herdr fetches updates over the network | Reject: it drifts with each Claude Code release |
| Output hashing | changed or not | tmux and git every 500 ms, and `git add -N .` writes the user's index | wrong by design | Reject: polling that writes the user's index |
| Headless stream-json | exact state | none | not a TUI | Reject: the TUI is the product |

Sources: https://code.claude.com/docs/en/terminal-config; https://code.claude.com/docs/en/hooks; https://code.claude.com/docs/en/settings-reference; https://code.claude.com/docs/en/agent-view; ghostty-org/ghostty `src/termio/stream_handler.zig:383-389` and `include/ghostty/vt/terminal.h:103`; https://www.superlogical.com/rex/docs/build/program-status (revision 0.4); herdrdev/herdr `src/detect/manifests/claude.toml:13`; smtg-ai/claude-squad `app/app.go:954-975`, `session/git/diff.go:28-33`.

Other details worth keeping:

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Paradev treats SessionStart as idle, because it "fires on agent boot when the agent is still idle waiting for input"; its event map calls every Notification a permission, which would label an idle reminder as a permission prompt | superset-sh/superset `packages/host-service/src/events/map-event-type.ts:1-20, 66-76` | agent state | Fact: one more reason to read Claude's own states. |
| Claude Code reports working while background commands, monitors or MCP tasks are awaited, and idle after an interrupt | https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md (2.1.326); Claude Code 2.1.330 bundle | agent state (SPEC 9.2) | Fact: pli gets Warp's "pause, not the end" rule for free. |
| herdr's self-reports carry a rising `--seq`, so a late report cannot overwrite a newer one. Its engine is libghostty-vt, a correction from the claim check. Its audit of ten terminals found the Ctrl-Option family almost unused | herdrdev/herdr `docs/next/website/src/content/docs/add-herdr-support.mdx:49`, `crates/ghostty-vt/Cargo.toml:5`, `docs/next/website/src/content/docs/keyboard.mdx:112` | agent state (SPEC 7.3) | Borrow ordering by sequence: every pli Event carries an epoch and a sequence. |
| Calyx resolves state in a pure function that ranks its sources | yuuichieguchi/Calyx `Calyx/Features/AgentMonitor/AgentStateResolver.swift:16-47` | agent state (SPEC 4) | Adapt: pli's reducer is a pure function, tested over recorded streams. |
| Open Island's hooks "fail open", so agents run on when the app is closed | Octane0411/open-vibe-island `README.md:160` | agent state (SPEC 3) | Fact: pli's helpers keep sessions alive without the app. |
| Imbue dropped one container per agent as confusing and slow | imbue-ai/sculptor `docs/history.md:9-16` | none | Fact: support for worktrees and a real TUI. |
| The agent view peeks with the question and a one-line wait time, and its tab title counts sessions awaiting input | https://code.claude.com/docs/en/agent-view | agent state | Fact: pli should not duplicate Claude's own list. |

## 11. Teenage Engineering and Braun under Dieter Rams

Braun under Rams and Teenage Engineering both spend color on one function at a time and carry everything else in grey, shape, position and number. pli's visual system sits in that line. Product facts come from museum records and maker guides; where a finding comes from reading a photograph, it says so. Museum photographs are linked, never committed.

### 11.1 Precedents

| Product | What it does | What pli takes | Source |
|---|---|---|---|
| Braun works chart for audio controls, c. 1965 | Four hues name function families. Light grey marks more important keys and platinum grey subordinate ones. Black takes the controls you turn. | Brightness carries hierarchy; the hues are dropped | https://rams-foundation.org/magazine/texts/colors/ (chart transcribed from the photograph) |
| regie 500 (1968) | The FM key and its scale digits share one color | The active leaf's border, label text and sidebar row share the accent because they are one object | same |
| TS 45, TG 60, L 450 (1962 to 1964) | Grey controls and one green switch; codes held across products made each new one quick to learn | One mark vocabulary across label strip, sidebar and palette | https://designmuseum.org/designers/dieter-rams |
| Studio 1000 (1965), audio 308 | Black housings got larger controls, and color assigned sparingly hits harder on black | A small accent suffices on a dark field; marks size up on dark | Design Museum; rams foundation |
| ET 22 (1976), ET 66 (1987) | Yellow on one key, equals, the most used function, with a dark legend; power on is green over a filled dot and off is red over an open ring (read from the photograph) | One accent on the most used object; field-color text on the accent; a filled dot and a ring | https://collections.vam.ac.uk/item/O1360553; https://sammlung-digital.museumangewandtekunst.de/detailpage/collection/8aaba9e5-2b9b-47ac-b304-11074467d180 |
| T 1000 world receiver (1963) | A flap hides the complex panel and holds the manual | Settings, help and the keyboard map each sit behind one key | https://collections.vam.ac.uk/item/O168288 |
| SK 4 (1956) | Controls sit beside the turntable under a clear lid | The label strip sits on its own leaf | https://www.metmuseum.org/art/collection/search/491975 |
| DIN 6164 card, c. 1980 | Braun chose its blacks by darkness step on a perceptual scale | Greys in perceptual steps | rams foundation, second image |
| OP-1 | Four encoder colors bind each control to its screen element; dimmed hues mark the shifted layer | Brightness as a second layer; reject the four hues | https://teenage.engineering/guides/op-1/original/layout |
| OP-1 field | Gray keys are drawn for context, not active | Dim means present but not active, as off-canvas rows are | https://teenage.engineering/guides/op-1 |
| OP-XY | Grayscale graphics with bright red only for recording and parameter locks; encoders from dark grey to white; the selected numbered track lights red; power-on restores the last track as it was left | The closest precedent: grey, one hue for one meaning, the selected number lit, restore as left | https://teenage.engineering/products/op-xy; https://teenage.engineering/guides/op-xy/layout |
| EP-133 K.O. II | 66 fixed icons, each lit while its state holds | The label strip as fixed slots | https://teenage.engineering/guides/ep-133/screen |
| TP-7 | A spinning reel shows a recording | Reject: motion as state would redraw for hours | https://teenage.engineering/products/tp-7 |
| TX-6 | Three knob colors become three glyph shapes on a monochrome screen; selection inverts; the display sleeps when unused | Shape carries what color did; inversion only in the active row fill; nothing draws at rest | https://teenage.engineering/products/tx-6; https://assets.teenage.engineering/_img/626279f67385f60004035dfa_original.pdf |
| CM-15 | One LED in three hues and three tempos | Reject: fails without color vision and needs a timer | https://assets.teenage.engineering/_img/644b94ae79e0d96e7a22345e_original.pdf |
| teenage.engineering stylesheet | `--te-orange` #f05a24 sits Delta E 2000 3.6 from pli's accent; `--te-black` #0f0e12 carries a blue cast | Fact: pli's accent reads as TE orange. Reject the tinted black | https://teenage.engineering/assets/root.CjpT3LAa.css |

TE's arc runs from four encoder colors on the OP-1 to grayscale and one red on the OP-XY. It has moved toward pli's position. No primary source shows TE naming Braun or Rams as an influence; the lineage is inference.

### 11.2 Rules for pli

| Rule | Test | Lands in |
|---|---|---|
| One accent, one object: the active leaf's 1 pt border, its label text and its sidebar row fill, nothing else. No orange, red, yellow or brown anywhere else in chrome | Every chrome pixel within Delta E 2000 10 of #E8590C lies inside those three regions | tokens, canvas, sidebar (SPEC 15.1) |
| The accent is structure. It is never a small mark inside or touching the grid, because Claude Code paints a near-orange inside every leaf: `rgb(215,119,87)`, Delta E 10.1 from the accent, read from the 2.1.330 bundle | A desaturated capture of four Claude leaves still shows the active leaf by border, slot and label | canvas, label strip (SPEC 15.1, open 19.6) |
| Text on the accent takes the field color. White fails at 3.58 to 1; #111111 measures 5.27 to 1 | Every glyph on the fill clears 4.5 to 1 | sidebar (SPEC 11, 15.1) |
| Only the active leaf has a stroke; it also differs by slot and size, two cues that need no color | A desaturated capture identifies it at a glance | canvas (SPEC 15.1) |
| Marks put shape first and brightness second, with no hue and no motion, and size up on a dark field | A desaturated, blurred capture separates every mark; at 1x the ring's hole is at least 3 px, which the 6 pt ring with a 1.5 pt stroke meets; no draws while states hold | label strip, sidebar (SPEC 9.2) |
| Greys step evenly in perceptual lightness | Adjacent text steps differ by equal L* within 1, and every text step clears 4.5 to 1 | tokens (SPEC 15.1; see section 14) |
| One weight per family in chrome; a program's bold in the grid is its own text | A type audit finds one weight per family | tokens (SPEC 15.2) |
| The label strip is a segment display: fixed slots for number, name and mark, no fill and no divider | Cycling a session's state damages only the mark slot; a long name never shifts the mark | label strip (SPEC 5, 15.3) |
| The leaf number is the slot and the key | After any run of swaps, row position, number and shortcut digit agree | label strip, sidebar, keyboard map (SPEC 11, 14) |
| One mark vocabulary in label strips, sidebar rows and the palette | One definition per mark, referenced everywhere | tokens |
| Complexity behind one cover: no hint text, tips or onboarding on a working canvas | A capture of a working canvas holds no instructional text | palette, canvas (SPEC 13) |
| Chrome at rest draws nothing | 60 s with no input and no output: zero chrome draws | tokens (SPEC 16.3) |
| Honest state: a mark only from a named source, and never waiting inferred from silence | A plain shell never shows a ring through a minute of idle | agent state (SPEC 9.1) |
| Restore as left, and start in one press | Relaunch shows the same arrangement; from an empty canvas one key opens a session | leaf, keyboard map (SPEC 6.5, 14, 17) |
| No identity color per leaf and no green or red for state | The token set holds one chromatic value | tokens (SPEC 15.1) |
| Counts as calculator numbers: signed figures, nothing at zero | No arrow glyph anywhere in chrome | sidebar (SPEC 10.1) |
| Docs as field guides: decimal sections, and a keyboard map that opens with a notation legend for press, combination, sequence and hold | The keyboard map defines its notation before its first entry | keyboard map (proposed) |

### 11.3 The ten principles

Rams' ten principles are shared by Vitsoe under CC BY-NC-ND 4.0 (https://www.vitsoe.com/us/about/good-design). This page cites them by number and writes pli's rules in its own words.

| No. | pli rule | Test |
|---|---|---|
| 1, innovative | The spiral canvas exists for many sessions; every new element answers a named need | each element cites its need in SPEC |
| 2, useful | Chrome shows leaves, numbers, state and git facts, and nothing else | a chrome inventory names a job for each element |
| 3, aesthetic | Only well-made objects count, at 1x and at 2x | captures at both scales |
| 4, understandable | Number equals slot equals key; one accent equals active | a new user names the active leaf and its key at one glance |
| 5, unobtrusive | Neutral, restrained chrome; the terminal content is the work | chrome other than the accent stays on the grey ramp |
| 6, honest | Marks only from a named source; performance claims only from measurement | a plain shell shows no ring |
| 7, long-lasting | No blur, glow, gradient or trend effect | the token set holds none |
| 8, thorough | Every mark checked on both displays | contrast and ring holes measured on each token change |
| 9, environmentally friendly | Zero CPU at idle, drawing on damage, capped scrollback | the SPEC 16.3 budget |
| 10, as little design as possible | One accent, four mark forms, a short grey ramp, two sizes per family | the token count stays there |

## 12. Native craft

macOS itself sets several of pli's interface rules: full screen around the notch, text at 1x, system type, accessibility settings and the new system materials. Apple pages are cited by URL. Measured display facts belong to the two target displays in SPEC 1.

| Detail | Source | Lands in | Verdict |
|---|---|---|---|
| Native full screen places a window's contents inside the safe area with no app code: 1800 x 1131 pt on the 14-inch at 1800 x 1169 | https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets | canvas (SPEC 1, 5) | Borrow. The 38 pt inset needs one runtime read to confirm. |
| Drawing beside the notch needs a custom full screen, and the strip there is two 790 pt pieces split by a 220 pt notch | https://developer.apple.com/documentation/appkit/nsscreen/auxiliarytopleftarea-uglc; ghostty-org/ghostty `src/config/Config.zig:3365-3394` | canvas | Reject: no leaf fits there, and pli would lose the system's Space and menu bar handling. |
| `NSPrefersDisplaySafeAreaCompatibilityMode` set to false after an audit removes Finder's compatibility checkbox and the shrink it applies | https://developer.apple.com/documentation/bundleresources/information-property-list/nsprefersdisplaysafeareacompatibilitymode | canvas (proposed) | Borrow. |
| The 14-inch's 1800 x 1169 mode resamples at 0.84 physical pixels per backing pixel, so a one-pixel line draws soft | https://support.apple.com/guide/mac-help/change-your-displays-resolution-mchl86d72b76/mac | canvas, tokens (SPEC 5) | Adopted: leaves sit 1 pt apart. |
| On a display without a notch, the menu bar likely stays visible in full screen and costs about one row per leaf | https://support.apple.com/guide/mac-help/mchlad96d366/mac | canvas (SPEC 5) | Fact, likely; unmeasured on the QHD display. |
| The family "SF Mono" is not registered on macOS 27; the system copy hides under a dotted name, and `NSFont.monospacedSystemFont` reaches it. The downloadable SF Mono's license allows only mockups and forbids embedding | https://developer.apple.com/fonts/; https://developer.apple.com/design/human-interface-guidelines/typography | leaf, tokens (SPEC 8.2) | Adopted. Reject bundling a font file: the license forbids it. |
| 13 pt is where SF Mono's 0.618 em advance lands nearest a whole pixel at both scales; 12 pt at 1x squeezes each column by 5.6 percent | ghostty-org/ghostty `src/font/face/coretext.zig:773-805`; `src/font/Metrics.zig:265-266` | tokens (SPEC 15.2) | Adopted. |
| At 1x, SF Mono's one-pixel stems often straddle two pixels; font smoothing thickens them | ghostty-org/ghostty `src/font/face/coretext.zig:478-508` | leaf (SPEC 8.2) | Adopted: smoothing on at 1x and off at 2x. The strength is an eye test, and the coverage figures are unconfirmed. |
| The QHD display is a QD-OLED panel at up to 180 Hz, which leaves 5.6 ms per refresh during a swap; static chrome sits still on it for hours | https://pcmonitors.info/samsung/samsung-odyssey-oled-g50sf-g5-180hz-qhd-qd-oled/; https://www.notebookcheck.net/Odyssey-OLED-G50SF-Samsung-releases-affordable-OLED-gaming-monitor-with-unusual-panel.1142693.0.html | tokens, motion (proposed) | Adopt: keep static marks dim, and test for retention. |
| macOS text defaults to 13 pt and bottoms out at 10 pt; text up to 17 pt needs 4.5 to 1; New York reaches AppKit through `NSFontDescriptor.SystemDesign.serif`; system fonts are never embedded | https://developer.apple.com/design/human-interface-guidelines/typography; https://developer.apple.com/design/human-interface-guidelines/accessibility; https://developer.apple.com/documentation/appkit/nsfontdescriptor/systemdesign/serif | tokens (SPEC 15.2) | Fact. |
| Reduce Motion, Increase Contrast, Reduce Transparency and Differentiate Without Color, with one change notification | https://developer.apple.com/documentation/appkit/nsworkspace/accessibilitydisplayshouldreducemotion | motion, tokens (SPEC 12.2; the rest proposed) | Adopt: one observer, no polling. Under Increase Contrast, brighter faint text, idle dot and gaps, and a heavier active border. |
| Standard sidebars, menus and popovers take Liquid Glass on the current SDK, with no opt-out when building for macOS 27 | https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass | sidebar, palette (SPEC 11) | Fact: pli's sidebar and palette are its own opaque views. Context menus stay system drawn, glass included. |
| Ghostty exposes a terminal to VoiceOver as one text area whose value is the whole scrollback, cached for 500 ms, and announces nothing | ghostty-org/ghostty `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:245-324, 2350-2500` | leaf (proposed) | Adapt: each leaf is a group labeled by number, name and state in words, holding a text area with the viewport's text; a swap posts a layout change; a session that starts needing the user posts an announcement; sidebar rows say their marks in words. |
| Claude Code's screen reader mode is opt-in and does not follow VoiceOver | https://code.claude.com/docs/en/accessibility | leaf | Fact. |
| SF Mono lacks Claude Code's status symbols. Core Text's default fallback draws U+23FA, U+2714, U+26A0 and U+2733 as color emoji, and draws U+23BF from a Japanese face 24 px wide in a 16 px cell | ghostty-org/ghostty `src/font/CodepointResolver.zig:147-200`; probes on the system fonts | leaf (SPEC 8.2) | Adopted: a fallback that honors text presentation. Fitting each fallback glyph to its cell is proposed; a sprite for U+23BF is open. |
| Box drawing, blocks and powerline shapes draw as pixel-grid sprites; Claude Code's prompt box appears to use the rounded corners U+256D to U+2570 (unconfirmed) | ghostty-org/ghostty `src/font/sprite/draw/box.zig:399-800`, `src/font/sprite/draw/common.zig:25-50` | leaf (SPEC 8.2) | Adopted. Curves draw with Core Graphics; z2d is MPL-2.0 and never ported. |
| Shift bypasses mouse capture to select; the wheel goes to reports, then alternate scroll, then the viewport; Option-drag selects a rectangle | ghostty-org/ghostty `src/Surface.zig:3584-3720`, `src/surface_mouse.zig:98-103` | leaf (SPEC 8.4) | Borrow. |
| `Cmd`-click opens an OSC 8 target from the mirror terminal even while the program captures the mouse. Claude Code's fullscreen view opens links on a plain click only in Ghostty and Warp | libghostty-vt `include/ghostty/vt/grid_ref.h:184-232`; https://code.claude.com/docs/en/fullscreen | leaf (SPEC 8.4) | Adopted. Finding plain URLs only while `Cmd` is down is proposed. |
| `Cmd-C` copies a pli selection or passes to the leaf; `Cmd-K` clears scrollback on the primary screen | ghostty-org/ghostty `src/config/Config.zig:6699-6716`; https://code.claude.com/docs/en/fullscreen | keyboard map (proposed against SPEC 14) | Adapt. |
| Ghostty's text editing map for shells: `Cmd-Left` sends 0x01, `Cmd-Right` 0x05, `Cmd-Backspace` 0x15, `Option-Left` ESC b, `Option-Right` ESC f | ghostty-org/ghostty `src/config/Config.zig:7384-7412` | keyboard map (proposed) | Borrow for shell leaves: zsh does not read the kitty forms. |
| The helper and the mirror take default colors and palette from one token set, so a program's color queries describe what pli draws, and a dark-mode query answers dark | libghostty-vt `include/ghostty/vt/terminal.h:2094-2173` | tokens (proposed) | Adopt. |
| Claude Code's native installer runs from a versioned file, so the kernel's process name reads as a version such as 2.1.330 | `ps -o ucomm` against Claude Code 2.1.330 | leaf (SPEC 6.4) | Fact: the close prompt names a program from its executable path, not its kernel name. |
| Under SPEC 6.2's `$SHELL -l -c` launch line Claude's process group is orphaned, and macOS discards the stop request, so `Ctrl-Z` would strand Claude out of raw mode | a stand-in program run through a PTY; Claude Code 2.1.330 bundle | leaf, keyboard map (SPEC 6.2) | Fact, unconfirmed with real Claude. The fix is open. |

## 13. Frontier concepts, ranked

The ground moved in autumn 2026. Claude Code reports its own state in band through OSC 7501, and libghostty-vt answers the probe when the embedder installs a callback. Reading those records in the helper is the substrate for everything below, and SPEC 9.1 adopts it. Only one terminal may answer the probe; if pli ever set the callback in the app's mirror as well, Claude Code would get two replies (SPEC 7.4).

| Rank | Concept | In SPEC 0.2 | Test |
|---|---|---|---|
| 1 | An attention queue ordered by blocking cost, with a jump back that reverses the swap | Adopted (SPEC 9.3) | Replay a synthetic six-session trace through newest-first, oldest-first and class-first orders. Keep class-first if it cuts mean blocked time on permission waits by a third or more and raises the worst done wait by under 2 minutes. |
| 2 | A waiting cue that appears once, timed to a breakpoint in the active leaf: `Return`, a typing pause, a swap, or pli becoming key, with a cap on the wait | Partly: the ring appears in one 150 ms mark transition and then holds (SPEC 12.1, 12.2); the breakpoint timing is proposed | With a scripted typist, compare an immediate onset, a breakpoint onset and no motion. Keep the breakpoint onset if time to the jump key stays within 20 percent while pauses mid-word fall. |
| 3 | A record peek on a held chord: state, kind, title, message and time in state, computed when it opens; release and nothing changed | Proposed. The chord must avoid Claude Code's Option shortcuts, and it is held, never toggled | Count swaps per hour with and without peek. Keystrokes into the wrong session stay at zero. |
| 4 | A time-to-attention log per session, with a fan-out report printed into a leaf | Proposed | After a week, the fan-out estimate agrees with the leaf cap within one leaf, or the cap changes. |
| 5 | A quick diff: one key opens the worktree's diff since its branch point in a pager, inside an ordinary leaf | Proposed | Time from ring to the first diff line stays under 300 ms on a 200-file worktree, with no process left after the pager exits. |

The research behind the ranking:

| Finding | Source | Meaning for pli |
|---|---|---|
| Alert-driven diversions took about 10 minutes, and 27 percent of suspended tasks took over 2 hours to resume; windows mostly hidden were resumed later | Iqbal and Horvitz, CHI 2007, https://www.erichorvitz.com/CHI_2007_Iqbal_Horvitz.pdf | Waiting rows stay at full brightness, off canvas included (SPEC 9.3) |
| Cues around an interruption shorten the time to resume | Altmann and Trafton, Cognitive Science 26 (2002), https://www.interruptions.net/literature/Altmann-CogSci02.pdf | Jump back restores the exact layout (SPEC 9.3) |
| Negotiated interruption performed best of four ways to coordinate it | McFarlane, Human-Computer Interaction 17 (2002), https://interruptions.net/literature/McFarlane-HCI02_1.pdf | A ring and a key; no modal, no stolen focus |
| Alerts deferred to breakpoints lowered frustration and reaction time (read at abstract level) | Iqbal and Bailey, CHI 2008, DOI 10.1145/1357054.1357070 | Concept 2 |
| An abrupt onset captures attention where luminance and hue steps do not (read at abstract level) | Jonides and Yantis, Perception and Psychophysics 43 (1988), DOI 10.3758/BF03208805 | The ring's appearance carries the cue, not a brightness step |
| Simple motion is detected better than color and shape codes in the periphery, and some motions irritate (read at abstract level) | Bartram, Ware and Calvert, IJHCS 58 (2003), https://www.interruptions.net/literature/Bartram-IJHCS03.pdf | One small motion at onset, then still |
| Notifications range over five levels, from ignore to demand action | Matthews et al., UIST 2004, DOI 10.1145/1029632.1029676 | Working is change blind; blocked, done and error make aware; pli never demands action |
| Modes the user holds prevent mode errors better than latched ones | Sellen, Kurtenbach and Buxton, Human-Computer Interaction 7 (1992), https://billbuxton.com/ModeErrors.html | The peek is held |
| Weighted shortest processing time first minimizes weighted completion time (citation checked, content not reread) | Smith, Naval Research Logistics Quarterly 3 (1956), DOI 10.1002/nav.3800030106 | A quick permission answer goes before a long review |
| Fan-out is activity time over interaction time | Olsen and Wood, CHI 2004, https://hci.rwth-aachen.de/materials/conferences/CHI2004/1p231.pdf | Concept 4 |
| Wait times cut predicted operator capacity by up to 67 percent (read at abstract level) | Cummings and Mitchell, IEEE SMC-A 38 (2008), https://dspace.mit.edu/handle/1721.1/90280 | Queue order is capacity, not polish |
| People who chose when to check email rated their day more productive than people driven by notifications | Mark, Iqbal, Czerwinski et al., CHI 2016, https://microsoft.com/en-us/research/?p=238239 | Breakpoints over pushes |
| Batching phone notifications three times a day helped; hourly batching did little | Fitz, Kushlev et al., Computers in Human Behavior 101 (2019), https://scholars.duke.edu/publication/1402953 | Fixed batches suit email, not a blocked agent |
| 11 of 16 developers missed agent status changes; a shared dashboard raised awareness and throughput but not verification (preprint) | Long et al., "ParallelPilot", arXiv 2609.33113, https://arxiv.org/html/2609.33113v1 | The path from status to code is one key |
| The median wait for the next human message was about 86 s (Claude 120 s), the 90th percentile about 15 minutes, and human idle about 90 percent of a Claude session's wall clock | SyFI TraceLab, https://tracelab.cs.washington.edu/exp/human_in_the_loop/human_input_wait | Time to attention is the number to move |

Practice points the same way. The creator of Claude Code runs five Claudes in numbered terminal tabs with a notification when one needs input (https://threadreaderapp.com/thread/2007179832300581177.html). Simon Willison can review and land one significant change at a time (https://simonwillison.net/2025/Oct/5/parallel-coding-agents/). Mitchell Hashimoto turns agent desktop notifications off and checks in at natural breaks (https://mitchellh.com/writing/my-ai-adoption-journey).

Rejected and deferred:

| Concept | Verdict |
|---|---|
| An overview grid of every session | Reject for version 1: the Leaves view lists every session, a live grid needs renderers off canvas, and TUI thumbnails are unreadable |
| Answering prompts from the sidebar | Reject for version 1: a second input path, where promote, answer and jump back cost about three keys |
| Fixed-time batching of attention | Reject: a blocked agent loses time every minute |
| Spinners for running | Reject: the state that needs nobody becomes the loudest |
| Summaries written by a model inside pli | Reject: show the title and message Claude Code writes itself |
| A screen peek of a leaf's last rows | Defer: a TUI laid out at its PTY width does not reflow into an overlay |
| A since-you-left marker in scrollback | Defer: it helps only main-screen scrollback, and Claude Code's fullscreen view draws on the alternate screen |
| Selecting one command's output | Defer: first-party code over libghostty-vt's cell semantics |
| Jumping between shell prompts through OSC 133 | Defer: pli's renderer needs first-party code over libghostty-vt's prompt marks, and Claude Code emits no OSC 133 per turn (https://github.com/anthropics/claude-code/issues/26235) |
| A long shell command that ends in a leaf that is not active joins the queue as done or error, and clears on focus | Proposed |
| A Dock badge that counts the queue; banners off by default, and when on, only while pli is not frontmost, rate limited per session, naming the session | Open (SPEC 19.10): the badge is system red and needs notification permission, one bounce needs none, and only `pli.app` can post |

## 14. Gaps

What the research did not cover in concrete detail, or left unsettled:

- **WezTerm, kitty and iTerm2.** Density, spacing, row heights and empty states were not read for any of the three. iTerm2's Session Status tool and Cockpit were read from source only and never seen running; whether Session Status has a "next waiting" chord is unknown, since its menu file has none. Whether iTerm2 animates a relayout was not checked. None of the three publishes idle CPU or memory figures.
- **Linear and Raycast.** Linear's app row heights, list type size and menu motion are unconfirmed; only website tokens exist. The delay Linear allows between the two keys of a sequence is unpublished. Raycast's geometry comes from one screenshot assumed to be 2x, and its motion durations and root search scorer are unpublished.
- **Zed and Tern.** Zed's row heights are computed, not measured. Tern's row metrics, exact keymap pairings, how it derives `busy` from OSC 9;4, and its idle CPU are unknown.
- **Other clients and tools.** Tower's and Sublime Merge's ahead and behind glyphs, and Tower's handling of squash merges. The Claude desktop app's sidebar marks, known only through cmux's reading. Conductor's stack. Sculptor's status marks.
- **Claude Code, live.** The walk of OSC 7501 reports under pli's identity is owed: whether Claude sends `kind=question` and `kind=auth`, whether `/clear` reports idle, and the delay between a visible change and its report. Also owed: `Ctrl-Z` under the launch line, whether Claude emits OSC 8 for file paths, which screens use which status glyph, and whether its orange appears beyond the spinner and brand marks. A disabled path in 2.1.330 would paint the fullscreen field `#1f1f1e` through OSC 11; if a later version turns it on, a leaf takes that background unless pli ignores program changes to the default background.
- **Motion in the window server.** Hitches over 100 swaps, buffer contention at 120 Hz, how the reveal reads at 120 Hz and on the 1x display, and how the one frame of a landed snapshot before the reveal reads under the resize at the end.
- **Native.** The 38 pt inset, the QHD display's menu bar height under macOS 27, thickening coverage at 1x, and an OLED retention test.
- **Accessibility.** SPEC 0.2 does not specify a VoiceOver structure or an Increase Contrast token set, and no screen reader run has happened.
- **Tokens.** SPEC 15.1's text steps sit at L* 52.0, 63.6 and 86.7, so the even-ramp test in section 11.2 is not met yet. SPEC 11 quotes 5.5 to 1 for text on the accent; that figure belongs to #0A0A0B, and the `onAccent` token #111111 measures 5.27 to 1, which still passes. Search matches need a mark without a tinted fill: a neutral fill shared with selection, a brighter neutral for the current match, or an underline.
- **Icons.** With Lucide's stock 24 size, the asset compiler stores 24 and 48 px rasters and a vector; rewriting the SVG size to 12 gives renditions exact at 2x and close at 1x. About half of the axis-aligned strokes sit on even coordinates and split across two pixels at 12 pt on 1x, so the icons pli uses may need hand-fitted 1x variants. Which rendition AppKit picks at draw time is untested.
- **Seams the spec leaves open.** SPEC 12.3 anchors the frozen image at its top left while 12.4 anchors it at the edge nearer the cursor. The research disagrees on whether child records for background tasks change a leaf's mark: the frontier reading says never, the identity reading lets the most urgent record win. A born-seen rule for a turn that ends in the active leaf. Which counts `+N` and `−M` carry (against the upstream, against the base, or commits on no remote) and when pli fetches. The dirty mark's glyph. Whether the accent border shows when one leaf fills the canvas. The empty canvas copy and the keys it lists. The palette's geometry, its empty list, its no-match fallback, a two-stage `Esc`, and `Ctrl-N` and `Ctrl-P`. The label strip's name width.

## 15. Sources

Repositories and the commits read. Paths in the tables resolve at these commits.

| Repository | Commit or version | License | Sections |
|---|---|---|---|
| ghostty-org/ghostty | v1.4.0 (83fb956), main (9ad3c42); libghostty-vt tag vt-1.0.1 (108cacb) | MIT | 3, 10, 12 |
| supabitapp/supacode | 0043f0d | FSL-1.1-ALv2 | 3, 10 |
| vestaterm/Vesta | f310a3f | MIT | 3 |
| yuuichieguchi/Calyx | 2dfb7a4 | MIT | 3, 10 |
| dedene/zentty | 8e95873 | GPL-3.0 | 3 |
| rambocode/aster | 2899a6d | MIT | 3 |
| umputun/agterm | 9fdf74c | MIT | 3 |
| snowztech/farol | 0a8385f | MIT | 3 |
| g960059/agtmux-term | 3296041 | none found | 3 |
| BarutSRB/OmniWM | 7291cb4 | GPL-2.0 | 3 |
| 10xChengTu/Mux0 | 1712937 | source available | 3 |
| vaayne/mori | ff206ee | MIT | 3 |
| SunRunAway/vertty | 187fcf9 | none found | 3 |
| muxy-app/muxy | b051b86 | Apache-2.0 | 3 |
| zed-industries/zed | 2f808b3 | GPL-3.0 UI crates; Apache-2.0 gpui | 4 |
| stencil-hq/tern-sdk | read 2026-11-20 | MIT | 5 |
| mmnavarr/overseer | 2.4.3 | MIT | 5 |
| max-sixty/worktrunk | 5a38af8 | not recorded | 5 |
| warpdotdev/warp | f2ca97a | AGPL-3.0; MIT UI crates | 6 |
| warpdotdev/docs | 5aea356 | not recorded | 6 |
| warpdotdev/claude-code-warp | b32182f | MIT | 6 |
| wezterm/wezterm | ee6f304 | MIT | 7 |
| kovidgoyal/kitty | 2a0f5a6 | GPL-3.0 | 7 |
| gnachman/iTerm2 | b66b3b9 | GPL-2.0-or-later | 7 |
| raycast/extensions | ce8f05c | MIT | 8 |
| raycast/utils | 0d3bbcf | MIT | 8 |
| jesseduffield/lazygit | 54cc6af | MIT | 9 |
| gitbutlerapp/gitbutler | 9939b47 | FSL-1.1-MIT | 9 |
| git/git | v2.54.0 | GPL-2.0 | 9 |
| manaflow-ai/cmux | b75a975 | GPL-3.0-or-later; BUSL-1.1 server parts | 10 |
| superset-sh/superset | 456ae3b | MIT | 10 |
| stravu/crystal | 1e18e0b | MIT | 10 |
| herdrdev/herdr | e8d7d97 | Apache-2.0 | 10 |
| smtg-ai/claude-squad | 070eb93 | AGPL-3.0 | 10 |
| BloopAI/vibe-kanban | 3f095f0 | Apache-2.0 | 10 |
| imbue-ai/sculptor | 60a91f6 | MIT | 10 |
| Octane0411/open-vibe-island | 344ceaa | GPL-3.0 | 10 |

Claude Code: the changelog on main with 2.1.330 at its top (https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md), the documentation at https://code.claude.com/docs/en/, and the shipped 2.1.330 bundle, read only. The Program Status Protocol: revision 0.4 of 2026-10-10 at https://www.superlogical.com/rex/docs/build/program-status. Every other web source appears inline with its URL.
