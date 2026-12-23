<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.svg">
    <img src="docs/logo-light.svg" alt="pli" width="176">
  </picture>
</p>

<p align="center"><b>The designer’s terminal.</b><br>pli was built under the principle that good design is as little design as possible. It is a terminal made for multitasking across many build sessions and agents at once. It is written in Swift for a strong, native experience for macOS.</p>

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

Restarting your Mac ends those processes. When pli opens after a restart, each frame comes back where it was and starts again, and a frame that was running Claude Code picks up its conversation. A shell's screen and the programs running in it are gone.

## New frames

Press Cmd-T for a new terminal frame, or Cmd-Shift-T for a new Claude Code frame. A list asks where to open it: in the active frame's folder, in one of your favorites, or in Other, which opens a folder picker. Type to filter the list, press a favorite's number to open it, or press Return.

Press Cmd-D in a frame to add its folder to your favorites, and press it again to take the folder off. In the list, Cmd-Backspace takes off the highlighted favorite.

## Rooms

A room is a separate set of frames in the same window, signed in to its own Claude Code account. pli has two rooms, Work and Personal. One is dark and the other is light, so you can see which account a session runs on. Sessions in the room you are not looking at keep running.

Each room keeps its own frames, folders, usage dials and login. Your favorites are shared, so Cmd-T offers the same folders in both rooms, and the frame opens on the login of the room on screen.

### Set up your rooms

1. Personal uses Claude Code's usual login, in `~/.claude`. Open a Claude Code frame there with Cmd-Shift-T, and if Claude Code asks you to log in, use your personal account.
2. Press Cmd-Option-1 to show Work. Work uses a second Claude Code settings folder, `~/.claude-work`, so its login, settings and history stay apart from Personal's. Open a Claude Code frame and log in with your work account.
3. To name a room, double-click it on the switch, or run Rename Room from the command palette. To point Work at another folder, run `defaults write com.chasegobble.pli workLoginFolder <folder>` with pli quit, giving a folder under your home folder or a full path.

### Move between rooms

Press Cmd-Option-1 to show Work and Cmd-Option-2 to show Personal, or Cmd-Shift-L to switch. When a session in the other room waits for you, the switch marks that room. Press Cmd-J to jump to the next session that waits, in either room. A session waits for you when it needs an answer, stops with an error, or finishes.

### A way to work with rooms

Give each account its own room, and decide which work belongs in which before you start. Work for a client or an employer goes in Work, on the plan that pays for it. Your own projects go in Personal.

Choose the room first, then the folder. Press Cmd-Option and the room's number, then Cmd-T, and pick the repository. The frame opens on that room's login, so the session uses the right account and the right history.

Pin the repositories you open every day with Cmd-D, so Cmd-T lists them in both rooms. Give each session its own worktree, and name each frame for its task.

Before a long run, look at the room's dials. A dial's number turns red when your use runs ahead of the week.

## Usage dials

Two dials near the bottom of the sidebar show how much of your weekly Claude usage you have used. The left dial counts all models. The right dial counts only Claude Fable, which has its own weekly limit. The dials show the account of the room on screen, and pli gets the numbers from Claude Code itself. Click either dial to see more, such as when each limit resets.

## Grok

If you run Grok Build's cloud agents, pli can show them in a third room. The room appears only once a Grok Build API key is in your Keychain. Without one, pli shows no trace of it.

1. Make an API key in Grok Build's settings. In a pli frame, run `pli grok key` and paste the key at its prompt. Your typing is hidden. pli keeps the key in your login Keychain, never in a file or a log, and any program running as you can read it there without a prompt.
2. If you use Grok Bot, name your bots in the order you keep them, each with a role: `pli grok bot 'Fern' 'Plants'`. `pli grok bots` lists them.
3. Ask each bot to name the agents it starts with its own name and an underscore, as in `Fern_Plan the spring beds`.
4. Quit and reopen pli. Grok is the third room, Cmd-Option-3.

The sidebar lists your bots, each with its agents under it, then Cloud, for the agents no bot started. Choose an agent to read its latest reply, open it on the web or open its PR, or send a follow-up. With no agent chosen, the field starts a new cloud task. When an agent finishes or fails while you are in another room, the switch marks Grok. The dials show Grok Build's tokens and cost over the last seven days.

Each bot carries a mark: wedge, orbit, explore, squares, mast, corner or tab. Pick one with `--mark`, or leave it, and the bots take them in that order.

## Setup

The first time pli opens, a Claude Code frame named Setup opens in Personal and shows you around. It asks whether you use one Claude account or two, opens Work for the second, names your rooms, offers the Grok room, pins the repositories you pick as favorites, and opens a frame for each. Setup runs on Sonnet and counts toward your plan. To run it again, choose Set Up pli in the command palette.

Without Claude Code installed, the Setup frame shows a button to Anthropic's install page. Install it, then choose Set Up pli.

## The pli command

In pli's frames, `pli` changes the running app and prints what it did.

- `pli open [--claude] [--room <number>] <folder>` opens a frame in the folder, or brings forward the one open there.
- `pli favorite [--remove] <folder>...` pins up to nine folders as favorites, or takes them off.
- `pli room <number> --name <name>` renames a room.
- `pli key 1` keeps a provider's key for Work in your login Keychain, with your typing hidden. Any program running as you can read it there without a prompt.
- `pli grok key` keeps a Grok Build key in your Keychain, with your typing hidden.
- `pli grok bot <name> <role> [--mark <mark>]` names a Grok Bot for the Grok room, and `pli grok bots` lists them.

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
- Carbon, IBM's design system, whose Explore icon is the Grok room's explore mark
