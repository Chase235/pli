# Handoff: shell frames

A new frame opens the owner's login shell in its worktree. Claude Code is one command away on `Cmd-Shift-T`. SPEC 6.2 is the contract, with 2 (decision 24), 6.1, 6.5, 9.1, 14 and 16 for what the change touches. The brief is `shell-frames-brief-2026-11-22.md` in the effort folder.

## What changed

Every route that opens a frame goes through `SessionManager.openLeaf`, and each now passes `.shell`: Cmd-T and the palette's New Frame (both the `newFrame` command), and `SidebarHost.openFrame(at:)`, which a favorite and a Worktrees row use. A folder holds frames and starts none. `newShellFrame` and its `Cmd-Option-T` are gone, since Cmd-T is now the shell. `newClaudeFrame`, titled "New Claude Code Frame", takes `Cmd-Shift-T` in the Frame menu and the palette and calls `openLeaf(.claude)`, which is what Cmd-T did before.

The menu bar has no File menu, so the new command sits with New Frame in the Frame menu.

The login shell comes from the account. `Account.loginShell(uid:)` in `PliProtocol` reads `getpwuid_r`, and the helper's `ShellResolver` now calls it instead of keeping a copy. `SessionEnvironment.loginShell` carries it from `live()`, and `LaunchPlan.environment` sets the session's `SHELL` to it, so a pli launched from another shell's environment still starts the account's shell. The helper already ran `<shell> -l` in the spec's worktree for a shell kind. The `/bin/zsh` and `/bin/sh` fallbacks stay in the helper for an account with no shell.

Existing records are untouched. A claude record keeps its kind and its conversation, and a load and save leaves every record as written. A dormant shell record opens through `respawn`, which starts a fresh shell with `resume` false in the record's worktree.

## Tests

`ShellFramesTests` covers the routes (Cmd-T, Cmd-Shift-T, the menu, the palette, a favorite, a Worktrees row, `openFrame`, a folder), the catalog, the login shell in the launch environment, and the live environment. `ShellFrameSpawnTests` reads the spec the manager sends the helper: kind shell, the worktree, the account's `SHELL`, no Claude session, and the same after a simulated reboot with no helper alive. It also holds the record tests (a load and save keeps every record, a new shell frame leaves a Claude record as it was) and the idle mark and the repository and worktree names for a shell frame. `AccountTests` holds the account lookup. In `PliHelperTests`, `ShellFrameTests` runs the real helper with no `SHELL` in its environment and checks that the account's shell runs as `<shell> -l` in the worktree, and runs a scripted OSC 7501 program from the shell and follows the agent state through working, blocked, done unseen, and idle after an ack. `ShellFrameEndToEndTests` does the same through the app and the built helper and reads the frame's mark: idle dot, filled dot, ring while blocked, ring when done, and the idle dot again once the program is gone and the frame is typed into.

The scripted program asks for OSC 7501 and checks the terminal's answer, then reports as Claude Code does. Claude Code is never started.

## What to look at

In a shell frame the foreground process is read when output arrives, at most every 250 ms. A program that starts and exits between two reads is never seen in front, so it moves the mark through its reports but gives the helper no program exit, and an unseen done then clears by ack only after the next prompt. The scripted programs wait for input before they exit, which is how a long-running agent behaves. This is the existing fallback, not new, and it only shows with very short programs.

Connect Frame to Remote Control still applies to Claude frames only. A shell frame running `claude` does not offer it.

## Left

Cmd-N is not wired in this tree: `newWorktree` is a disabled placeholder and nothing in `PliUI` creates a worktree yet. When it is, it opens its frame through `openFrame(at:)` and gets a shell.

Whether to keep a second shortcut for a shell is open, since Cmd-T now does it. The change removed `Cmd-Option-T` rather than leave two commands for one session.

## Captures

`swift run pli-capture <absolute folder> shell-frames` writes `shell-frame-14in-graphite.png` and `shell-frame-14in-day.png`: a login shell idle in the third frame, beside two Claude Code frames, with the sidebar's rows matching. They went to `captures/out/ui-captures/shell-frames/`, which is git-ignored.
