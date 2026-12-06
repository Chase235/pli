# pli dependencies

Phase 2 of the build brief: open source components, with an adopt or skip verdict for each candidate. Compiled 2026-11-21 from the research notes and their claim checks, and filtered through SPEC 0.2 and `docs/constraints.md`. This page changes no locked decision. Where a finding touches the spec, the row says where it lands, and the spec keeps the final word. SPEC 0.3 has since called a session's place a frame, and this page keeps version 0.2's word, leaf (docs/naming.md).

The notes stay private. A short name in parentheses, such as (gap-2) or (small-deps check), names the note or claim check behind a figure. Public sources are cited by URL, and open source code by repository and path at the version the notes read. Ghostty paths are at tag v1.4.0 (commit 83fb956) unless marked vt-1.0.1 (commit 108cacb) or main (commit 9ad3c42). cmux paths are at b75a975 and zmx paths at 84a6e1f. Figures were measured on macOS 27.0 with Xcode 27.2 and Swift 6.4.2, on synthetic sessions and scratch repositories. The efficiency and motion-tech notes had no claim check, so their figures stand as one reader measured them. Where a claim check refuted a claim, this page uses the correction and says so.

## The default

pli takes no dependency unless it clearly beats a small amount of first-party code. PLAN.md states the same rule for the build: no dependency beyond `GhosttyVt` without a recorded reason. This page is that record.

Verdicts follow the brief, adopt or skip.

- **adopt**: version 1 uses it. It is linked, called as a system framework, or run as a tool the user already has. *adopt, ported* means its code moves into pli's tree under its own notice.
- **skip**: version 1 does without it. *skip, later* names the trigger that would bring it in. *skip, rejected* means it fails a lock, a license or a correctness test, and the row says why in one clause.

What version 1 ends up with:

| Kind | Count | Items |
|---|---|---|
| Third-party binaries linked | 1 | libghostty-vt 1.0.1, the `GhosttyVt` binary target |
| Third-party code ported | 2 | Ghostty's renderer, font, sprite and AppKit input code, with a keycode table derived from Chromium data; fzy's scorer |
| Third-party assets copied | 1 | Lucide icons, only the glyphs pli draws |
| Tools run, never shipped | 3 | the user's git, Worktrunk's `wt` when installed, Claude Code |
| Everything else | | Apple system frameworks and pli's own code |

No adopted component forces a license other than MIT. Every copyleft or source-available license the notes met (GPL, AGPL, LGPL, MPL, BUSL, FSL) belongs to a skipped candidate, to code read only for ideas, or to git, which pli runs and never ships.

## Summary of verdicts

| Candidate | Section | Verdict | Why |
|---|---|---|---|
| libghostty-vt 1.0.1, official XCFramework | 1 | adopt | the only libghostty with an ABI promise; signed, prebuilt, no Zig, macOS and iOS |
| libghostty-vt built from its signed source tarballs | 1 | skip, later | the fallback if the release host fails or a reproducible build is wanted |
| GhosttyKit, the full embedding API | 1 | skip, rejected | internal, with no stability promise, and it fails four budget items as written |
| Lakr233/libghostty-spm | 1 | skip, rejected | a weekly pin of upstream main under 22 patch steps |
| Nine other GhosttyKit and libghostty packages | 1 | skip, rejected | derivative, unlicensed, stale or pre-1.0 |
| cmux's fork, manaflow-ai/ghostty | 1 | skip, rejected | a product's fork beside GPL code; its checksum gate is borrowed |
| libghostty-vt as a Zig module | 1 | skip | pli is Swift |
| Ghostty's bash and zsh shell integration | 1 | skip, rejected | GPL-3.0 |
| Ghostty's `xterm-ghostty` terminfo | 1 | skip, rejected | hosts without it break pagers, top and vim |
| Core Text and Core Graphics | 2 | adopt | discovery, fallback, shaping and raster at no binary cost |
| Ghostty's renderer, font, sprite and input code | 2 | adopt, ported | about 3,500 lines under Ghostty's MIT notice |
| HarfBuzz | 2 | skip | SF Mono has no ligatures, and Core Text shapes the rare clusters |
| FreeType | 2 | skip, rejected | it loses Apple's 1x smoothing |
| z2d | 2 | skip, rejected | MPL-2.0, and Core Graphics draws the curves |
| `NSDataDetector` | 2 | adopt | plain-text links on hover with no regex library |
| pli's own session helper | 3 | adopt | the owner's call; measured at 3.3 to 5.2 MB and zero idle wakeups |
| zmx | 3 | skip | its design is borrowed; it brings Zig, an exact-version wire, no OSC 7501 memory and unbounded client buffers |
| dtach | 3 | skip, rejected | no screen state |
| abduco | 3 | skip, rejected | no screen state |
| shpool | 3 | skip, rejected | it wakes in 50 ms slices per attached session |
| tmux control mode | 3 | skip, rejected | Claude Code reports no OSC 7501 under tmux |
| WezTerm mux server | 3 | skip, rejected | its model messages need a second emulator |
| iTerm2's restoration server | 3 | skip, rejected | it never drains the PTYs it holds |
| Relaunch and resume | 3 | adopt | the reboot layer (SPEC 6.5) |
| Claude Code's own supervisor | 3 | skip, rejected | Claude-only, stops idle sessions, a preview |
| OSC 7501 through libghostty-vt | 4 | adopt | Claude's own state with no plugin and no process (SPEC 9.1) |
| A pli hook plugin | 4 | skip, later | when session ids across `/clear` or a reporting gap need it |
| cmux's `claude` wrapper | 4 | skip, rejected | Claude keeps only one of two `--settings` flags, and GPL |
| Superset's notify hook | 4 | skip, rejected | it edits the user's own settings |
| Worktrunk's Claude Code plugin | 4 | skip, rejected | it writes `.git/config` on every turn |
| Claude Squad | 4 | skip, rejected | it polls and scrapes the screen |
| Crystal | 4 | skip, rejected | it does not drive the TUI |
| Claude Code mods | 4 | skip, rejected | JavaScript inside Claude with full user permissions |
| `claude agents --json` | 4 | skip | polling breaks the idle budget |
| The user's git | 5 | adopt | the reference behavior, with failures kept in a child |
| Worktrunk `wt` 0.81 or later | 5 | adopt | the owner's call for create and remove |
| libgit2 1.9.7 | 5 | skip, rejected | it fails split and sparse indexes and runs no hooks |
| SwiftGit2 | 5 | skip, rejected | last released in 2019 |
| SwiftGitX | 5 | skip, rejected | libgit2's gaps and no worktree API |
| gitoxide, gix 0.90 | 5 | skip, rejected | no hooks, move or repair, and a Rust toolchain |
| An in-process index scan | 5 | skip, rejected | it reimplements git and skips the racy check |
| FSEvents, used directly | 6 | adopt | zero cost at idle in about 250 lines |
| EonilFSEvents | 6 | skip, rejected | upstream gone |
| Witness | 6 | skip, rejected | deprecated scheduling, no exclusions |
| FSEventsWrapper | 6 | skip, rejected | no exclusions |
| AsyncFileMonitor | 6 | skip, rejected | no exclusions, and a macOS 15 floor |
| FileMonitor | 6 | skip, rejected | hard-coded flags, no exclusions |
| watchman | 6 | skip | a daemon and 25 MB or more of dependencies for nothing pli lacks |
| git's fsmonitor daemon | 6 | skip | a daemon per worktree with no gain for lock-free reads |
| kqueue vnode sources | 6 | skip, rejected | deaf after git's first rename |
| SKQueue | 6 | skip, rejected | dispatch sources cover it |
| fzy's scorer | 7 | adopt, ported | 112 lines, MIT, under 0.1 ms per keystroke at pli's scale |
| fzf's v2 algorithm | 7 | skip | built for long mixed lists |
| Zed's `fuzzy` crates | 7 | skip, rejected | GPL-3.0-or-later |
| nucleo | 7 | skip, rejected | MPL-2.0 Rust behind a foreign interface |
| cmux's palette matcher | 7 | skip, rejected | GPL, and the heavy end of the range |
| Ifrit | 7 | skip, rejected | typo-tolerant matching under mixed licenses |
| fuse-swift | 7 | skip, rejected | typo-tolerant matching, release candidate only |
| ordo-one/FuzzyMatch | 7 | skip, rejected | 8,448 lines built for another job |
| Lucide SVGs from lucide-static | 8 | adopt | only the glyphs drawn, about 2.6 KB each |
| JakubMazur/lucide-icons-swift | 8 | skip, rejected | every icon, with no template intent |
| ajaxjiang96/lucide-swift | 8 | skip, rejected | SwiftUI only |
| SwiftDraw | 8 | skip, rejected | AppKit already renders the subset |
| A first-party SVG renderer | 8 | skip, later | only animated stroke widths would need it |
| Main-menu key equivalents | 9 | adopt | the whole map with validation and VoiceOver |
| `performKeyEquivalent` in the leaf view | 9 | adopt, ported | pli's chords never reach the terminal |
| `NSEvent` local monitor | 9 | adopt | only where a menu item cannot reach |
| Carbon `RegisterEventHotKey` | 9 | skip, later | SPEC 14 has no global chord |
| `CGEventTap` | 9 | skip, rejected | Accessibility, and a tap on every keystroke system-wide |
| soffes/HotKey | 9 | skip | it wraps about 40 lines of Carbon |
| sindresorhus/KeyboardShortcuts | 9 | skip, later | worth its size only with a keymap editor |
| Codable JSON with atomic writes | 10 | adopt | readable and testable, one writer per file (SPEC 17) |
| `UserDefaults` | 10 | adopt | two preferences only (SPEC 17) |
| SQLite, the system library | 10 | skip, later | when a real index exists |
| GRDB.swift | 10 | skip | database machinery for a few kilobytes |
| Core Data, SwiftData, keyed archives, window restoration | 10 | skip | a schema or opacity for a few kilobytes |
| cmux's 8-second autosave | 10 | skip, rejected | a repeating timer at idle |
| `os.Logger` | 11 | adopt | memory-only debug logs, zero cost at idle |
| `OSSignposter` | 11 | adopt | named intervals for SPEC 16.3 |
| The system's crash reports | 11 | adopt | macOS already writes them |
| A MetricKit subscriber | 11 | skip, later | about 30 lines; local delivery unconfirmed |
| Sentry and other crash SDKs | 11 | skip, rejected | they send data off the machine |
| No updater in version 1 | 12 | adopt | SPEC 18 |
| Sparkle 2 | 12 | skip, later | when other people run pli and ask for it |
| Notarized GitHub releases | 12 | adopt | the public channel SPEC 18 names |
| An on-demand update check | 12 | skip, later | with the first public release |
| A Homebrew cask in a personal tap | 12 | skip, later | after the first public release |
| A cask in Homebrew's official tap | 12 | skip, later | gated on notability and Gatekeeper |
| Signing with the personal Apple Development identity | 12 | adopt | privacy grants survive rebuilds (SPEC decision 13) |
| Ad hoc signing | 12 | skip, rejected | grants die on every rebuild |
| A self-signed certificate | 12 | skip, later | a backup identity only |
| `SMAppService` or launchd for helpers | 12 | skip, rejected | no attribution gain |
| Core Animation springs | 13 | adopt | additive retargets keep velocity in the render server |
| `CARenderer` | 13 | adopt | captures in-flight animation frames pixel-exact |
| `layer.render(in:)` | 13 | adopt | still captures only |
| SwiftUI's animation bridge | 13 | skip, rejected | SwiftUI |
| SwiftUICore's `Spring` | 13 | skip | additive springs need no spring math |
| `NSAnimationContext` animator proxies | 13 | skip, rejected | curves, not additive springs |
| yabai and niri | 13 | skip | prior art read for ideas; niri is GPL |
| libghostty-vt on iOS | 14 | skip, later | the preferred core for a phone |
| Full libghostty on iOS | 14 | skip, rejected | the upstream build refuses iOS |
| libghostty-spm or cmux's fork on iOS | 14 | skip, rejected | third-party patch stacks |
| SwiftTerm | 14 | skip, later | a second emulator, safe only as a rehydrated view |
| coder/ghostty-web | 14 | skip, later | only for a web route |
| The Tailscale app | 14 | skip, later | the first route to the Mac |
| TailscaleKit | 14 | skip, later | a fallback; a macOS 15 floor and an unmeasured cost |
| Any SSH client with `pli attach` | 14 | adopt | a phone terminal today with nothing to build |
| swift-nio-ssh | 14 | skip, later | building blocks for an SSH carrier |
| Blink Shell's SSH and mosh stack | 14 | skip, rejected | GPL-3.0 |
| mosh | 14 | skip, rejected | GPL, one client, no scrollback |
| Eternal Terminal | 14 | skip | no late-join screen state |
| Zellij's web client | 14 | skip | a second owner of the grid |
| ttyd | 14 | skip | a process per connection |
| Iroh | 14 | skip | too heavy for one user |
| Network.framework | 14 | skip, later | the bridge's transport with no third party |
| APNs with the Mac as provider | 14 | skip, later | needs a paid membership |
| Push relays | 14 | skip | a server or a third party for one user |
| Claude Remote Control | 14 | adopt | opt-in per leaf with nothing to build (SPEC decision 8) |
| Claude Code channels | 14 | skip, later | a research preview behind a development flag |
| The Claude Agent SDK | 14 | skip, rejected | no TUI, and claude.ai login is barred for third parties |
| Bonjour | 14 | skip | a Local Network prompt for no version 1 need |
| Swift Testing | 15 | adopt | ships with Xcode |
| SwiftCheck and swift-property-based | 15 | skip | an eight-line seeded generator does the job |
| libFuzzer | 15 | skip | Xcode ships no runtime for it |
| AFL++ | 15 | skip, rejected | a new install aimed at C and Zig |
| A swift.org toolchain for fuzzing | 15 | skip, later | only if the mutation loop misses bugs |
| Address and Thread Sanitizers | 15 | adopt | through `swift test --sanitize` |
| `swift-format` | 15 | adopt | ships in the toolchain |
| `xctrace` | 15 | adopt | SPEC 16.3's traces, headless |
| hyperfine and samply | 15 | skip | a bench target on `ContinuousClock` covers them |
| The minisign CLI | 15 | skip | a standard-library verifier checks the signatures |
| A Zig toolchain | 15 | skip, later | only for the source fallback |

## 1. Terminal core: libghostty and its variants

SPEC decision 1 sets the route: libghostty-vt 1.0.1 for terminal state in every process, and pli's own Metal renderer. The brief asked for rendering from libghostty too. Only the internal embedding API renders, and SPEC 2.1 records why pli does not use it. The renderer sits behind one seam (SPEC 8.1), so a return to the embedding API would change one module.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| libghostty-vt 1.0.1, the official XCFramework as a SwiftPM binary target | MIT. Links five permissive third parties, listed under notice duties. Fits | Upstream Ghostty, led by Mitchell Hashimoto, who signs the tags. vt-1.0.0 on 2026-11-06, vt-1.0.1 on 2026-11-11. Its own release cycle. A stable C ABI across 1.x, checked in CI | Zip 16,451,728 B. At most 2,129,380 B of `__TEXT` (1,601,624 B of machine code) and 97,496 B of `__DATA` on arm64, a ceiling before dead stripping; debug info stays in the dSYM. A terminal page is 409,600 B. A helper with 10 MiB of compressed history measured 3.3 to 5.2 MB in all (gap-2) | a VT emulator, terminal state, the key, mouse, focus and paste encoders, selection, search, the formatter, snapshots | adopt: the only libghostty with an ABI promise; signed, prebuilt, no Zig, macOS and iOS |
| libghostty-vt 1.0.1 built from its signed source and deps tarballs | same. Fits | same | same | the prebuilt, if the release host fails or a reproducibility check is wanted | skip, later: it needs a repo-local Zig 0.17 |
| GhosttyKit, the full embedding library | MIT core, but every Darwin build puts LGPL-2.1-or-later GNU libintl in the archive. MPL-2.0 z2d, FreeType, Dear ImGui, the shader compilers, Sentry Native with Breakpad, and embedded fonts ride along. Licenses other than libintl's and z2d's are upstream's statements, unconfirmed | An internal API. App releases about twice a year: 1.2.0, 1.3.0, 1.3.1 and 1.4.0 between 2025-09 and 2026-10, and every one so far would have needed Swift edits | About 12 to 15 MB of arm64 text (estimate). Three IOSurface targets per surface, about 82 MB for three leaves at 2x. Four threads per surface | the VT emulator and the renderer | skip, rejected: internal, with no promise, and it fails four budget items as written (SPEC 2.1) |
| Lakr233/libghostty-spm | MIT. Fits | One maintainer; 127 stars, 107 forks. Pins upstream main weekly, not a release, under 22 patch steps | 82,061,985 B zip, six slices; its own display link layer | GhosttyKit plus a Swift view layer | skip, rejected: a weekly main pin under a patch stack pli would inherit |
| Nine more: rijieli/libghostty-spm, SigilTTY/libghostty-spm, termio-sh/libghostty-swift, alexcding/ghostty-terminal-spm, finnvoor/GhosttyKit, briannadoubt/GhosttyKit, loeschg/GhosttyKit, sethdeckard/libghostty-spm, caelyreth/libghostty-vt-spm | MIT, except finnvoor (no license declared) and sethdeckard (NOASSERTION) | Lakr233 derivatives with 0 stars, a moving nightly, stale since June, or last pushed on 2026-07-25, before vt 1.0 | not measured | GhosttyKit, or upstream's own XCFramework | skip, rejected: derivative, unlicensed, stale or pre-1.0 |
| cmux's fork, manaflow-ai/ghostty, with prebuilt archives | The fork is MIT. cmux itself is GPL-3.0-or-later, with BUSL-1.1 server parts. Its code does not fit | Maintained by the cmux team; 78 sections of fork changes in docs/ghostty-fork.md | 129,406,361 B archive at its pin | GhosttyKit | skip, rejected: a product's fork beside GPL code |
| libghostty-vt as a Zig module | MIT. Fits | upstream | not applicable | the C API, for Zig programs | skip: pli is Swift |
| Ghostty's bash and zsh shell integration | GPL-3.0, derived from Kitty. Does not fit | upstream | small | prompt marks in shell leaves | skip, rejected: GPL-3.0 |
| Ghostty's `xterm-ghostty` terminfo | MIT. Fits | upstream | a bundled entry and a `TERMINFO` path, plus plans for ssh and sudo | `TERM=xterm-256color` | skip, rejected: hosts without the entry break pagers, top and vim (SPEC 6.2) |

### What the libghostty-vt pin carries

- Upstream sends outside embedders to this library. ghostty.h calls itself "Ghostty's internal embedder API" with the macOS app as its only consumer (ghostty-org/ghostty include/ghostty.h:1-11). The 1.0 post calls the library and its C ABI stable (https://mitchellh.com/writing/libghostty-1-0).
- A 1.x minor release may only add functions, types, enum values and trailing fields of sized structs. A behavior change ships as a new function, and the old one is marked `GHOSTTY_DEPRECATED` (ghostty-org/ghostty dist/doxygen/pages/stability.md:11-26 at vt-1.0.1). The claim check adds two limits. An intentional break passes CI when the same change updates the ABI baseline, so the promise also rests on review. And README.md:157-160 still says the API is "in flux", a sentence older than the stability page (libghostty-packaging check, claim 2).
- Snapshot bytes sit outside the promise and "may change in any release" (stability.md:28-31 at vt-1.0.1). The precise rule is the same release and the same Kitty graphics build option on both sides (libghostty-packaging check, claim 3). One pin in one package serves the app and the helper, and SPEC 7.3 falls back to `vt-replay` between different builds.
- The linked code needs only libSystem from outside. No libintl or gettext symbol appears in the arm64 slice (libghostty-packaging check, claims 5 and 8).
- Upstream fuzzes its VT and OSC parsers with AFL++ in CI (ghostty-org/ghostty test/fuzz-libghostty/README.md) (efficiency).
- Upstream's own claims of best-in-class throughput and of 10,000 active terminals on a 4-core, 8 GB Linux machine are unconfirmed here (dist/doxygen/pages/main.md:13-16).

Nuances, and where they land:

1. Verify before the checksum moves. `SHA256SUMS` and the zip carry minisign signatures by Ghostty's release key, `RWQlAjJC23149WL2sEpT/l0QKy7hMIFhYdQOFy0Z7z7PbneUgvlsnYcV` (ghostty-org/ghostty PACKAGING-LIBGHOSTTY.md:62-69). Both verified, and a flipped bit failed (libghostty-packaging check, claim 4). A pin script verifies `SHA256SUMS` with a Python standard-library verifier and prints the binary target block, and the commit that moves the pin quotes the release notes and the verifier's output (libghostty-packaging). Lands in `scripts/`, beside SPEC 4's binary target.
2. The link question is settled. The packaging note left open whether the archive, which bundles Zig's `compiler_rt.o`, links cleanly beside Apple's runtime. gap-2 linked it into Swift probes, a windowed AppKit process among them, on Swift 6.4.2. Lands in PLAN milestone 0.
3. Headers come from the pinned release only. The v1.4.0 app tag ships pre-1.0 vt headers. 1.x adds `GHOSTTY_TERMINAL_OPT_INVALID = 0`, so the v1.4.0 id 1 for `WRITE_PTY` reads as `USERDATA` in 1.x (remote-architecture check, claim 2). `GHOSTTY_TERMINAL_OPT_PROGRAM_STATUS` is 47 in 1.0.1 and 46 at v1.4.0 (persistence check, claim 6). Code takes every constant from the header it builds against. Lands in `PliTerminal`.
4. Two Swift details. The `GHOSTTY_MODE_*` constants are macros that call `ghostty_mode_new`, which Swift does not import, so call the inline function (include/ghostty/vt/modes.h:89, 115-117 at vt-1.0.1). Callbacks are C function pointers, so state reaches them through `GHOSTTY_TERMINAL_OPT_USERDATA` (gap-1). Lands in `PliTerminal`.
5. One render state per terminal. An update consumes the terminal's dirty bits, and no dirty bit tracks the cursor, so a cursor-only move leaves the state clean (src/terminal/render.zig:1029-1044, 1203-1205 at vt-1.0.1). SPEC 8.2 already starts a draw on cursor, selection, preedit and focus changes. The cursor-only case is read from source and unconfirmed until a test feeds `CSI H` alone (gap-1). Lands in `PliTerminal` and `PliRender`.
6. Helper options, set before the child starts: `PROGRAM_STATUS` with `WRITE_PTY`, so the OSC 7501 probe gets its answer; the Kitty image storage limit at 0 until pli draws images, against a default of 10 MB per screen (include/ghostty/vt/terminal.h:2176-2188 at vt-1.0.1); default colors and palette from the token set, so OSC 4, 10 and 11 queries get answers; `TERMINFO_NAME` matching `TERM`; `SIZE` for the cell-size queries; and continuation tracking at 64 KiB, because one mid-stream snapshot in five failed without it (gap-2, gap-4). Lands in `PliHelper`.
7. Encode snapshots to a writer. `ghostty_snapshot_encode_alloc` left 3.9 MiB per helper that malloc never returned. Encoding to a `GhosttyWriter` into chunks left 0.4 MiB (gap-2). Lands in `PliHelper`'s attach path.
8. Compression is driven by the host. Compressing 25 pages takes 2.6 to 5.7 ms and cuts terminal footprint 85 to 90 percent. A resize decompresses all history, 12.7 MB until the next compression. So the helper compresses after quiet, after an attach and after a resize, through a one-shot kevent timeout that exists only while compression is pending (gap-2; SPEC 16.3). Mirrors decode with `COMPRESS_HISTORY`, which saved 9.3 MiB per mirror (gap-2). Lands in `PliHelper` and `PliTerminal`.
9. Upgrades. Watch `vt-X.Y.Z` tags, read each release's notes, run the pin script, and rebuild the app and the helper together. Minor and patch releases only add. Mixed builds fall back to `vt-replay` (libghostty-packaging). Lands in `scripts/` and in the commit that moves the pin.
10. One release host. release.files.ghostty.org serves the prebuilt and the source tarballs alike (PACKAGING-LIBGHOSTTY.md:45-46), so a fresh clone with an empty SwiftPM cache depends on it. A mirror policy is open (libghostty-packaging). Lands in `Package.swift`.

### The source fallback and Zig

Only a source build needs Zig. The claim check corrected the version rule. vt-1.0.1 and v1.4.0 accept Zig 0.17.0 or any later 0.17 patch, and reject 0.16 and 0.18 (src/build/zig.zig:5-17; build.zig.zon:7 at vt-1.0.1). Ghostty main now requires 0.17.1. Pinning exactly 0.17.0 is pli's choice, to match upstream's release environment, which used a patched 0.17.0 so iOS cross-compiles work (flake.nix:62-72 at vt-1.0.1). Stock 0.17.0 lacks that patch, which matters only if the fallback builds iOS slices (libghostty-packaging check, claim 9).

| File | SHA-256 or key |
|---|---|
| `libghostty-vt-1.0.1.tar.gz` | 333dfce97641ef9b536bb9e08907ad86abaaada50e8f7417b70d9284adef37aa |
| `libghostty-vt-1.0.1-deps.tar.gz` | 91a4e10960a52bf5bf4b15aa2a2cddaff8a89d6cd903d3055bda4fd17de3356d |
| `zig-aarch64-macos-0.17.0.tar.xz`, 53,985,220 B | b607e9b9234790a008116ae5bdb71c6243b84b9fb42a53a9e70fde41c06c536a |
| Zig's minisign key (https://ziglang.org/download/) | RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U |

The toolchain would live in a gitignored `.toolchain/`, with `ZIG_GLOBAL_CACHE_DIR` and `ZIG_LOCAL_CACHE_DIR` under `.build/`. An offline build starts from an empty cache, or a cached package archive can crash Zig 0.17 (PACKAGING-LIBGHOSTTY.md:175-182). Zig asks automated tools to try community mirrors and to verify each tarball's signature and file name (https://ziglang.org/download/community-mirrors/). Homebrew Zig, Zig version managers and Nix are skipped: system-wide, another dependency, or heavy.

### GhosttyKit, if SPEC 2.1 is ever reversed

- Status. Upstream calls the header internal (include/ghostty.h:1-11; src/main_c.zig:6-8). Mitchell Hashimoto declined to support GhosttyKit as a package: "Anyone who wants to do so is welcome to fork the project and maintain it on their own" (https://github.com/ghostty-org/ghostty/pull/8998#issuecomment-3361373628). Upstream publishes no GhosttyKit binary, and the full build refuses iOS (src/build/Config.zig:137-146).
- Budget. SPEC 2.1 lists the four failures. The claim check sharpened the first: each 600 ms wake on a focused surface also rebuilds and draws a full frame, whatever the blink setting (src/renderer/Thread.zig:20, 239-246, 654-688) (libghostty-packaging check, claim 6). The focused surface's IO thread also polls termios every 200 ms (src/termio/Exec.zig:35-36).
- License load. libintl lands in the archive on every Darwin build whatever `-Di18n` says (src/build/SharedDeps.zig:582-595). With `-Di18n=false` nothing in Ghostty calls it, so a normal static link usually leaves it out of the final binary, and an `nm` check of the binary would confirm it (libghostty-packaging check, claim 8). z2d's MPL-2.0 was read at z2d's main branch, not at the pinned commit.
- Churn. v1.3.1 to v1.4.0 added 243 header lines and removed 134, dropped one function and changed a callback's signature. Main then added nullability annotations, which change the optionals Swift imports. Every app release so far would have needed Swift edits (libghostty-packaging).
- Three corrections matter only on this route (libghostty-api check). Config can be handed over in memory as `--key=value` arguments to `ghostty_init` and read with `ghostty_config_load_cli_args` (claim 3). The core resizes the PTY on its own after its default font-size bindings and after any config update (claim 4). With vsync on, wakeups inside one refresh share one frame, and synchronized output, a hidden surface or a zero size draws nothing (claim 6).
- Build. Upstream CI took 176 to 1,138 s for GhosttyKit against 67 to 94 s for the vt XCFramework. Apple's `metal` compiler is a separate Xcode component since Xcode 26 (manaflow-ai/cmux scripts/ensure-metal-toolchain.sh:4-18).

Borrowed from Ghostty's renderer, all MIT, landing in `PliRender` and SPEC 8.3: the display link runs only while there is work, and an occluded surface draws nothing (src/renderer/generic.zig:1257-1310; src/renderer/Thread.zig:462-468). The IOSurface layer returns null actions, keeps top-left gravity, sets contents on the main thread and drops frames of the wrong size (src/renderer/metal/IOSurfaceLayer.zig:32-34, 50-123, 168-180). pli does not set `needsDisplayOnBoundsChange`, which makes Ghostty draw synchronously on every bounds change (src/renderer/Metal.zig:128-129) (gap-1).

### Community wrappers and cmux's fork

Lakr233/libghostty-spm leads by stars. It pins upstream main because "upstream tags rarely and main carries the fixes we need" (README.md:320-345). It withdrew its 1.4.0 to 1.4.13 and 1.5.0 tags, and its 22 numbered patch steps drop the inspector, custom shaders, Sentry and libintl and add host-managed IO (README.md:346-372). The claim check adds that the current pin was set by hand after the weekly bot's pin failed to build, and that every scheduled weekly run since 2026-10-19 ended in failure (libghostty-packaging check, claim 12). One habit is borrowed: a notices folder carried with the binary (README.md:374-408). It lands in `Resources/licenses`.

cmux pins a submodule of its fork at ef4f1570 (2026-10-18) and fetches a prebuilt archive named by fork commit and build flavor. It installs the archive only when its SHA-256 matches a reviewed manifest line for that commit, validates the archive before unpacking, and builds locally otherwise (manaflow-ai/cmux scripts/ensure-ghosttykit.sh:175-251; scripts/ghosttykit-checksums.txt:1-4). pli adapts that trust pattern, not the code. SPEC 4's checksum is the reviewed manifest, the pin script verifies the signature first, and the signed tarballs are the local fallback. Lands in `Package.swift` and `scripts/`.

Other consumers, for context. zmx imports libghostty-vt as a Zig module, pinned by git URL and package hash (neurosnap/zmx build.zig.zon:5-10). Ghostling, upstream's minimal terminal (https://github.com/ghostty-org/ghostling, MIT), makes pli's split, libghostty-vt plus its own drawing, but calls pre-1.0 names and draws at a fixed 60 fps, so it is a reading aid, not a pattern (gap-1). GitButler runs libghostty-vt 1.0.1 on its own thread with an 8 ms batch and a hold wake armed only while a hold is open (gitbutlerapp/gitbutler crates/but-tty/src/emulator.rs:17-20; crates/but-tty/src/vt.rs:198-200). Its FSL-1.1-MIT license allows ideas only, and both ideas land in `PliTerminal` (gap-1).

## 2. Text, glyphs and input code

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| Core Text and Core Graphics | Apple system frameworks; no duty | ship with macOS | none beyond what AppKit maps; per-face objects and pli's caches | font discovery, cascade fallback, shaping, raster, color glyphs, sprite paths, small-damage drawing | adopt: Ghostty's own macOS backend uses Core Text for discovery, shaping and raster (ghostty-org/ghostty src/font/backend.zig:39-60) |
| Ghostty's renderer, font, sprite and AppKit input code, ported | MIT, with Chromium's BSD notice for the keycode table. Fits | upstream at v1.4.0 | about 3,500 ported lines, 1,900 new lines and 2,000 lines of tests, all estimates (gap-1) | writing those pieces from nothing | adopt, ported: lands in `PliRender`, `PliTerminal` and `PliUI` under Ghostty's notice |
| HarfBuzz | "Old MIT". Fits | active; Ghostty pins 11.0.0 | 0.80 MB of arm64 text in the Homebrew build, which also links FreeType, glib and graphite2 | `CTTypesetter` shaping | skip: SF Mono has no ligatures, and Core Text shapes the rare clusters |
| FreeType | the FreeType License with a credit clause, or GPL-2.0. Fits under the first | active; Ghostty pins 2.13.2 | 0.51 MB of arm64 text; links libpng, zlib and bzip2 | the Core Graphics raster | skip, rejected: it loses Apple's smoothing, which SPEC 8.2 turns on at 1x |
| z2d | MPL-2.0, file-level copyleft | a Ghostty dependency | not applicable | the sprite curve raster | skip, rejected: MPL-2.0, and Core Graphics paths draw the curves |
| `NSDataDetector` | Apple Foundation; no duty | ships with macOS | per call | the oniguruma regex Ghostty uses for links | adopt: plain-text links on the hovered row while Command is down |

Nuances, and where they land:

1. The port map in gap-1 names each Ghostty source range and its pli destination. Every ported file keeps Ghostty's MIT notice and a header line naming its source path and commit 83fb956. The keycode table derives from Chromium's BSD-licensed data, so its notice travels too (ghostty-org/ghostty src/input/keycodes.zig:1-3). Lands in the ported files and `Resources/licenses`.
2. Sprites. Box drawing, blocks, shades, braille and powerline geometry are integer rectangles under MIT (src/font/sprite/draw/box.zig:399-560). Only curves and diagonals go through z2d upstream (src/font/sprite/draw/powerline.zig:35-386; build.zig.zon:25-30). pli strokes those with Core Graphics into its alpha bitmap. Lands in `PliRender` (SPEC 8.2).
3. Fallback honors text presentation. `CTFontCreateForString` hands U+23FA, U+2714, U+26A0 and U+2733 to Apple Color Emoji, though each defaults to text presentation. Walking `CTFontCopyDefaultCascadeListForLanguages` and skipping color faces unless the cluster asks for emoji keeps them text (gap-1). SPEC 8.2 already says this. Lands in `PliRender`.
4. SGR bold. The bold symbolic trait returns Semibold; `weight: .bold` returns Bold (gap-1). SPEC 8.2 draws SF Mono Bold. Lands in `PliRender`.
5. Shaping. A row of single codepoints needs no shaper: a cmap lookup cost 0.7 µs per 118-column row against 2.5 µs through `CTTypesetter`. Clusters go through `CTTypesetter` forced left to right with ligatures off, as Ghostty does (src/font/shaper/coretext.zig:176-202) (gap-1). Lands in `PliRender`.
6. Caches key on a generation id, never an object address. Ghostty main fixed a stale shaper cache caused by a grid reallocated at a reused address (src/font/shaper/coretext.zig on main) (gap-1). Lands in `PliRender`.

## 3. Session persistence

SPEC decision 2 is the owner's call: one helper per session owns the PTY, a libghostty-vt terminal and a Unix socket, so sessions survive quits, crashes and rebuilds. The candidates below were read to borrow from, not to ship.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| pli's own helper, `PliHelper` | MIT, first party | new | An estimated 1,500 to 2,500 lines of Swift plus tests; zmx is about 9,900 lines of Zig with its tests and CLI. Measured: 3.3 to 5.2 MB per helper with 10 MiB of compressed history, 0.0 ms of CPU and 0 wakeups over 30 s, and a streaming peak of 13.6 to 14.3 MB behind a 4 MiB bounded queue (gap-2) | a session server | adopt: the owner's call; it holds screen and agent state while no client is attached |
| zmx (neurosnap/zmx) | MIT. Fits | 1.0.1 on 2026-11-06, wire frozen at 1.0; one author who daily-drives it; 2,289 stars; 37 open issues and pull requests on 2026-11-20 | a Zig 0.17 toolchain or a downloaded binary; no published memory figure; scrollback counted in lines with no byte cap; per-client output buffers without a cap | the helper | skip: its design is borrowed; it brings host-order headers with exact version equality, no OSC 7501 memory and unbounded client buffers |
| dtach | GPL-2.0. Does not fit | 0.9; last commit a whitespace cleanup on 2025-06-20 | small | the helper | skip, rejected: no screen state, and one slow client stalls the program (master.c:285-300) |
| abduco | ISC. Fits | 0.6; last commit 2020-04-30 | small | the helper | skip, rejected: no screen state, and untouched since 2020 |
| shpool (shell-pool/shpool) | Apache-2.0. Fits | 0.11.7, active | one daemon for every session | the helper | skip, rejected: a heartbeat in 50 ms slices and a 300 ms supervisor loop per attached session break 0% idle, and a second client is refused |
| tmux control mode (tmux/tmux) | ISC. Fits | 3.8, mature | one server for every session | the helper | skip, rejected: four-byte octal escapes for every control byte, panes the client must rebuild, and no OSC 7501 from Claude Code under tmux |
| WezTerm mux server (wezterm/wezterm) | MIT. Fits | last tag 20240203-110809-5046fc22, main active; its docs call multiplexing young | one server | the helper | skip, rejected: it speaks terminal-model messages, which libghostty-vt cannot take without a second emulator |
| iTerm2's restoration server and its tmux integration | GPL-2.0. Does not fit | mature | one server | the helper | skip, rejected: the server holds PTY descriptors and never drains them |
| Relaunch and resume | not applicable | cmux's default | none | keep-alive across reboots | adopt: the second layer, for reboots (SPEC 6.5) |
| Claude Code's supervisor (`claude --bg`, agent view) | part of Claude Code | research preview since 2.1.139 (2026-05-11) | one host process per session | the helper, for Claude sessions only | skip, rejected: Claude-only, stops idle sessions after about an hour, forces fullscreen, stops at shutdown |

Facts behind the helper:

- A macOS PTY holds 1,024 bytes of unread output, and then the writer blocks or gets `EAGAIN` (apple-oss-distributions/xnu bsd/kern/tty.c:3270-3274; bsd/sys/tty.h:105). The persistence check confirmed this from kernel source. A keeper that only holds descriptors, as iTerm2's does, stalls an agent after about one screen while the app is away. Its select loop watches its own pipe, its listening socket and client requests, never a PTY master (iTerm2 sources/Tasks/iTermFileDescriptorMultiServer.c:745-753) (persistence check, claim 8). The helper must read.
- The hop costs, about 6 µs through a socket and 15 µs through a bridge per keystroke round trip at the median, came from one probe and are unconfirmed by the claim check (persistence check, claim 2). pli has no bridge: the app reads the socket and feeds its mirror (SPEC 3).
- agterm (umputun/agterm, MIT) keeps agents alive mid-turn through quit, update and relaunch, with pinned upstream libghostty, its own patches and a bundled zmx (README.md:19-20, 159; agterm/Ghostty/ZmxLaunch.swift:22-27) (persistence check, claim 12). The route works in a shipping app.

Borrowed, and where each lands:

1. zmx's replay order: resize the terminal to the size owner before encoding, encode, set the PTY size, then nudge the foreground group (neurosnap/zmx src/loop.zig:993-1052). The claim check corrected the scope. zmx replays to every client, but resizes and sends SIGWINCH only for the leader; a client that joins while another leads gets the replay at the leader's size and no nudge (remote-architecture check, claim 4). In pli the size owner of SPEC 7.3 plays the leader. Lands in `PliHelper`'s attach path.
2. On Darwin, `TIOCSWINSZ` on the master alone delivers SIGWINCH to the foreground group, and a same-size call delivers none (gap-3; ghostty-org/ghostty src/pty.zig:221-224). A same-size reattach that wants a repaint sends SIGWINCH itself, as zmx does. Lands in `PliHelper`.
3. Never replay synchronized output. Replay the title, the working directory and the cursor style beside the formatter's output (neurosnap/zmx src/terminal.zig:82-145, 239-253). Lands in SPEC 7.3's `vt-replay` encoding.
4. Send focus-out when the last client leaves and focus-in when one returns, if the program asked for focus reports (src/loop.zig:270-280). Claude Code uses focus to judge presence (section 14). Lands in `PliHelper`.
5. Answer terminal queries from one place. zmx answers device attributes itself while detached (src/loop.zig:380-389), and its issue 291 shows a second answer around a new client's attach. In pli only the helper's terminal answers, attached or not (SPEC 7.4), and mirrors register no reply effects (gap-1). Lands in `PliHelper` and `PliTerminal`.
6. Cap PTY input at 256 KiB and drop what passes it (src/loop.zig:900-926). zmx's own write path skips the cap on purpose (remote-architecture check, claim 5). Lands in `PliHelper`.
7. Bound every client queue. zmx's grow without limit when a client stalls (src/loop.zig:342-346, 421-435). SPEC 7.4's 4 MiB bound with `Resync` measured a 13.6 to 14.3 MB streaming peak, against 35 MB unbounded (gap-2). Lands in `PliHelper` and `PliProtocol`.
8. Run helpers from a versioned copy, as iTerm2 copies its server into Application Support under its bundle version (iTermFileDescriptorMultiClient.m:836-881; iTermServerDeleter.swift:11-17). SPEC 6.2 does this. Development builds key the folder by content hash, since rebuilds keep the version string (persistence). Delete a build's folder only after its last helper exits, and check the copy's signature against pli's own before spawning, since pli lends its privacy grants to what it spawns (gap-5). Lands in `PliUI`'s spawner.
9. The reboot layer. A resume restores the conversation, model, agent, permission mode, an active goal and session-scoped scheduled tasks. It reruns no interrupted tool and restores no background Bash or monitors, and flags such as `--settings` and `--plugin-dir` must be passed again (https://code.claude.com/docs/en/sessions) (persistence check, claim 10). Resume on open, never all at launch. Lands in SPEC 6.5, which already says so.
10. Claude's session id changes on `/clear` and on fork, and only hooks and the hook environment report the new one (https://code.claude.com/docs/en/env-vars, `CLAUDE_CODE_SESSION_ID`; https://code.claude.com/docs/en/hooks, SessionStart `source`) (persistence check, claim 9). SPEC 0.2 reads no hooks, so after a `/clear` the session record keeps the id from before it. This is the first reason to revisit the hook route in section 4. Lands in SPEC 6.1 and 6.5.
11. SPEC 7.1 places sockets in `$TMPDIR/pli/`. cmux recorded macOS purging the temp tree under a long-running Claude session (manaflow-ai/cmux CHANGELOG.md:648), and the persistence note proposed Application Support instead. macOS 27's purge policy is unconfirmed. Open, in SPEC 7.1.
12. The helper prefers Darwin alone. An idle Swift process measured 1.4 MB without Foundation and 2.2 MB with it (persistence; unconfirmed by its check, claim 3), and gap-2's helper, built without Foundation, measured the totals above. Whether `PliProtocol`'s JSON control payloads (SPEC 7.2) pull Foundation into the helper is open. Lands in `PliHelper` and `PliProtocol`.

## 4. Agent state

SPEC 9.1 takes Claude Code's own state through OSC 7501, read by the helper. No plugin, no hook and no extra process.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| OSC 7501, the Program Status Protocol, through libghostty-vt in the helper | a published protocol, revision 0.4 of 2026-10-10 (https://www.superlogical.com/rex/docs/build/program-status); its authorship is unconfirmed. libghostty-vt's support is MIT. Fits | Claude Code reports it from 2.1.295. The tracker at https://areweosc7501yet.com/ lists Codex CLI, opencode, Amp, Crush, goose, Kiro CLI and pi among reporters, late October to early November 2026 | none: no process, no cost per event | hooks and screen scraping | adopt: Claude's own state machine, which fails toward idle, for every agent that adopts the protocol |
| A pli hook plugin: a small binary loaded per session through `CLAUDE_CODE_PLUGIN_DIRS`, reporting to the helper's socket | MIT, first party | needs Claude Code 2.1.280 or later; managed policy, `disableAllHooks`, `--safe-mode` and `--bare` can block it | one process per hook event; the claimed 1 ms of CPU each is unconfirmed, and a shell-form hook costs about 3 ms of child CPU (agent-state check, claim 12) | a second state source | skip, later: when session ids across `/clear`, Claude inside tmux, tool-level detail or attached background sessions need it |
| cmux's `claude` wrapper: a PATH shim that adds `--session-id` and an injected `--settings` | GPL-3.0-or-later. Does not fit | active | a shim per launch | the plugin | skip, rejected: with two `--settings` flags Claude reads only one, and the code is GPL |
| Superset's notify hook | MIT. Fits | active | a `curl` to a localhost port per event | the plugin | skip, rejected: it merges hooks into the user's own settings file |
| Worktrunk's Claude Code plugin | MIT OR Apache-2.0. Fits | active | one `wt` process per event | state markers | skip, rejected: it writes `.git/config` on every turn, which wakes pli's git watcher |
| Claude Squad | AGPL-3.0. Does not fit | last commit 2026-11-13 | a `tmux capture-pane` per session every 500 ms | state detection | skip, rejected: polling and screen scraping |
| Crystal | MIT. Fits | deprecated in February 2026 | a `claude -p` stream per session | state detection | skip, rejected: it drives stream JSON, not the interactive TUI |
| Claude Code mods, JavaScript hooks inside Claude (2.1.287 and later) | part of Claude Code | current | in process | the plugin | skip, rejected: full user permissions and a JavaScript codebase |
| `claude agents --json` | part of Claude Code; documented as the supported outside read | current | a Claude CLI process per call | state polling | skip: polling breaks the idle budget, and SPEC 9.1 needs no outside read |
| Conductor | closed source | not recorded | not recorded | state detection | skip: its method is unconfirmed |

Facts and nuances, and where they land:

1. The probe needs both effects. libghostty-vt answers `OSC 7501 ; ?` only while both `GHOSTTY_TERMINAL_OPT_PROGRAM_STATUS` and `GHOSTTY_TERMINAL_OPT_WRITE_PTY` are set, with a fixed reply naming the five states and three kinds (include/ghostty/vt/terminal.h:2623-2644 at vt-1.0.1) (agent-state check, claim 3). Claude sends XTVERSION, the Kitty keyboard query, the 7501 query and a DA1 sentinel in one batch, and a DA1 reply that arrives first settles the protocol off for the life of the process (agent-state check, claim 4). Callbacks run inside `ghostty_terminal_vt_write`, so one terminal answering both keeps the order (gap-4). Lands in `PliHelper` setup, before the child starts.
2. A daemon-hosted Claude session probes again on every attach and every focus-in after a blur. The default backend probes once (agent-state check, claim 4). libghostty-vt answers every time once the callback is set. Lands in `PliHelper`, which keeps the callback set for the life of the session.
3. Upstream Ghostty's app drops OSC 7501 and never answers the probe (ghostty-org/ghostty src/termio/stream_handler.zig:383-389), so Claude falls back to its title glyph and OSC 9;4 there (agent-state check, claim 2). Under pli's identity neither fallback exists. Once the probe is answered Claude draws no status glyph in the title, and it sends OSC 9;4 only to Ghostty 1.2.0 or later, iTerm2 3.6.6 or later and ConEmu (agent-state check, claims 8 and 9). SPEC 9.1's fallback is the foreground process group instead. Lands in `PliState`.
4. Leaked variables switch reporting off. A leaked `TMUX` sends Claude's query to tmux. A leaked `CLAUDE_CODE_SESSION_KIND=bg` settles reporting off. `CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1` turns it off. IDE variables outrank `TERM_PROGRAM` in Claude's terminal detection (gap-4). SPEC 6.2 strips six terminal families and two Claude variables; gap-4 lists more to strip, among them `TMUX`, `TMUX_PANE`, `STY`, `ZELLIJ*`, `VSCODE_*`, `TERMINAL_EMULATOR`, `LC_TERMINAL` and the Claude session set. Lands in SPEC 6.2.
5. Claude reports idle after an interrupt, done after a completed turn, and working while background work is still awaited, from 2.1.326 (agent-state check, claim 5; https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md). The protocol says to report idle on an interrupt. Lands in `PliState`'s reducer.
6. Claude's kernel process name is its version string, such as `2.1.330`, because the native installer launches through a symlink. Match on the executable path from `proc_pidpath`, which ends in `claude/versions/` and a version, never on the name "claude" (agent-state check, claim 11). Lands in SPEC 9.1's foreground fallback.
7. If the hook route returns: Stop never fires on a user interrupt, though SubagentStop can fire for an interrupted subagent (https://code.claude.com/docs/en/hooks) (agent-state check, claim 6). In a main session the permission dialog opens at once and a PermissionRequest hook races it, so a hook cannot hide the terminal prompt (ios-client check, claim 7). The `permission_prompt` notification fires about 6 seconds after the prompt and `idle_prompt` about 60 seconds after a turn ends, both late by design (agent-state check, claim 7). Take cmux's event list as the reference set (manaflow-ai/cmux Resources/bin/cmux-claude-wrapper:2150-2183) and Superset's frozen-port lesson: report to a stable socket path owned by the long-lived process, never to a port (Superset plans/agent-hook-url-frozen-port.md). SPEC 7.1's socket per helper already has a stable path. Lands in the hook route, if it returns.

## 5. Git

SPEC decision 4: worktree lifecycle through `wt` (the owner's call), status reads through the user's `git`, change detection through FSEvents.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| The user's git CLI | GPL-2.0; pli runs the user's own binary and ships none of it. No duty | Apple ships git with Xcode and the Command Line Tools; upstream v2.54.0 was tagged 2026-04-19 | 0 in pli; a child's memory leaves with it. A spawn costs about 3.4 ms through the resolved binary, and the `/usr/bin/git` xcrun shim adds 5.8 ms a call (git-worktrees check, claim 12). A status in a 4,002-file linked worktree took 10 ms (gap-6) | any git library | adopt: the reference behavior for config, filters, hooks, index formats and ref backends, and a crash or hang stays in a child |
| Worktrunk, `wt` 0.81 or later | MIT OR Apache-2.0; the user installs it and pli ships none of it. No duty | v0.81.0 on 2026-10-20, v0.82.0 on 2026-11-20 | 0 in pli; one process per lifecycle action | pli's own create and remove logic, path template and hooks | adopt: the owner's call; one tested path for create and remove with the user's template and hooks |
| libgit2 1.9.7 (libgit2/libgit2) | GPL-2.0 with a linking exception, which permits linking into an MIT app | v1.9.7 on 2026-08-13; v2.0.0-rc.1 on 2026-10-14 | about 1.1 MB on arm64; Xcode's 1.9.3 dylib is 1,091,328 B | git reads | skip, rejected: it fails split and sparse indexes, drops the untracked cache and fsmonitor data on write, runs no hooks, has no dirty gate on removal, and a crash takes pli down |
| SwiftGit2 | not recorded | last release 0.6.0 on 2019-05-24; pins libgit2 1.1.0 of 2020-10-12 | bundles libgit2, OpenSSL and libssh2 sources | git reads | skip, rejected: stale since 2019, with no worktree wrapper found |
| SwiftGitX | not recorded | 0.4.0; releases from 2025-11 to 2025-12; pins libgit2 1.9.2 exactly | a libgit2 build | git reads | skip, rejected: libgit2's gaps, and no worktree API |
| gitoxide, crate `gix` 0.90.0 (GitoxideLabs/gitoxide) | MIT OR Apache-2.0. Fits | 0.90.0 on 2026-10-22; a release about every two weeks | a Rust static library behind a hand-written C ABI, and a Rust toolchain in the build; size not measured | git reads and lifecycle | skip, rejected: no hooks, no move or repair, no reftable or SHA-256, no status acceleration, and a Rust toolchain for a Swift app |
| An in-process index scan, as cmux's sidebar does | not applicable; cmux is GPL and read for ideas | not applicable | none | `git status` on small repositories | skip, rejected: it reimplements git and skips git's racy content check |

Corrections and facts:

- libgit2 parses only the TREE, REUC and NAME extensions and skips other extensions that start with an uppercase letter. Any extension that starts otherwise fails the read with "unsupported mandatory extension", which covers a split index (`link`) and a sparse index (`sdir`) (libgit2/libgit2 src/libgit2/index.c:2707-2727 at v1.9.7; git/git read-cache.c:70, 75). Its write emits TREE, NAME and REUC only (index.c:3255-3265), and 2.0.0-rc.1 behaves the same (git-worktrees check, claim 1).
- gitoxide, corrected: gix 0.90.0 can remove a linked worktree, through `Repository::remove_worktree` in src/worktree/remove.rs of the published crate. It cannot move or repair one and runs no hooks (crate-status.md:55, 193) (git-worktrees check, claim 2).
- Field practice. Worktrunk is Rust, where gitoxide is native, and still runs `git` for every git operation, using `gix-url` only to parse remote URLs (Worktrunk Cargo.toml:245 at v0.81.0). Zed's git crate names no `git2` or `gix` and shells out (zed-industries/zed crates/git/src/repository.rs:1886-1900, 2224-2235). cmux, corrected: its Changes panel shells out, but its sidebar parses the index and compares `lstat` per entry, falling back to `git status` past 4,096 entries, a 32 MB index or 100 ms of scanning (manaflow-ai/cmux Packages/macOS/CmuxGit/Sources/CmuxGit/Parsing/GitMetadataService+Index.swift:21-27, 213-216; Status/GitMetadataSafety.swift:25-27) (git-worktrees check, claim 3).

Nuances, and where they land:

1. Resolve git from the login shell. A Dock-launched app gets launchd's `PATH`, `/usr/bin:/bin:/usr/sbin:/sbin`, which lacks the Homebrew directory where `wt` usually lives. `/usr/bin/git` is an xcrun shim, so run `xcrun --find git` when the login `PATH` gives it (git-worktrees check, claim 12). SPEC 10.1 says the same. Lands in `PliGit`.
2. Every read passes `-c core.fsmonitor=false` and runs with `GIT_OPTIONAL_LOCKS=0` (SPEC 10.1). Zed disables fsmonitor so a repository's config cannot run a hook command through it, and adds `--no-optional-locks` (zed-industries/zed crates/git/src/repository.rs:3805-3819). A lock-free status writes nothing, so pli's own reads never wake its watcher (gap-6). Lands in `PliGit`.
3. The racy index. Git built without `USE_NSEC` treats an entry as racily clean when its file's mtime second is at or after the index file's, and Apple's build follows the seconds rule (git/git read-cache.c:354-367) (git-worktrees check, claim 5). A lock-free status never rewrites the index (builtin/commit.c:1634-1658). In a scratch worktree of 3,000 files, status cost 110.5 ms right after `git worktree add` and 6.6 ms after one `git update-index -q --refresh` (git-worktrees). The rewrite must land in a later second than the files' mtimes (git-worktrees check, claim 6). SPEC 10.3 runs the refresh once after create; it should first wait a second past the checkout. Lands in `PliGit`.
4. Use `wt`'s machine forms: `wt -C <main> switch --create <branch> --base <base> --no-cd --format=json` with stdin from `/dev/null`, and `wt -C <main> remove --foreground --format=json <path>`, reading `branch_outcome` (Worktrunk docs/src/content/docs/switch.md:38-46; src/commands/worktree/types.rs:439-470 at v0.81.0). Lands in `PliGit` (SPEC 10.3).
5. `wt list` stays out of the live rows. Per worktree it schedules about fourteen kinds of task and writes a cache keyed by SHA under `.git/wt/cache/` (src/commands/list/collect/types.rs:32-116). SPEC 10.2 excludes `.git/wt/` from watching for this reason. Lands in `PliGit`.
6. Approvals, corrected. Without a terminal `wt` cannot prompt, but `--yes` skips approval prompts, and commands already approved run without one (src/cli/mod.rs:296-304; src/commands/command_approval.rs:43-66) (git-worktrees check, claim 11). pli does not pass `--yes`, so approving a repository's commands stays with the user, and a `NotInteractive` failure reruns the command in a new leaf where the prompt works. Lands in `PliGit` and SPEC 10.3.
7. Gaps neither tool covers. `wt remove` refuses a lock even with `--force`, gates dirty and untracked files, and deletes a branch only when integrated (src/git/remove.rs:478-524) (git-worktrees check, claim 9). Neither git nor `wt` checks commits that only a detached HEAD holds, and `git worktree remove` deletes the admin folder with that worktree's `logs/HEAD`, so such commits become unreachable (git/git builtin/worktree.c:149-162, 1426) (git-worktrees check, claim 10). SPEC 10.3's removal check covers orphaned commits. Worktrunk 0.82.0 writes `refs/wt-backup/<branch>` on a forced removal (CHANGELOG.md:7 on main), so pli shows the recovery command when it is present. Lands in `PliGit` and SPEC 10.3.

## 6. File watching

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| FSEvents, used directly | Apple system framework; no duty | current; dispatch-queue scheduling is the live API, run-loop scheduling deprecated since macOS 13 (FSEvents.h:1162 in the macOS 27.2 SDK) | 0 binary. 22 quiet streams added 0.5 to 0.7 MB and used 0.00 to 0.05 ms of CPU with 0 callbacks in 600 s; 1.0 to 1.6 µs of CPU per delivered event (gap-6) | nothing; about 250 lines of pli code | adopt: exclusions, `NoDefer`, file events, raw paths and a serial queue, with no wrapper in the way |
| EonilFSEvents | MIT. Fits | the upstream repository and its package index page return 404; an unofficial mirror, izackp/EonilFSEvents, was made on 2026-03-04 from tag 0.1.7 of 2022-12-08 | 1,494 source lines | the C calls | skip, rejected: a dead upstream, though it is the only wrapper with exclusion paths |
| Witness (njdehoog/Witness) | MIT. Fits | last commit 2019-05-10, last release 0.1.3 | 260 lines | the C calls | skip, rejected: deprecated run-loop scheduling and no exclusions |
| FSEventsWrapper (Frizlab/FSEventsWrapper) | MIT. Fits | 2.1.0 on 2023-07-18 | 466 lines | the C calls | skip, rejected: no exclusions, and the global concurrent queue by default |
| AsyncFileMonitor (CleanCocoa/AsyncFileMonitor) | MIT. Fits | 2.1.0, last commit 2026-09-03 | 893 lines plus swift-collections; macOS 15 or later | the C calls, as an async sequence | skip, rejected: no exclusions, `NoDefer` or `WatchRoot`, and a floor above SPEC's macOS 14 |
| FileMonitor (aus-der-Technik/FileMonitor) | MIT. Fits | 1.2.1 on 2025-10-15 | 798 lines, Linux code included | the C calls | skip, rejected: hard-coded flags, the main queue by default, no exclusions |
| watchman (facebook/watchman, now meta/watchman) | MIT. Fits | very active: weekly tags, v2026.11.16.00 on 2026-11-16; 263 open issues | a separate daemon with no macOS release asset. The Homebrew build pulls edencommon, fb303, fbthrift, fmt, folly, glog, pcre2 and Python, about 25.5 MB of compressed arm64 bottles before Python and folly's own dependencies. It holds an in-memory tree of every watched file | pli's watcher, behind a query protocol | skip: pli would still need its own fold, so it replaces nothing pli lacks |
| git's fsmonitor daemon | GPL-2.0, part of git; not shipped by pli | ships with git | 13 threads and 2.7 MB of footprint per worktree; it sets no exclusions | git's stat walk inside `status` | skip: no gain for lock-free reads; keep `-c core.fsmonitor=false` |
| kqueue vnode sources, `DispatchSource.makeFileSystemObjectSource` | Apple libdispatch; no duty | current | one descriptor per path, not recursive | FSEvents for single paths | skip, rejected: git replaces files by rename, so a file source fires once and goes deaf |
| SKQueue (daniel-pedersen/SKQueue) | MIT. Fits | v1.2.1 on 2020-05-05 | 135 lines | kqueue calls | skip, rejected: dispatch sources already cover it |

Facts and nuances from gap-6, all measured on synthetic repositories. Each lands in `PliGit` (SPEC 10.2) unless the line says otherwise.

1. Exclusions are the only lever on delivered volume. 10,000 files written into an excluded folder delivered 0 callbacks at file or directory granularity, against 10,101 events unexcluded. They do not lower fseventsd's own CPU, about 1 s per 10,000 created files. SPEC 10.2 states it.
2. A ninth exclusion path makes `FSEventStreamSetExclusionPaths` return false and leaves the stream with no exclusions at all (FSEvents.h:1420-1435 in the macOS 27.2 SDK). Paths must be set before the stream starts. They match whole path components, resolve symlinks, and work for folders that do not exist yet, so the build-output folders a worktree's ignore rules name, such as `node_modules` and `dist`, can be declared before they appear. Lands in `PliGit`.
3. Latency merges trickles, not bursts. 50 edits 200 ms apart gave 50, 42 and 11 callbacks at 0.05, 0.25 and 1.0 s. No callback ever carried more than 32 events, so a burst streams out about 0.3 ms apart at any latency. The 32-event cap is observed on macOS 27.0, not documented. SPEC 10.2's one-shot fold timers follow from it.
4. `NoDefer` on every stream. With it, the first event after quiet arrived within 16.2 ms in all 24 trials; without it, it waited up to the latency plus 12 ms. This corrects the git-worktrees note, which left the flag off. SPEC 10.2 sets it.
5. `WatchRoot` only on git-directory streams. Each `WatchRoot` stream holds one descriptor per path component up to `/System` plus a kqueue, 18 here and 383 for 22 streams. Under a 256-descriptor soft limit, 6 of 22 streams failed to start with no message. Without `WatchRoot`, a removed root still arrives as an event on the root path, flagged as removed and as a directory. SPEC 10.2 sets it this way.
6. Not yet in SPEC 10.2. Check the result of `FSEventStreamStart` and `FSEventStreamSetExclusionPaths` on every stream, and mark the row unwatched on failure. Raise the soft `RLIMIT_NOFILE` at launch to `OPEN_MAX`, 10,240, since a Dock-launched app likely starts at 256 (inferred from launchd's limit, not measured in a launched app). Skip a worktree whose `worktrees/<id>/locked` holds "initializing", because the git-directory fold fired 84 to 134 ms before `git worktree add` finished (git/git builtin/worktree.c:528-532, 603-604). Count events per fold, in place of a 4,096-path copy bound that a 32-event callback never reaches. Lands in `PliGit` and the app's launch.
7. Rebuilding a stream from the old stream's last event id replays the gap with the new exclusions applied (FSEvents.h:124-131). Lands in `PliGit`.
8. A flood of 100,000 files at about 16,000 a second raised no drop flags at either latency. The rescan path for `MustScanSubDirs` stays, untested in practice.

## 7. Command palette matching

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| fzy's scorer (jhawthorn/fzy), ported to Swift | MIT; the notice stays in the file and in the bundle. Fits | upstream v1.1, last commit 2025-07-29, one main author; the port is pli's | 112 lines, a 4,856-byte object of which 4,208 bytes are machine code; 44.7 µs per keystroke at 500 candidates, not rerun by the claim check (small-deps) | any fuzzy package | adopt, ported: affine-gap scoring with highlight positions, small enough to own (SPEC 4 `PliMatch`) |
| fzf's v2 algorithm (junegunn/fzf), ported | MIT. Fits | very active, monthly releases; v0.75.0 on 2026-11-19 | about 250 to 350 Swift lines (estimate) | the fzy port | skip: built for long mixed lists, and pli's list is hundreds of items |
| Zed's `fuzzy` and `fuzzy_nucleo` crates (zed-industries/zed) | GPL-3.0-or-later; `fuzzy_nucleo` wraps nucleo-matcher, which is MPL-2.0. Does not fit | active | Rust | the fzy port | skip, rejected: GPL-3.0-or-later |
| nucleo (helix-editor/nucleo) | MPL-2.0, file-level copyleft | last release 0.4.0 in 2024-02; commits to 2026-06 | a Rust toolchain and an FFI dylib | the fzy port | skip, rejected: MPL-2.0 Rust behind a foreign interface |
| cmux's palette matcher: nucleo through `dlopen`, plus a 1,087-line Swift fallback | GPL-3.0-or-later. Does not fit | active | a dylib and a fallback | the fzy port | skip, rejected: the heavy end of the range, and GPL |
| Ifrit | MIT with Apache-2.0 parts | v4.0.0, one main author | 1,710 lines | the fzy port | skip, rejected: mixed licenses and typo-tolerant Bitap matching, where a palette wants subsequence matching |
| fuse-swift | Apache-2.0. Fits | 2.0.0-rc.1 only, one contributor | 3,318 lines | the fzy port | skip, rejected: Bitap matching, release candidate only |
| ordo-one/FuzzyMatch | Apache-2.0. Fits | 1.4.0 in 2026-06, five contributors | 8,448 lines; macOS 14 or later | the fzy port | skip, rejected: 8,448 lines built for financial instrument search |

Facts and nuances, and where they land:

1. The claim check corrected the test count. fzy's test/test_match.c:45-200 holds 51 assertions in 19 tests, and the whole file holds 60. The port's 33 checks cover 46 of the 51. It skips the three empty-query assertions and two of the three long-string assertions, and four of those five would fail, because the port returns nil where fzy returns `SCORE_MIN`, negative infinity (src/match.h:12; src/match.c:111-126) (small-deps check, claim 1). PLAN milestone 2 counts "fzy's 33 upstream cases". The honest target is the 51 assertions, with the nil returns written down as a deliberate difference. Lands in `PliMatchTests`.
2. Case folding differs. fzy's `has_match` lets an uppercase query character match only an uppercase candidate character (src/match.c:14-29), while the port lowercases both sides, and no upstream test covers it (small-deps check, claim 1). Lands in `PliMatch`: pick the rule pli wants and test it.
3. The bench is a cold-scan upper bound on random, unseeded, short candidates, allocation included (small-deps check, claim 2). At pli's scale the matcher costs under 0.1 ms, and one animation frame at 120 Hz is 8.3 ms.
4. Weights. fzy favors a match after `/` (0.9) over a word start after a space (0.8) (src/config.def.h:7-14), a path bias that suits branch names. fzf favors whitespace boundaries (junegunn/fzf src/algo/algo.go:112-146). Rank pli's real command list both ways and keep the weighting whose top hit matches intent more often (small-deps). Lands in `PliMatch`.
5. Ghostty's palette uses no library: a case-insensitive substring match, then an initials match over word starts (ghostty-org/ghostty macos/Sources/Features/Command Palette/CommandPalette.swift:434-472). SPEC 13 puts an exact prefix tier above fzy's score and recency below it, and PAT-ASSIST-014 asks the palette to rank likely commands first and show each shortcut. Lands in `PliMatch`.

## 8. Icons: Lucide packaging

The brief allows Lucide only and asks for the cleanest way to ship it in AppKit with its license. SPEC 15.3 sets Lucide at 12 pt as template images, with no arrow, chevron or move glyphs.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| Lucide SVGs from lucide-static 1.77.0, copied per glyph and compiled into an asset catalog | ISC for Lucide, "Copyright (c) 2026 Lucide Icons and Contributors", plus MIT for a listed set of Feather-derived icons, "Copyright (c) 2013-present Cole Bemis" (https://github.com/lucide-icons/lucide/blob/main/LICENSE). Fits | 1.77.0 published 2026-11-20; 657 versions since 2021-10-01, a release most days; 2,098 unique icons | about 2.6 KB per icon in `Assets.car`: 20 icons compiled to 52,552 B | icon packages and renderers | adopt: only the glyphs pli draws, as template images AppKit renders natively |
| JakubMazur/lucide-icons-swift | ISC. Fits | daily automatic releases, one contributor | all 2,098 icons as PDFs, 2.57 MB raw | the copied SVGs | skip, rejected: every icon, no template intent, and force-unwrapped statics |
| ajaxjiang96/lucide-swift | ISC. Fits | daily automatic releases | 2,494 generated Swift files | the copied SVGs | skip, rejected: SwiftUI only, which SPEC 4 keeps out of version 1 |
| SwiftDraw | Zlib. Fits | active, 0.30.0 on 2026-11-18 | 33,689 lines | AppKit's SVG rendering | skip, rejected: AppKit already renders Lucide's subset |
| A first-party SVG path renderer | MIT, first party | written for the research | 148 lines without blanks and comments, 15.6 KB of object code; builds a path for all 2,098 icons | AppKit's SVG rendering | skip, later: only stroke widths that change while animating would need it, and nothing asks for them |

Nuances, and where they land:

1. Compile; do not load loose files. `actool` stores a 1x and a 2x gray template raster plus the compressed vector for each SVG (small-deps). Loose SVG through `NSImage(contentsOf:)` loaded on macOS 27 in one probe, but Apple does not document it (forum reports date it to macOS 14, https://developer.apple.com/forums/thread/740218), and the claim check left the pixel match unconfirmed, one icon at one size (small-deps check, claim 5). `scripts/build-app.sh` copies `Resources/icons` as loose files today. The documented route runs `xcrun actool` there. Lands in `scripts/build-app.sh`.
2. Rewrite `width` and `height` to 12 at copy time. With Lucide's stock 24, a 12 pt draw at 1x came from a downsampled raster, 0.028 to 0.100 mean alpha away from the vector. With 12, the 2x rendition matched exactly and the 1x rendition came within 0.002 to 0.007, close but not exact, as the claim check corrected (small-deps check, claim 6). Lands in the icon copy step.
3. The stroke at 1x. At 12 pt on a 1x display a 2-unit stroke is one pixel wide, so a stroke centered on an even grid coordinate splits into two half-bright pixels. At 2x nothing splits. The geometry is confirmed. The note's count of 35 of 78 strokes cannot be reproduced, though a recount over 20 icons found the same share, about half (small-deps check, claim 7). Three routes stay open for the canvas round: A, the stock stroke (recommended); B, a 2.5-unit stroke that matches SF Mono's stems; C, hand-fitted 1x SVGs in per-scale slots. Route C's fitted strokes live only in the 1x raster, because the catalog keeps the 2x file as its vector, so those icons must draw at exactly 12 pt (small-deps check, related finding). Lands in `Resources/icons`.
4. State marks are drawn shapes, never Lucide's `dot` or `circle`. Lucide says fills are not supported (https://lucide.dev/guide/lucide/advanced/filled-icons), and constraints.md lists glyphs standing in for an icon system as an anti-pattern. SPEC 9.2 draws them. Lands in `PliUI`.
5. Tint by brightness, never by the accent (SPEC 15.1). Keep arrow, chevron, move and corner glyphs out of the subset (SPEC 15.3). Lands in `Resources/icons` and `PliUI`.

## 9. Shortcuts

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| Main-menu key equivalents, `NSMenuItem` | AppKit; no duty | system | none | shortcut packages | adopt: the whole SPEC 14 map, with menu listing, Help search, validation and VoiceOver |
| `performKeyEquivalent` in the leaf view, ported from Ghostty's surface view | AppKit; Ghostty's code is MIT. Fits | upstream at v1.4.0 | part of the input port | nothing | adopt, ported: it declines every chord pli's menu owns, so the terminal never swallows one |
| An `NSEvent` local monitor | AppKit; no duty | system | none | nothing | adopt: only where a menu item cannot reach, held by a strong reference |
| Carbon `RegisterEventHotKey`, first party | system; a legacy API with no modern replacement | system | about 50 lines (estimate) | HotKey or KeyboardShortcuts | skip, later: SPEC 14 has no global chord; these lines arrive with one |
| `CGEventTap` global keys, Ghostty's route | system | system | every keystroke in every app passes the tap; Accessibility permission | Carbon hotkeys | skip, rejected: Accessibility and a tap on every keystroke system-wide |
| soffes/HotKey | MIT. Fits | v0.2.1 in December 2024, one author | 1,144 lines, 615 of them a key code enum | first-party Carbon calls | skip: it wraps about 40 lines of Carbon |
| sindresorhus/KeyboardShortcuts | MIT. Fits | 3.1.0 in September 2026, active | 4,697 lines: a recorder in SwiftUI and Cocoa, storage in `UserDefaults`, conflict checks | a recorder of pli's own | skip, later: it earns its size only with a user-editable keymap, and its SwiftUI recorder would be pli's first SwiftUI code |

Nuances, and where they land:

1. Key equivalents reach views before the menu. AppKit sends `performKeyEquivalent:` down the key window's views until one returns YES, then to the menu bar, and only then to `keyDown:` (Cocoa Event Handling Guide, "The Path of Key Events", https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/EventArchitecture/EventArchitecture.html). Ghostty's surface view checks its bindings, tries the menu first, and passes everything else to the terminal, special-casing Control-Return and Control-slash (ghostty-org/ghostty macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift:1295-1445). Claude Code binds Control-Enter to send at once (https://code.claude.com/docs/en/keybindings), so the pass-through matters. Lands in `PliUI`'s leaf view.
2. Command-C copies a local selection or passes through. Command-K clears scrollback on the primary screen and passes through on the alternate screen. Claude Code's fullscreen mode draws its own selection and binds both keys (gap-1, gap-4; https://code.claude.com/docs/en/fullscreen). Lands in `PliUI` and SPEC 14.
3. Hold any local monitor strongly. KeyboardShortcuts found weakly held monitors deallocated and silently stopped on some macOS 26 and 27 builds (sindresorhus/KeyboardShortcuts Sources/KeyboardShortcuts/Utilities.swift:72). Lands wherever pli installs one.
4. If a global chord arrives. The Carbon call needs no permission dialog by its maintainer's account (readme.md:259-266), which no Apple page confirms (small-deps check, claim 8). macOS 15.0 refused hotkeys whose only modifiers were Option or Option-Shift, and 15.2 beta 2 lifted that (https://developer.apple.com/forums/thread/763878), so every global chord includes Command or Control. Ghostty's event tap also polls `AXIsProcessTrusted()` once a second until trust arrives, a timer at idle (macos/Sources/Features/Global Keybinds/GlobalEventTap.swift:41-63). The small-deps note proposed one chord that brings pli forward on the next waiting session; that is the owner's call. Lands in SPEC 14 if adopted.

## 10. Persistence for favorites and session restore

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| Codable JSON in Application Support, written with `.atomic` | Foundation; no duty | system; `.atomic` writes to an auxiliary file and then replaces the original (https://developer.apple.com/documentation/foundation/nsdata/writingoptions/atomic) | none; a few kilobytes | databases | adopt: readable, diffable and testable, one writer per file (SPEC 17) |
| `UserDefaults` | Foundation; no duty | system | none | a preferences file | adopt: font size and the Option setting only (SPEC 17) |
| SQLite through the system library | public domain, in macOS | system | none in pli | the JSON file | skip, later: when a real index exists, such as searching past Claude sessions from the palette |
| GRDB.swift | MIT. Fits | very active: 7.12.0 on 2026-11-01, its author with 10,998 commits | 167 files and 2.59 MB of Swift source; binary size unconfirmed | the JSON file | skip: query and observation machinery for fewer than a hundred records |
| Core Data and SwiftData | Apple; no duty | system | a schema and migrations | the JSON file | skip: a schema for a few kilobytes |
| `NSKeyedArchiver` and binary property lists | Foundation; no duty | system | none | the JSON file | skip: opaque to the CLI, the helper and a later client |
| macOS window restoration | AppKit; no duty | system | none | pli's own restore | skip: one full-screen window, with nothing to restore |
| cmux's autosave on an 8-second timer | GPL, read for ideas | not applicable | a main-queue wake every 8 s | saving on change | skip, rejected: a repeating timer at idle |

Nuances, and where they land:

1. Write on structural change only, coalesced, never on a clock. SPEC 17 writes after 500 ms of quiet. agterm saves on structural change and deliberately not on every OSC 7 report, "because OSC 7 fires on every prompt redraw" (umputun/agterm ARCHITECTURE.md:18). Lands in `PliState`.
2. The claim check confirmed that cmux's timer repeats every 8 seconds and skips the write when state is unchanged, so it rewrites an unchanged session about once a minute (manaflow-ai/cmux Sources/SessionAutosaveCoordinator.swift:104-106) (small-deps check, claim 12). cmux needs it because its terminals die with the app. pli's helpers hold that state live (persistence).
3. Carry a `version` field, decode missing keys to defaults, and on a decode failure move the bad file aside and start from defaults, as cmux falls back when its snapshots are unreadable (CHANGELOG.md:232). `.atomic` survives a crash, not a power loss without a sync (persistence). Lands in `PliState`.
4. Write no terminal contents to disk in version 1 (persistence; SPEC 6.5). Lands in `PliState` and `PliHelper`.

## 11. Logging and crash reporting

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| `os.Logger` | Apple unified logging; no duty | system, macOS 11 and later | debug messages stay in memory at very low cost, and dynamic strings are redacted by default (https://developer.apple.com/documentation/os/generating-log-messages-from-your-code) | `print` and log files | adopt: one subsystem, the bundle id, with a handful of categories; hot paths log at debug only |
| `OSSignposter` | Apple; no duty | system, macOS 12 and later | the `.dynamicTracing` category keeps signposts off until a tool records (os/signpost.h:322-332 in the macOS 27.2 SDK) | custom timing | adopt: named intervals for SPEC 16.3's swap, resize, palette and git measures |
| The system's crash reports | macOS; no duty | system | none | crash SDKs | adopt: macOS writes `.ips` reports for the app and each helper (https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs) |
| A MetricKit subscriber that writes each payload as local JSON | Apple; no duty | system; diagnostics from macOS 12, daily metrics from macOS 26 | about 30 lines (estimate) | nothing | skip, later: it adds hang and CPU-exception diagnostics and a daily CPU and memory figure from real use; delivery to a locally signed build is unconfirmed |
| Sentry (sentry-cocoa) and similar SDKs | MIT. Fits | active | a framework plus network traffic | the system's reports | skip, rejected: it sends data off the machine for a personal tool |

Nuances, and where they land:

1. Ghostty creates one `Logger` per type with the bundle id as its subsystem (ghostty-org/ghostty macos/Sources/App/AppDelegate.swift:4, 15). Lands in every target.
2. cmux ships sentry-cocoa 9.3.0 and posthog-ios 3.41.0 (manaflow-ai/cmux Package.resolved), and both send data off the machine. Zed writes crash minidumps from a sidecar process and uploads them through Sentry when telemetry is on (zed-industries/zed docs/src/development/debugging-crashes.md:8-19). pli borrows only the local-first idea, through MetricKit if it comes (efficiency).
3. MetricKit's open items: whether payloads reach a locally signed build, and whether the "Share with App Developers" setting gates them. The test adds the subscriber to a debug build, crashes on purpose, and looks for a payload on the next launch (small-deps). macOS 27 adds asynchronous sequences on `MetricManager` (https://developer.apple.com/documentation/metrickit) (efficiency).

## 12. Update delivery and signing

SPEC 18: no updater in version 1. Local builds sign with the owner's personal Apple Development identity and install by atomic swap to `~/Applications/pli.app`. A public build needs the owner's own Developer ID, never a company team, and ships through notarized GitHub releases.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| No updater; the owner builds from source | not applicable | not applicable | no wakes, no feed, no keys | an updater | adopt: SPEC 18 |
| Sparkle 2 (sparkle-project/Sparkle) | MIT, plus BSD-2-Clause for bsdiff and `SUSignatureVerifier.m`, MIT for sais-lite and zlib for the ed25519 code; the BSD notices must be reproduced in binary distributions. Fits | very active, about monthly: 2.10.1 on 2026-10-25, 2.11.0-beta.1 on 2026-11-17; a main maintainer with 1,954 commits and more than 100 contributors | the arm64 slices of Sparkle 2.9.0's five binaries total 1,143,968 B, so an arm64-only pli carries about 1.5 MB of framework; the Swift package is a prebuilt binary target, a 10.2 MB zip, macOS 12 and later; memory not measured | manual updates | skip, later: when other people run pli and ask for automatic updates |
| A notarized zip or disk image on GitHub Releases | not applicable | not applicable | none in the app; it needs the Apple Developer Program at $99 a year, a Developer ID, the hardened runtime and `notarytool` | Sparkle's feed | adopt: the channel SPEC 18 names for public builds |
| An on-demand "Check for Updates" that reads the GitHub releases API | first party | not applicable | about 40 lines, no timer | Sparkle | skip, later: with the first public release |
| A Homebrew cask in a personal tap | not applicable | not applicable | none in the app | a manual download | skip, later: after the first public release |
| A cask in Homebrew's official tap | not applicable | not applicable | none in the app | a personal tap | skip, later: gated on Homebrew's notability rules and a build that passes Gatekeeper |
| Signing with the owner's personal Apple Development identity | not applicable | an Apple-issued certificate, renewed yearly | none | ad hoc signing | adopt: its default requirement pins the identifier and the certificate, so privacy grants survive rebuilds (SPEC decision 13) |
| Ad hoc signing | not applicable | not applicable | none | not applicable | skip, rejected: its designated requirement is the build's cdhash, so every rebuild asks again for each protected folder |
| A self-signed code signing certificate | not applicable | not applicable | a keychain change, maybe a trust setting | an Apple-issued identity | skip, later: a backup identity only, since local network privacy asks for an Apple-issued identity (TN3179) |
| `SMAppService` or a launchd job for helpers | Apple; no duty | system | a Login Items entry and launchd's code requirement | `posix_spawn` with `POSIX_SPAWN_SETSID` | skip, rejected: no attribution gain, and a re-registration whenever the signature changes |

Facts and nuances, and where they land:

1. Sparkle at idle. Automatic checks start only after a permission prompt. The scheduler is a one-shot wall-clock dispatch timer, re-armed after each check, with a one-day default and a one-hour floor, and with automatic checks off no timer runs (sparkle-project/Sparkle Sparkle/SPUUpdaterTimer.m:33-38; SPUUpdater.m:503-592; SPUUpdaterSettings.m:377-414 at 2.9.0) (small-deps check, claim 9). If it is adopted: `SPUStandardUpdaterController` with the stock interface, the XPC services removed, which a non-sandboxed app may do (https://sparkle-project.org/documentation/), automatic checks off by default, EdDSA keys with the private key in the Keychain, and an appcast over HTTPS. Ghostty wraps Sparkle in 1,605 lines of its own update interface (ghostty-org/ghostty macos/Sources/Features/Update/); pli would not.
2. Gatekeeper. Since macOS 15, Control-click no longer overrides Gatekeeper for software that is not signed correctly or notarized; the user goes through Privacy and Security in System Settings (https://developer.apple.com/news/?id=saqachfa) (small-deps check, claim 11). A build made on the Mac that runs it is not downloaded, so it needs no notarization (https://support.apple.com/guide/security/gatekeeper-and-runtime-protection-sec5599b66df/web). What happens when a local build is copied to another Mac is unconfirmed.
3. Homebrew 5.0.0 deprecated casks without code signing and the `--no-quarantine` flag, and planned to disable official casks that fail Gatekeeper in September 2026 (https://brew.sh/2025/11/12/homebrew-5.0.0/). The disables followed: homebrew-cask merged them on 2026-10-11 under the reason "does not pass the macOS Gatekeeper check" (https://github.com/Homebrew/homebrew-cask/pull/293425) (small-deps check, claim 10). An official cask needs a build that passes Gatekeeper (https://docs.brew.sh/Acceptable-Casks).
4. Developer ID certificates need the Account Holder role, and notarization runs through `notarytool`; `altool` uploads stopped on 2023-11-01 (https://developer.apple.com/developer-id/).
5. Signing details. An Apple Development signature's default requirement pins the identifier and the leaf certificate's common name, so a renewal that changes the name costs one prompt per protected folder (TN3127, https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements; apple-oss-distributions/Security OSX/libsecurity_codesigning/lib/drmaker.cpp:121-148) (gap-5). `scripts/build-app.sh` signs the helper and the CLI with explicit identifiers, then the bundle, and swaps the bundle into place with one `renamex_np` call, as gap-5 recommends. Two of gap-5's points are not in it yet: `--timestamp=none`, since codesign may otherwise contact a timestamp server and fail without the network (codesign(1)); and moving `pli` from `Contents/Resources/bin` to `Contents/Helpers`, where Apple places helper tools (https://developer.apple.com/documentation/bundleresources/placing-content-in-a-bundle). SPEC 4 still lists `Contents/Resources/bin` and still says the script signs ad hoc, while decision 13 and SPEC 18 name the personal identity. Lands in `scripts/build-app.sh` and SPEC 4.
6. The hardened runtime waits for public builds. It would need Ghostty's resource entitlements, so programs inside pli can still reach the camera, microphone, contacts, calendars, location, photos and Apple Events (ghostty-org/ghostty macos/Ghostty.entitlements:5-17).
7. macOS treats the app as responsible for what it spawns, so a shell in pli that reaches a LAN address raises pli's own local network alert, and `Info.plist` needs `NSLocalNetworkUsageDescription`. Ghostty declares one (macos/Ghostty.xcodeproj/project.pbxproj:564) (ios-client check, claim 10). Lands in `Resources/Info.plist`.

## 13. Motion and capture

Everything here is system code or prior art. SPEC 12 sets the values; Core Animation carries them.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| `CASpringAnimation(perceptualDuration:bounce:)` with additive retargets | QuartzCore; no duty | system, macOS 14 and later | runs in the render server; that the app does no work per animation frame is an inference, still to be measured in the motion pass (PLAN milestone 11) | a spring engine | adopt: additive springs matched a velocity hand-over to 0.000 px, so a retarget keeps position and velocity with no bookkeeping (motion-tech) |
| `CARenderer` | QuartzCore; no duty | system | offscreen | a capture harness | adopt: it captures IOSurface contents and in-flight animations pixel-exact at 2x and 1x, for `PliCapture` (gap-3) |
| `layer.render(in:)` | QuartzCore; no duty | system | offscreen | `CARenderer` for stills | adopt: still captures only, since it draws the model tree and ignores animations (gap-3) |
| SwiftUI's `NSAnimationContext.animate(_:changes:completion:)` bridge | the SwiftUI module, macOS 15 | system | SwiftUI animations drive presentation values in the app process (inference) | Core Animation springs | skip, rejected: SwiftUI, which SPEC 4 keeps off hot paths |
| SwiftUICore's `Spring` | SwiftUICore | system | none | a closed-form spring | skip: additive springs need no spring math |
| `NSAnimationContext` animator proxies | AppKit | system | sets the final view rectangle at once | Core Animation springs | skip, rejected: curves, not additive springs |
| yabai (koekeishiya/yabai) and niri | yabai MIT; niri GPL-3.0-or-later | active | not applicable | not applicable | skip: prior art read for ideas; yabai's resize behind a stand-in (src/window_manager.c:684-695) is the one idea kept |

Nuances, and where they land:

1. `initialVelocity` is in units of the from-to travel per second, measured through `CARenderer` and undocumented by Apple (motion-tech). Lands in `PliUI`'s transition driver.
2. A spring built with `init(keyPath:)` has duration 0 and falls back to the transaction's 0.25 s, so it is cut short. The perceptual initializer sets the settling duration. Set `duration` explicitly to the time the remaining travel drops under a quarter device pixel, 0.456 s for the laptop's longest swap (motion-tech, gap-3). Lands in the spring factory.
3. Motion layers return `NSNull` for every action, as Ghostty's IOSurface layer does (ghostty-org/ghostty src/renderer/metal/IOSurfaceLayer.zig:168-180). Lands in `PliUI`.
4. Build each move's `preferredFrameRateRange` from the screen's `maximumFramesPerSecond`. A hard 120 cap may land at 90 Hz on a 180 Hz display, an inference from Apple's display link docs (motion-tech). Lands in the spring factory.
5. Read `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` at the start of each swap (SPEC 12.2). cmux gates every canvas animation the same way (manaflow-ai/cmux Packages/macOS/CmuxCanvasUI/Sources/CmuxCanvasUI/CanvasRootView.swift:71-76). Lands in `PliUI`'s transition driver.

## 14. The future iOS path

SPEC 7: the protocol is built for a network from the first byte, and a later iOS client reaches the same helpers through a separate bridge process. Nothing below ships in version 1 except Claude Remote Control, which is opt-in per leaf (SPEC decision 8), and `pli attach`, which SPEC 3 already builds.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| libghostty-vt on iOS | MIT. Fits | the same signed XCFramework carries iOS device and simulator slices; the simulator slice is arm64 only | the helper's library; the iOS slices were not measured | a second emulator | skip, later: the preferred core for a phone, with the helper's snapshot format |
| Full libghostty on iOS | MIT. Fits | the upstream build refuses iOS (ghostty-org/ghostty src/build/Config.zig:137-146) | not applicable | not applicable | skip, rejected: impossible without a fork |
| libghostty-spm or cmux's fork on iOS | MIT, beside GPL cmux code | weekly patches, or a product fork | about 50 MB for an iOS GhosttyKit, unconfirmed | libghostty-vt | skip, rejected: third-party patch stacks |
| SwiftTerm (migueldeicaza/SwiftTerm) | MIT. Fits | active, last commit 2026-11-20; ships in Secure ShellFish and La Terminal | iOS 14, macOS 11 and visionOS 1; a UIKit view and a key bar; not measured | pli's own iOS renderer | skip, later: a second emulator is safe only while the helper rehydrates it and stays the source of truth |
| coder/ghostty-web | MIT. Fits | not recorded | a WASM core of about 400 KB; which parts run in WASM is unconfirmed | a native client | skip, later: only for a Home Screen web app route |
| The Tailscale app on the Mac and the phone | not shipped by pli | active; the free Personal plan allows 6 users | none in pli | inbound ports and relays | skip, later: the first route to the Mac; managed policy may block it, and iOS runs one VPN at a time |
| TailscaleKit (tailscale/libtailscale) | BSD-3-Clause. Fits | last commit 2026-11-05; built on tailscale.com v1.104.1 and Go 1.27.1 | not measured; iOS 18.1 and macOS 15 | the Tailscale app | skip, later: a fallback where a VPN profile is not allowed; its macOS 15 floor sits above SPEC's 14 |
| Any SSH client with `pli attach` | not applicable | not applicable | `sshd` on the Mac | an iOS app | adopt: a full terminal from the phone with nothing to build beyond SPEC 3's CLI; managed policy may block Remote Login |
| swift-nio-ssh (apple/swift-nio-ssh) | Apache-2.0. Fits, with its license and NOTICE | used by cmux's iOS app at 0.15.0 | not measured | an SSH stack | skip, later: building blocks for an SSH carrier; by its own account it ships no production-ready client |
| Blink Shell's SSH and mosh stack (blinksh/blink) | GPL-3.0. Does not fit | active | not measured | not applicable | skip, rejected: GPL-3.0 |
| mosh (mobile-shell/mosh) | GPL-3.0-or-later with an OpenSSL exception. Does not fit | 1.4.0 on 2022-10-31 | a server on the Mac | resume by output offset | skip, rejected: GPL, one client per server, and no scrollback |
| Eternal Terminal (MisterTea/EternalTerminal) | Apache-2.0. Fits | v7.1.1 | a server on the Mac; a catchup buffer of up to 64 MB | resume by offset | skip: lossless but with no late-join screen state, and TCP stalls under loss |
| Zellij's web client (zellij-org/zellij) | MIT. Fits | 0.46.0 on 2026-11-11 | a second server | a native client | skip: its server owns the grid, and web terminal keyboards on iOS are fragile |
| ttyd (tsl0922/ttyd) | MIT. Fits | 1.7.7 on 2024-03-30 | a process per connection | a native client | skip: every connection starts a new process |
| Iroh, cmux's default transport | not recorded | not recorded | Rust FFI, relays and forks | Tailscale | skip: too heavy for one user |
| Network.framework | Apple; no duty | system | none | third-party networking | skip, later: TLS with a pre-shared key or a pinned certificate, QUIC, and `NWProtocolFramer` for messages, when the bridge exists |
| APNs with the Mac as provider | Apple; it needs a paid Developer Program membership | system | a `.p8` key and an ES256 token refreshed every 20 to 60 minutes; payloads cap at 4 KB | push relays | skip, later: the attention path for a pli phone app, with payloads encrypted to the phone's key |
| Push relays: a Cloudflare Worker as in Happy (slopus/happy), ntfy, Bark, Web Push | not recorded | various | a server or a third party | APNs from the Mac | skip: a server for one user; ntfy and Bark fit interim alerts only, and Web Push pairs with a web route |
| Claude Remote Control | part of Claude Code and Anthropic's service | left research preview the week of 2026-08-17; the Claude iOS app needs iOS 18 | each connected process holds one outbound connection; the transcript is stored on Anthropic's servers while connected | an iOS app for Claude sessions | adopt: opt-in per leaf, with phone approvals, replies and pushes and nothing to build (SPEC decision 8, SPEC 14) |
| Claude Code channels | part of Claude Code | research preview | an MCP server | a held hook | skip, later: a custom channel needs a development flag and a warning at each start |
| The Claude Agent SDK | Anthropic's terms | current | one subprocess per session, no TUI | the CLI in a leaf | skip, rejected: no TUI, and third-party products may not offer claude.ai login without approval (https://code.claude.com/docs/en/agent-sdk/overview) |
| Bonjour | Apple; no duty | system | a Local Network prompt on macOS 15 | a tailnet name | skip: every Bonjour operation needs Local Network access, and version 1 needs none |

Facts and nuances, and where they land. A line with no landing spot belongs to the future bridge and client, not to version 1.

1. The ios-client note's "API churn before 1.0" is out of date. libghostty-vt 1.0.0 shipped on 2026-11-06 with a stable C ABI, and each release ships a signed prebuilt XCFramework for macOS and iOS, so using it needs no Zig (ios-client check, claim 2). The iOS slices are built only when the build host has the iOS SDK (ghostty-org/ghostty src/build/GhosttyLibVt.zig:205-230) (remote-architecture check, claim 1). The v1.4.0 build set an iOS 13.0 floor for the library (src/build/Config.zig:837-840); the floor at vt-1.0.1 was not rechecked.
2. A phone reads a leaf at the Mac's size. SF Mono advances 8.04 pt a column at 13 pt, so an iPhone 17 in portrait fits about 48 columns against 118 to 168 in pli's active leaf (ios-client check, claim 3). The phone's first view is a list of sessions by state, with the terminal on demand. SPEC 7.3 gives the size to one owner, so a phone never reflows the Mac's leaf.
3. Continuation tracking, corrected. libghostty-vt needs it only when the terminal is mid-sequence at encode time, but a PTY read can stop anywhere, so the helper turns it on when it creates the terminal (ios-client check, claim 4; gap-2). Lands in `PliHelper`.
4. Remote Control lives in each `claude` process, works from any terminal, and goes offline when the process stops, so a helper that keeps the PTY open keeps the phone connected (https://code.claude.com/docs/en/remote-control) (claude-remote check, claims 1 and 2). It needs a claude.ai login with full scope. API keys, `claude setup-token` tokens, a non-Anthropic `ANTHROPIC_BASE_URL`, Bedrock and similar providers block it, and so do `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, `CLAUDE_CODE_DISABLE_FEATURE_FLAGS`, `DISABLE_GROWTHBOOK` and `CLAUDE_CODE_EXPERIMENTAL_CODE_MODE` (claude-remote check, claim 3 and extra findings). pli injects none of them. SPEC 6.2 leaves the user's credentials alone, so a user who sets an API key gets no Remote Control. One remote session per process fits one process per leaf. Consumer transcripts are kept 30 days, or 5 years with model-improvement sharing on (https://code.claude.com/docs/en/data-usage), and Team and Enterprise plans need an Owner to turn the feature on.
5. The phone has no direct shell. A line that starts with `!` goes to Claude as a message. Claude can still run commands on the Mac through its Bash tool under the session's permission mode, and its prompts can be answered on the phone (claude-remote check, claim 9). Interactive programs and shell leaves stay on the Mac until a pli client exists.
6. Presence. Claude Code reads DEC mode 1004 focus reports to judge whether the user is at the terminal, and skips pushes while present (claude-remote check, extra findings). A helper that sends focus-out when no window shows a leaf (section 3, item 4) therefore makes Claude treat the user as away. `CLAUDE_CLIENT_PRESENCE_FILE`, from Claude Code 2.1.181, suppresses pushes while the file exists, checked once per push-triggering event and never polled (https://code.claude.com/docs/en/env-vars). SPEC 0.2 does not set it. The claude-remote note proposed that pli own the file and drive it from activation and screen-lock notifications. Lands in SPEC 6.2 if adopted.
7. The PermissionRequest hook races the terminal dialog in a main session, and channels relay the same prompt in parallel, with the first answer winning (ios-client check, claims 7 and 8; https://code.claude.com/docs/en/channels-reference). A future approval path rides one of those, never a held dialog.
8. Traffic over a tailnet raises no Local Network prompt, since VPN interfaces are not local networks, while every Bonjour operation needs access (TN3179, https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) (ios-client check, claim 10).
9. Push needs a paid Apple Developer Program or Enterprise membership; the free tier has none (https://developer.apple.com/help/account/reference/supported-capabilities-ios) (ios-client check, claim 6). A suspended iOS app's sockets may be reclaimed (TN2277, https://developer.apple.com/library/archive/technotes/tn2277/_index.html) (ios-client check, claim 5), so the client treats every trip to the background as a disconnect and resumes from output offsets, which SPEC 7.3's `Output` messages carry.
10. mosh's pacing idea: send the latest screen about twice per round trip, bounded 20 to 250 ms (mobile-shell/mosh src/network/transportsender-impl.h:59-71). Its famous latency result comes from speculative local echo, not from the pacing (remote-architecture check, claim 7). It lands in the bridge, not in version 1.

## 15. Build and test tooling

Nothing new to install. SPEC 4 builds with SwiftPM and no Xcode project.

| Candidate | License, MIT fit | Health | Binary and memory | Replaces | Verdict |
|---|---|---|---|---|---|
| Swift Testing | ships with Xcode; not shipped in pli | current | none | a test framework | adopt: parameterized cases run in parallel, which fits exhaustive layout sweeps and seeded random cases (efficiency) |
| SwiftCheck | not recorded | last push 2022-04-03 | a package | a property generator | skip: stale, and an eight-line SplitMix generator, seeded from the environment and printed on failure, does the job |
| x-sheep/swift-property-based | not recorded | active on 2026-11-10; 25 stars | a package | a property generator | skip: the same first-party generator covers it |
| libFuzzer through `-sanitize=fuzzer` | part of LLVM; not shipped in pli | Xcode ships no `libclang_rt.fuzzer_osx` | not applicable | a fuzzer | skip: unavailable; a seeded mutation loop in Swift Testing runs instead (efficiency) |
| AFL++ | not recorded | not recorded | a Homebrew install | a fuzzer | skip, rejected: a new install aimed at C and Zig, and upstream already fuzzes libghostty-vt's parsers |
| A swift.org toolchain for `-sanitize=fuzzer` | not recorded; not shipped in pli | not recorded | a second toolchain | the mutation loop | skip, later: only if the mutation loop misses bugs |
| Address and Thread Sanitizers | ship with Xcode | current | two to three times the memory for ASan, five to ten times for TSan | not applicable | adopt: through `swift test --sanitize=address` and `--sanitize=thread`, as separate jobs; the Undefined Behavior Sanitizer covers C only |
| `swift-format` | ships in the toolchain | current | none | a linter | adopt: `xcrun swift-format lint --strict` |
| `xctrace` | ships with Xcode | 27.2 records headless and reads traces with `toc`, `show` and `triage` | none | GUI-only profiling | adopt: SPEC 16.3's Time Profiler and Animation Hitches runs |
| hyperfine and samply | not recorded | not installed | new installs | a bench harness | skip: repeated runs on `ContinuousClock` in a bench target cover them |
| The minisign CLI | ISC, unconfirmed | not recorded | an install | signature checks | skip: a Python standard-library verifier checks Ghostty's signatures |
| A Zig toolchain | MIT | current | a 53,985,220 B tarball for 0.17.0 | the prebuilt XCFramework | skip, later: only for the libghostty-vt source fallback (section 1) |

## 16. System frameworks

Apple's frameworks carry no license or notice duty. These are the ones pli leans on, with the limits the notes found.

| Framework | Use in pli | Limit or rule |
|---|---|---|
| AppKit | the window, menus, `NSTextInputClient`, accessibility | no SwiftUI anywhere in version 1 (SPEC 4) |
| Core Animation | leaf layers, springs, captures | section 13 |
| Metal | large damage (SPEC 8.2) | the driver charges 77 to 81 MB of footprint while a render pass runs and at least 52 MB for any GPU work, gone 1 to 2 s after the last command buffer; Metal 4 command allocators, queue depth and unretained references do not shrink it; helpers never touch Metal (gap-2, efficiency) |
| IOSurface | two buffers per leaf, presented as layer contents | check `IOSurfaceIsInUse` before reuse; never set `kIOSurfaceMemoryLedgerFlagNoFootprint`, which would hide real memory from the budget (gap-3). gap-2 measured volatile back buffers leaving the footprint at once, 26.3 MiB on the laptop, while gap-3 saw no drop for an idle surface it marked volatile, so SPEC 8.2's volatile rule needs its own measurement |
| Core Text and Core Graphics | glyphs, sprites, small damage on the CPU | section 2; eight dirty rows or fewer draw on the CPU in 13 to 197 µs with no driver charge (gap-2) |
| FSEvents | git watching | section 6 |
| Dispatch | read, process-exit, user-data and one-shot timer sources | no repeating timer (SPEC 7.4, SPEC 10.2) |
| `os` | `Logger`, `OSSignposter` | section 11 |
| Foundation | the app's JSON and file writes | the helper prefers Darwin alone (section 3, item 12) |
| `NSView.displayLink` | drawing while some leaf is dirty (SPEC 8.3) | macOS 14 and later; `CVDisplayLink` is deprecated since macOS 15 (CVDisplayLink.h:51 in the macOS 27.2 SDK) |
| UserNotifications | only if SPEC 19's Dock badge is chosen | a badge needs authorization that includes `.badge` (https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/requestauthorization(options:completionhandler:)); field reports say a process outside a bundle aborts on the call, so helpers cannot post (unconfirmed here); a single Dock bounce needs no authorization (gap-5) |
| MetricKit | not in version 1 | section 11 |
| Network.framework | not in version 1 | section 14 |

## 17. Notice duties for what pli ships

pli is MIT (`LICENSE`). Everything below ships in `pli.app` or in the repository, and each needs its text carried.

| Shipped | License | Text from | Duty |
|---|---|---|---|
| libghostty-vt 1.0.1 | MIT, "Copyright (c) 2024 Mitchell Hashimoto, Ghostty contributors" | ghostty-org/ghostty LICENSE at vt-1.0.1 | keep the notice in the repository and in the app |
| highway 1.2.0, linked in libghostty-vt | Apache-2.0 OR BSD-3-Clause | the deps tarball | take BSD-3-Clause; keep the notice and its no-endorsement clause |
| simdutf 9.0.0, linked | Apache-2.0 OR MIT | the source tarball, `pkg/simdutf/vendor/` | take MIT; keep the notice |
| translate_c 2.0.0, linked | MIT | the deps tarball | keep the notice |
| uucode 0.2.0, linked | MIT AND Unicode-3.0 | the deps tarball | keep both notices |
| wuffs 0.4.0-alpha.10, linked | Apache-2.0 OR MIT | the deps tarball | take MIT; keep the notice |
| Zig's `compiler_rt.o`, bundled in the archive | MIT (the Zig project), unconfirmed: it is not in the third-party list | https://github.com/ziglang/zig | keep the notice |
| Ghostty code ported into `PliRender`, `PliTerminal` and `PliUI` | MIT, the same Ghostty notice | ghostty-org/ghostty LICENSE | the notice, plus a header line in each ported file naming its source path and commit 83fb956 |
| Chromium's keycode data, inside Ghostty's table | BSD | ghostty-org/ghostty src/input/keycodes.zig:1-3 | Chromium's BSD notice beside Ghostty's; SPEC 18's list omits it |
| fzy's scorer, ported into `PliMatch` | MIT | jhawthorn/fzy LICENSE | the notice in the source file and in the bundle |
| Lucide icons, the glyphs pli draws | ISC, plus MIT for the Feather-derived icons | lucide-icons/lucide LICENSE | the whole LICENSE verbatim, once in the repository and once in the bundle; the package metadata says ISC only, so ship the file, not the field |
| pli itself | MIT | `LICENSE` | the license in the repository and in the bundle |

How the duties land:

1. The XCFramework zip holds no license file (libghostty-packaging). At pin time, copy the texts and `deps/libghostty-vt-third-party.json` from the signed source and deps tarballs into the repository, under `third_party/ghostty/` as the packaging note proposes (ghostty-org/ghostty PACKAGING-LIBGHOSTTY.md:356-389 at vt-1.0.1).
2. `scripts/build-app.sh` copies `Resources/licenses` into the bundle when the folder exists. Each entry carries the component's name, license, copyright line, source URL and full text, a format the notes found in cmux's notices file and that pli writes in its own words. The texts are reachable from the About window.
3. Lucide's SVG files open with an `@license lucide-static v1.77.0 - ISC` comment. Keep it in the repository copies. The compiled asset catalog drops comments, so the bundled LICENSE carries the notice.
4. Tools pli runs but does not ship carry no duty: the user's git (GPL-2.0), Worktrunk's `wt` (MIT OR Apache-2.0) and Claude Code. Apple's frameworks carry none.
5. Never in the tree, because of their licenses; code read for ideas stays ideas. Ghostty's bash and zsh shell integration (GPL-3.0). cmux (GPL-3.0-or-later, with BUSL-1.1 server parts). Zed's fuzzy crates (GPL-3.0-or-later). nucleo and z2d (MPL-2.0). GNU libintl (LGPL-2.1-or-later, inside GhosttyKit). dtach and iTerm2 (GPL-2.0). mosh, Blink Shell and niri (GPL-3.0 or later). Claude Squad (AGPL-3.0). GitButler (FSL-1.1-MIT).
6. Duties that arrive with deferred items. Sparkle: MIT, with BSD-2-Clause notices that must be reproduced in binary distributions, plus MIT and zlib notices. swift-nio-ssh: the Apache-2.0 text and any NOTICE. TailscaleKit: BSD-3-Clause, plus whatever its Go dependencies carry, which the notes did not record. SwiftTerm and KeyboardShortcuts: MIT.

## Open items

Unconfirmed or owed items that bear on these verdicts:

1. Whether dead stripping cuts libghostty-vt's 2.13 MB text ceiling further.
2. A mirror policy for release.files.ghostty.org.
3. The license of the `compiler_rt.o` bundled in the archive.
4. The fzy port's bench, rerun on a seeded corpus, and the rule for fzy's five skipped assertions.
5. AppKit's SVG rendering beyond one icon at one size, and the stroke route at 1x.
6. SPEC 8.2's volatile buffers, where gap-2 and gap-3 measured different results.
7. Whether MetricKit delivers payloads to a locally signed build.
8. Whether a Dock-launched pli starts at a 256-descriptor soft limit.
9. TailscaleKit's binary and memory cost, and whether a managed Mac allows Tailscale or Remote Login.
10. The cost of a hook process, if the hook route returns.
11. The 32-event FSEvents cap, observed on macOS 27.0 and not documented.
12. macOS 27's temp-tree purge policy, for SPEC 7.1's sockets.
13. Whether notification authorization survives rebuilds under the personal identity.

Calls for the owner from this page: the Lucide stroke route (section 8), whether pli gets a global chord (section 9), and when to revisit the hook route for Claude session ids across `/clear` (sections 3 and 4).
