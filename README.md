<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/wordmark-dark.svg">
    <img src="docs/wordmark-light.svg" alt="pli" width="96">
  </picture>
</p>

<p align="center">A native Mac terminal for running several Claude Code sessions side by side.<br>Made by a designer for designers and product builders.</p>

<p align="center">
  <a href="https://github.com/Chase235/pli/releases/latest/download/pli.dmg"><b>Download for Mac</b></a>
  &nbsp;&nbsp;·&nbsp;&nbsp;
  <a href="https://github.com/Chase235/pli/releases/latest">Release notes</a>
</p>

<p align="center"><sub>Apple silicon · macOS 14 or later</sub></p>

## What pli is

pli is a terminal app for the Mac. It is made for Claude Code, Anthropic's coding agent, when you run more than one session at a time.

Each session works in its own git worktree. A worktree is a second checkout of the same repository. Each session changes its own copy of the files, so two sessions do not get in each other's way. pli shows all the sessions in one full-screen window.

## The window

The window has a sidebar on the left and the sessions on the right. Each session gets a frame, a rounded panel that shows its terminal.

The frames are laid out as a golden spiral. The frame you are working in is the largest, on the left. The other frames get smaller as they go around the spiral. When you choose another frame, it moves into the largest place, and the frame that was there takes its old place. The other frames do not move.

Up to ten frames fit in the window. The smallest frames show no text, but their sessions keep running. Sessions past the tenth also keep running, out of view, and the sidebar lists them all.

## Sessions keep running when pli closes

Each session runs in its own background process, apart from the window. If pli quits, crashes or updates, the sessions do not stop. When you open pli again, every frame comes back where it was.

## Two accounts

pli has two rooms. A room is a separate set of frames in the same window, signed in to its own Claude Code account. One room is dark and the other is light, so you can tell them apart.

Press Cmd-Shift-L to switch rooms. Press Cmd-J to jump to the next session that waits for you, in either room. A session waits for you when it needs an answer, stops with an error, or finishes.

The rooms start as Work and Personal. Double-click either one on the switch, or run Rename Room from the command palette, to name it. Personal uses Claude Code's usual login, in `~/.claude`. Work uses a second Claude Code settings folder, `~/.claude-work`. To point Work at another folder, run `defaults write com.chasegobble.pli workLoginFolder <folder>` with pli quit, giving a folder under your home folder or a full path.

## Usage dials

Two dials near the bottom of the sidebar show how much of your weekly Claude usage you have used. The left dial counts all models. The right dial counts only Claude Fable, which has its own weekly limit. The dials show the account of the room on screen, and pli gets the numbers from Claude Code itself. Click either dial to see more, such as when each limit resets.

## Install

Download `pli.dmg` from the latest release, open it, and drag pli to Applications. pli needs a Mac with Apple silicon and macOS 14 or later. To run Claude Code in pli, install Claude Code first.

If Worktrunk (`wt`), a command-line tool for git worktrees, is installed, pli uses it to make new worktrees, so your Worktrunk settings apply. If not, pli uses `git worktree add`.

pli checks for a new version once a day. To check now, choose Check for Updates in the pli menu.

Release builds send two anonymous counts to PostHog: one when pli is first opened, and one a day while you use it. Each holds a random install ID, pli's version and the macOS version, and nothing from your sessions. Settings has a switch to turn them off.

## Build from source

You need Xcode, for Swift 6 and to build the app icon.

```sh
git clone https://github.com/Chase235/pli.git
cd pli
swift test
scripts/build-app.sh --install
```

The first two commands get the code. `swift test` runs the tests, and the last command builds pli and installs it as `~/Applications/pli.app`.

The script signs the app with your Apple Development certificate, the one Xcode makes for your Apple account. If you have more than one, set the environment variable `PLI_SIGN_IDENTITY` to the name of the one you want. If you have none, macOS treats each new build as a new app, and it asks again for access to folders such as Desktop.

A build you make yourself never checks for updates. `scripts/release.sh` makes a signed and notarized release, and the [release steps](docs/handoff-release.md) list the rest.

## Name

pli is French for fold. The name comes from Gilles Deleuze's *Le Pli: Leibniz et le baroque* (1988), in English *The Fold: Leibniz and the Baroque*. Deleuze takes from Leibniz a picture of matter as cloth, creased finer and finer without end and never cut apart.

pli's window works like that cloth. One surface creases into frames, a frame for each session. The active frame is lit, and when focus moves, two frames trade size and place. A worktree holds the whole repository from one position, as each of Leibniz's monads holds the whole world from its own point of view.

The word frame comes from the same circle. Deleuze took two concepts from the architect Bernard Cache's *Earth Moves* (1995), inflection and frame. Inflection is the fold that pli names. Cache calls architecture "the art of the frame". In *De pictura* (1435), Alberti treated the rectangle he drew before painting as an open window. In Middle English, framen meant to build. [The naming page](docs/naming.md) cites each source.

## License

pli is open source under the MIT license. It includes code from these projects, and each one's license notice is in [Resources/licenses](Resources/licenses).

- libghostty-vt, the part of the Ghostty terminal that reads terminal output, and the libraries built into it
- Sparkle, the updater many Mac apps use
- fzy, a fuzzy finder, whose scoring ranks the matches in pli's command palette
