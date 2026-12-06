# Handoff: the 0.3 interface (ui-0.3)

ui-0.3 is ui-base with the four tracks merged in this order: ui-theme, ui-canvas, ui-sidebar and ui-commands. origin/main was already inside every track, so the last merge of main changed nothing. The per-track files are docs/handoff-ui-theme.md, docs/handoff-ui-canvas.md, docs/handoff-ui-sidebar.md and docs/handoff-ui-commands.md. Read those for what each track built; this file covers how they fit together and what the integration changed.

## Merge decisions

SessionManager.swift conflicted twice, on the two lines that held the favorites and the sidebar view. The sidebar needs both internal, the commands track kept them private, and the theme track had changed neither. The merge keeps them internal. The commands track's paletteUse and setPaletteUse stay, because the palette recency lives in the state file as PaletteUse.

AppController keeps the sidebar's connect line and the commands track's observation. The sidebar registers the commands it owns under the IDs the commands track left disabled, so the menu and palette pick them up.

CommandCatalog now lists the commands that arrived after the keyboard contract was written: Move to Folder, Rename Folder and Ungroup from the sidebar (palette only, as SPEC 11.2 says), and Match System, Graphite and Day from the theme track (View menu). The contract tests read the catalog, so the registry and the catalog agree, and a keyless command must be palette only or sit on a menu.

## What the integration added

Whole-window captures with the real sidebar. CanvasCapture.render takes an optional SidebarScene and places that scene's card where the empty card was. pli-capture now writes every window scene, and the palette, over the Frames sidebar, with the Frames view, a hovered folder with frames 2 and 3 lifted, and the Worktrees view, in both palettes.

Smoke options. pli --smoke takes --sessions 1 to 3 and --rest 1 to 600 seconds. Every session is a login /bin/sh in the run's own folders. The run settles for 120 refresh steps with nothing to draw before it starts the rest, then reports the footprint and CPU of the app and of each helper, and whether the display link runs.

## The flakes, and what caused them

The suite failed intermittently in the default parallel run. The shared resource was the main thread. Every main-actor test in PliUITests shares it, and three things held it for long stretches.

The shadow bake. ShadowSlice summed a Gaussian kernel with plain loops, which cost about 0.63 s for the baked shadows in a debug build, and the first card of each run paid it on the main thread while other tests waited. The blur now sums shifted rows through vDSP, on the transpose for the second pass: 0.02 s in debug, 10 ms in release for every shadow. A test compares it with the plain separable sum.

The wait helper. eventually measured its deadline on the wall clock, but a wait on the main actor resumes late when other tests hold it, and the wake it waits for sits behind the same queue. It now pushes its deadline back by each resumption's lateness, so the time other tests held the actor is not charged to the condition. FrameDriverTests and LiftTrackerTests depended on this.

The session stand-ins. Two SessionManager tests started shell stand-ins that exited after a fixed 0.4 s or 2 s and read their start files on a counter of 3 s. A stall made the exit arrive while the next start was still connecting, which failed the session. The stand-ins now live until the test's folder goes, and the one test that needs an exit at a given point releases it with a file, per process.

A manager hole, since closed: after fail closed a link, a message already queued from that link still reached receive, because the link's ID stayed current, and a State message set the status to live while the link was nil. fail, spawn and the end of a link now clear the ID, so the rest of a batch and every later update from that link are dropped.

## Verification

Debug and release builds have zero warnings. The suite is 1,850 tests in 10 targets and passed in the default parallel run twice in a row after the review fixes. scripts/build-app.sh builds and signs build.noindex/pli.app. The captures are in captures/out/ui-captures/integrated/ of the main checkout, which git ignores.

## Open items

The accent edge on the active frame is a brighter, wider line than the reference's thin edge that fades along the corner. It follows the spec text, not the Figma inner shadow, and wants the owner's eye.

The terminal handshake with a program's Auto theme has not been seen in a running app. Test it with a synthetic program that sets mode 2031, then flip the View menu.

Settings, New Worktree, Find and Clear Scrollback are still disabled placeholders with stable IDs and shortcuts, and the palette's targetSources list is empty, so the palette offers frames and folders but not worktrees or favorites yet. The owners register the same IDs and append the sources.

PliUI.SidebarView and PliState.SidebarView share a name. The smoke run measures the app with its window never shown, so the display link is never asked to tick there; the numbers are CPU time and idle wakeups with nothing to draw, not a visible window under a real display link.
