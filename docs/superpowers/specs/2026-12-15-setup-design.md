# Setup: pli's first run, done by an agent

Design, 2026-12-15. Status: approved by the owner with its words, 2026-12-15. Nothing is built.

## Intent

A new pli user should leave the first ten minutes with pli set up the way they work: rooms signed in, the repositories they open every day pinned, and a sense of how frames sit, without reading the README. pli already runs Claude Code in its frames, so the setup is a Claude Code session that does the work, guided by a short document that ships inside pli. It runs once, on a brand-new install, and comes back only when asked.

The owner's framing: an unseen but used feature. No tour, no panel, no new screen. The person talks to an agent in a frame, and the agent changes pli.

## Goals

1. On a first launch, one Claude Code frame opens and begins setup by itself.
2. The agent sets up what pli offers: which rooms hold which account, Work's sign-in, favorites, and optionally another provider for a room.
3. The agent opens frames in the user's own repositories so the golden spiral shows itself.
4. A command palette entry, Set Up pli, runs it again at any time.

## Non-goals

- Choosing how many rooms there are. The public build has two, Work and Personal, and keeps two.
- Settings that already explain themselves (app icon, text size, Option key). The agent leaves them alone unless asked.
- Teaching Claude Code. Setup is about pli.

## Anti-goals

These would make it a failure even if it worked.

- A narrated tour. The owner cut one from another app of his on 2026-11-30 for spelling things out and sounding machine-written. The agent does things and says what changed; it does not describe the screen.
- Setup that a current user sees on update.
- A provider key that passes through the model. A key typed into Claude Code goes to the model provider; it must never be typed there.
- Writing to `~/.claude`, the user's own Claude Code settings, which every terminal on the Mac shares.

## Constraints

- **Rooms and providers.** Setup names only Work and Personal and offers "another provider" by no name. A build with other rooms gives the guide its own Rooms and Provider sections.
- **Words first.** The owner reads every string and the agent's voice before a flow is built on them.
- **Cost.** Setup runs on the user's own Claude login and counts toward that account's plan. pli has no server. To keep it light the session runs on Sonnet, and the agent says so in its first line.
- **The frame layout.** A frame that opens becomes the largest. `pli open <folder>` on a folder already open brings that frame forward instead (SPEC 7), and admits at most one open a second.
- **Claude Code may be missing**, or installed but signed out.

## Approaches

1. **Guide plus commands (chosen).** A setup guide ships in the app bundle and reaches the agent as an appended system prompt. pli gains small CLI verbs so the agent can act: pin favorites, show and rename rooms, open a Claude frame, store a key. The agent asks and does.
2. **Guide only.** The same guide, and the agent tells the person which keys to press. Cheapest, and it is the narrated tour the anti-goals rule out.
3. **A Claude Code skill.** pli installs the guide as a skill in each room's config folder, so it reruns anywhere as a slash command. pli would write into folders it does not own, once per room, and the skill would outlive pli.

The owner left the how to me; route 1 stands unless he says otherwise.

## Decided

- Route 1. (my call, his "go" on 2026-12-15)
- Provider step, his A (2026-12-15): setup offers "another provider" and names none.
- Sonnet for the setup session. (my call; he asked whether it uses the user's tokens, and it does)
- No Claude Code: a button to Anthropic's install page (his A, then his ruling to keep it to Claude, 2026-12-15). Codex was weighed and dropped: setup runs only in Claude Code. Panel C, picked 2026-12-15. No logo on the button, his A after the trademark read, 2026-12-15.
- First launch only, plus Set Up pli in the palette. (my call)
- Rooms stay two. A user with one Claude account can put another provider in Work. (my call)
- The demo frames are the repositories the user just pinned, so there is nothing to clean up. (my call)

## The run, step by step

**Answers.** Every new verb waits for the app to answer, up to two seconds, and prints what the app did, or exits 1 with a line saying pli did not answer. The agent reports only what a command printed. `pli favorite` takes several folders in one notice, so pinning never runs into the one-a-second gate that frame opens keep.

**Trigger.** On launch, when the state store reports no saved state (`LoadResult.fresh`) and the defaults key `setupStarted` is unset, pli sets the key and, once the window has settled after the splash, opens one Claude frame in the home folder, in Personal's room id, switching to it as Set Up pli does. A fresh state already opens on Personal, so the switch shows the room setup runs in. (Corrected in the build, 2026-12-16: this line once said a first launch shows Work.) A recovered or existing state never triggers it, so no current user sees it.

**The frame.** The Claude frame starts as usual (`claude --session-id <uuid>`) with these arguments, on its first start only, never on resume (corrected in the build, 2026-12-16: pli passes no `-n` of its own, so setup names the session):

- `-n Setup`

- `--model sonnet`
- `--append-system-prompt-file <the guide>`
- `--allowedTools "Bash(<path to pli> *)"`, so the agent's pli commands run without a prompt each time while every other command still asks
- `--`, which ends the tool list, since `--allowedTools` takes every word up to the next option
- the opening line as the first prompt: `Show me around pli.`

The frame is named Setup.

**If Claude Code is missing**, the Setup frame shows a small native panel instead of a terminal: two lines and one text button, Claude Code, which opens Anthropic's Claude Code install page. Set Up pli tries again once it is installed. The look is round 1 in Figma (file workshop, page "pli · setup", frame 2098:425525): the owner picked C, the lines centered in the frame with a filled button, in the type of pli's Quit card and no card around it. The button carries no logo. Anthropic's trademark guidelines allow its marks "only as specifically permitted by us and only in materials we approve beforehand" (read 2026-12-15), so the owner chose the product's name in plain text over the mark.

**If Claude Code is signed out**, its own sign-in runs first. Whether the first prompt survives sign-in is unknown (check in the build). If it does not, pli types the opening line into the frame once Claude Code's prompt appears.

**The conversation.** The guide gives the agent this order. It asks one thing at a time and skips what does not apply.

1. **Cost and accounts.** One line on cost, then: one Claude account here or two.
2. **Work, for a second account.** `pli open --claude --room 1 ~` opens Claude Code in Work without leaving the room on screen, so the agent's line stays readable. The agent names the shortcut to Work and the one back, and waits for the person to say they've signed in.
3. **Names.** If they want the rooms called something else, `pli room <n> --name <name>`.
4. **Favorites.** The agent asks where the person keeps their code and searches only there, two levels deep, for git repositories. It never searches the whole home folder: pli answers for its frames' file access, so a broad search would set off macOS's folder prompts for Desktop, Documents, Downloads and other apps' data. It offers what it finds and pins the chosen ones in one call, `pli favorite <folder> <folder> ...`, up to nine.
5. **Frames.** The agent opens each pinned repository with `pli open <folder>`, a second apart. Each arrives in the largest place and the others turn around the spiral. Then `pli open ~` brings the setup frame back, which is the swap itself. One line says how to do it by hand.
6. **Provider, optional.** Offered only when Work holds no Claude account. See below.
7. **Close.** One line, naming Set Up pli.

**Provider.** The agent asks for the provider's Claude Code address (an Anthropic-compatible base URL) and the model name it serves. It opens a shell frame in Work with `pli open --room 1 ~` (Work holds no frames on this path, since the step runs only when Work has no Claude account), and asks the person to run `pli key 1` there; that command reads the key with typing hidden and stores it in the Keychain under the service `pli-provider-work`. The agent then merges into `~/.claude-work/settings.json` (Work's own config folder, `workLoginFolder`), never replacing what is there:

```json
{
  "env": { "ANTHROPIC_BASE_URL": "<address>" },
  "apiKeyHelper": "security find-generic-password -s pli-provider-work -w",
  "model": "<model name>"
}
```

Work's dials read Claude plans, so in a provider room they show no reading. The agent says so once.

## What gets built

| Part | Where |
|---|---|
| First-run trigger and the Setup frame's arguments | `PliUI` (AppController, LaunchSpec, LoginCommand) |
| The guide | `Resources/setup.md`, copied into the bundle by `build-app.sh` |
| `pli favorite`, `pli room`, `pli key`, `pli open --claude --room` | `PliCLI`, a distributed notice each and an answering notice from the app |
| pli's `bin` folder at the end of every frame's PATH, so `pli` runs by name and a user's own `pli` still wins | `ChildEnvironment` |
| Set Up pli in the palette, which always opens in Personal's room id, switching to it, so setup always runs on a Claude login | `CommandCatalog` |
| The no-Claude panel: two lines and one text button, centered in the frame | `PliUI` |

The notices follow `pli open`: a distributed notification, admitted only for existing folders or a room the build offers. Frame opens keep the one-a-second gate; favorites and renames start nothing, so they take a looser one. `pli key` talks to the Keychain directly and posts nothing.

## Words

Every string the person sees, for the owner's read. Measured with the copy facet: 0 FAIL; one REVIEW, the agent's lines open on "I", which is the product's own working voice and stays.

**The opening line**, sent as the person's first message:

> Show me around pli.

**Palette command:**

> Set Up pli

**No Claude Code**, the panel's line and its button:

> Setup needs Claude Code. Install it, then run Set Up pli from the command palette.
>
> [button] Claude Code

**`pli key`:**

> Paste the key for Work and press Return.
>
> Kept in the Keychain for Work.

**CLI usage,** added to `pli help`:

```
usage: pli list
       pli attach [--write] <id>
       pli open [--claude] [--room <number>] <folder>
       pli favorite [--remove] <folder>...
       pli room <number> --name <name>
       pli key <room number>
       pli version

open      opens a frame in the folder, in the room pli shows or the one numbered, or brings forward the one open there; --claude opens Claude Code
favorite  adds the folders to the favorites Cmd-T lists; --remove takes them off
room      renames the room numbered on the switch
key       keeps a provider's key for the room in the Keychain, with your typing hidden
```

**The agent's voice**, as the guide gives it:

- Ask one thing at a time. Each question carries its default, so a one-word answer works.
- Do the step, then say what changed in one line, naming the thing: the folder, the room, the key.
- Name a keyboard shortcut only when the person is about to press it.
- Never describe the screen. The frames show themselves.
- No welcome, no praise, no exclamation marks.
- When the steps are done, stop.

**Sample lines**, which the guide carries as examples, not a script:

> Setup runs on Sonnet and counts toward this account's plan. Do you sign in to one Claude account here, or two, like a personal one and a work one?

> I opened Claude Code in Work. Cmd-Option-1 shows it. Sign in with your work account, and Cmd-Option-2 brings you back here.

> Where do you keep your code? I'll look there for repositories to pin.

> Pinned harbor, atlas and ledger. Cmd-T lists them as 1, 2 and 3 in both rooms.

> I'll open each one so you can see how frames sit.

> Click any frame and it trades places with this one.

> Work can run on another provider instead of a Claude account. Want that?

> I need the address the provider gives for Claude Code, and a key. I opened a terminal in Work for the key, so I never see it. Cmd-Option-1 shows it. Run pli key 1 there, and Cmd-Option-2 brings you back.

> Work now runs on api.example.com. Its dials stay empty, since they read Claude plans.

> That's setup. Set Up pli in the command palette runs this again.

## Left to the builder

- How a build adds its own guide sections (one file at build time, or two files passed in order).
- How the agent learns the absolute path of `pli` before PATH carries it (an environment variable on the Setup frame, or the path written into the guide copy at launch).
- Whether `--append-system-prompt-file` and a first prompt both survive Claude Code's sign-in on the installed version; the fallback is typing the line.
- The Setup frame's name if the person renames it; nothing depends on it.

## From the builder check

A fresh reader planned from this document on 2026-12-15 and asked five questions. Four are settled above as my calls: frames in another room open without switching (`--room`), Set Up pli always runs in Personal's room id, the repository search asks where code lives, and every verb waits for the app's answer. The fifth, what the no-Claude line points to, was the owner's: Anthropic's install page, as a text button.

## Checks

- Unit: the trigger fires on `.fresh` only and once; resume never carries the setup arguments; each new verb parses and rejects bad input like `open` does; the notices' gates.
- A smoke run on a fresh `HOME` with Claude Code present, absent, and signed out.
- The term scan, plus a read of this spec and the guide for any room, provider or account name beyond Work and Personal.
- The owner runs setup himself on a clean account before it ships.
