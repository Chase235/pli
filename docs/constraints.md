# constraints

What the two sources of truth require of pli, and where they meet the brief's locked decisions. Both sources are private: the owner's design knowledge layer, cited here by card ID, and his motion doctrine, a distillation of a paid course, cited by chapter slug. This page restates them in its own words and quotes neither.

## Precedence

1. The motion doctrine decides every motion question: durations, easing, springs, choreography, interruption and reduced motion.
2. The design knowledge layer decides every visual and interaction question the brief leaves open.
3. The brief's locked decisions stand. Where a source conflicts with one, the conflict is listed below and the owner decides.

## From the design knowledge layer

Most cards are proposed, not active. The layer was written for web product work, so each constraint below notes how it lands in a native app.

### The floor

| Card | Constraint in pli |
|---|---|
| RUL-A11Y-001 (proposed, must) | Text clears 4.5 to 1 against its ground. The active frame's number takes `accentText`: brass `#D4BC82` in Graphite, at 8.45 to 1 on `surfaceRaised`, and `#87400B` in Day, at 5.85 to 1 on `surfaceRaised`, because Day's edge color `#C4623B` reads only 3.14 to 1 there as 11 pt text. The accent edge is a graphic and needs 3 to 1 on `surface`: brass reads 9.47 to 1 and `#C4623B` 3.62 to 1. Every text token clears the floor on every ground it sits on, text on `surfaceRaised` takes `textDim` or stronger, and faded text in an inactive frame still clears it (the owner's keep, SPEC 15.1 and 15.4). The canvas values left five tokens under it, so the conflict is listed below. |
| RUL-A11Y-002 (active, must) | No state rests on color alone, and keyboard focus is always visible. Running and idle marks may not differ in brightness only, so the idle dot is smaller as well as dimmer. pli draws its own focus ring, so the system accent never appears. |
| RUL-COL-001 (proposed, must) | Neutrals tint toward the brand hue by default. Graphite and Day give every neutral a slight warm tint, at OKLCH chroma 0.021 or less, so pli no longer takes the card's achromatic exception. Graphite's ground is near black and never pure black. |
| RUL-CRAFT-007 (proposed) | Every surface pli did not draw takes pli's palette: the selection fill, the cursor, the focus ring. A program that asks for the terminal's colors gets the frame's colors in the current palette (SPEC 8.6). Counts use tabular figures, which SF Mono gives for free. |
| RUL-MOT-001 (active, must) | Every input changes the screen within 400 ms. A swap starts on the key down. |
| RUL-TYP-001 (proposed, must) | Running prose holds 65 to 75 characters a line. The terminal grid is code and agent output, outside the rule. Settings text and empty states follow it. |
| RUL-TYP-003 (proposed) | A display role takes a sourced face, unless the interface is declared system native. pli declares it, so New York and SF Pro carry their roles. |
| RUL-LAY-001 (active, must) | Hit areas meet the platform minimum. Rows in the Frames view are 46 pt two-line rows on a 48 pt pitch, folder rows are 34 pt, and rows in the Worktrees view stay 24 pt. The full row is the target, and every row action has a keyboard path. |

### Decisions that carry over

Six decisions made for other products keep their reasoning in pli.

- Layout never moves on its own (DEC-2026-10-23-03). Frames move only when the owner acts.
- Motion values live in code as named constants (DEC-2026-09-04-02).
- Springs settle without overshoot (DEC-2026-10-23-01). In pli the reason is the even 10 pt gap between frames.
- State marks clear a measured contrast floor (DEC-2026-10-28-01). A mark is a graphic, so the floor is 3 to 1 on `surface` and `surfaceRaised`, and the idle dot takes `textDim` (SPEC 9.2).
- States differ in shape (DEC-2026-09-21-03).
- Shortcuts act on key down (DEC-2026-10-19-01).

### Patterns

- The sidebar beside the canvas is a list and its detail (PAT-AGENT-009).
- A waiting session is a yes-or-no cue with a jump key and a way back (PAT-ASSIST-003).
- Background sessions never interrupt and never take focus (PAT-COPILOT-006).
- The palette ranks likely commands first and shows each shortcut (PAT-ASSIST-014).
- Guards sit only where work can be lost, and they escalate only for a forced removal (PAT-AGENT-003, PAT-AGENT-053).
- A layout that departs from fixed splits and tabs carries a written rationale and a test (RUL-CORE-001). The spec holds the rationale. The canvas round is the test.

### Anti-patterns in play

- Monospace as a costume. SF Mono carries data only: the grid, numbers, the label strip's names, a row's second line, branches, paths and counts. Sidebar names and settings prose use SF Pro.
- A theme picked by category rather than by the scene of use. Logged against the dark field lock below, which the two palettes now settle.
- Glyphs standing in for an icon system. State marks are drawn shapes. Icons are Lucide.
- Gradient text, kicker labels above headings, glass and blur used as decoration. None appear.

## From the motion doctrine

The doctrine asks for little motion in a keyboard tool. What moves must answer at once, feel physical and stay interruptible.

- One relayout spring for every change to a frame's geometry, with no bounce, because a keystroke carries no momentum (`simulating-physics`, `line-minimap`).
- Exits run faster than entrances (`motion-choreography`).
- Frequent keyboard actions stay short and never block the next input (`responsive-interfaces`).
- Updates that outrun an animation skip it and land on the final state (`nextjs-dev-tools`).
- State changes use one short curve, and nothing loops (`nextjs-dev-tools`).
- The object that persists carries the transition, so a frame moves as itself, not as a crossfade (`motion-choreography`).
- A short grace guards against triggers the person did not mean, so a hover lifts a folder's frames only after the pointer rests in its row (`contained-gestures`).

The values are in SPEC section 12.

**A gap.** The doctrine has no reduced-motion chapter. Apple's Human Interface Guidelines and RUL-A11Y-003 set the floor: under Reduce Motion, frames move instantly, and the folder lift changes tone and shadow at once, with no rise.

## Conflicts with locked decisions

| Locked decision | Conflict | Handling |
|---|---|---|
| Rendering comes from libghostty | Only the internal embedding API renders, and it misses four efficiency items as written | Provisional: libghostty-vt for state, pli draws cells (SPEC 2.1) |
| A single resize at the end of a transition | libghostty-vt resizes when told; an end resize lands the frame and then reflows in view | Resolved: one resize at the end, as the brief locks it; a measured follow-up put its cost at one display frame (SPEC 12.4) |
| Visible cap of 4 on the large display | The spiral's fourth frame is 33 columns there with the 0.3 geometry, under the 45-column floor | Settled by the owner (K25, K26): the canvas holds ten, the frames whose slot keeps the floor show their text, 3 at 13 pt, and the rest show their names in the spiral's last corner (SPEC 5) |
| Filled dot, ring, dim dot | Running and idle differ by brightness alone (RUL-A11Y-002) | Provisional: the idle dot is smaller |
| Three state marks | Claude Code reports five states; done-and-unseen and error have no mark | Provisional: both take the ring until seen; exit takes a dash |
| One accent, meaning the active frame | Claude Code paints its own orange inside every frame, and under the owner's Trunk theme blue, green, red and amber already carry meaning there | Settled by the owner (K13): brass `#D4BC82` in Graphite, at least 10.2 CIEDE2000 from Claude Code's two oranges, `diffDel` and the three text greys under normal vision, deuteranopia and protanopia. The owner kept the orange edge `#C4623B` in Day, which sits under the accent study's separation floor from Claude Code's default orange (6.7 at worst), and its number takes `#87400B`. He took Claude Code's Auto theme, so sessions follow pli between Graphite and Day (SPEC 8.6). The owner kept round 2's placement, a top edge only, at the 0.5 pt weight of the round 5 render, and `accentText` for the active number in the sidebar. The label strip text and the active row fill no longer take the accent (SPEC 8.5, 11) |
| No shadows | The owner asked for depth that makes the cards physically tangible | Struck by the owner: subtle, physically convincing shadows are allowed; glows, gradients, blur and glass stay out. Provisional: the depth values (SPEC 15.4) |
| No tinted backgrounds | The owner kept Graphite and Day, whose every neutral carries a slight warm tint (RUL-COL-001), and his Trunk palette selects in goldenrod | Settled by the owner for the grounds and surfaces, at OKLCH chroma 0.021 or less (SPEC 15.1). Provisional: the selection fill stays a warm neutral, not goldenrod: `#383530` in Graphite and `#D4CDC2` in Day (SPEC 15.1, 19) |
| A 1px gap between frames | The owner kept round 2's rounded cards and the dot grid | Settled by the owner: 10 pt gaps, a 10 pt window inset and 12 pt continuous corners. The sidebar now takes 14.59 percent of the content rect's width, not the window's (SPEC 5, 8.5) |
| A one-row label strip above each frame, with no fill and no divider | Round 2 puts the strip inside the card, on the card's fill | Settled by the owner: the card's top 48 pt, inside 20 pt of padding, with no divider (SPEC 5, 8.5) |
| Frames view as a flat list in spiral order, position equal to size rank | Folders group frames, the owner's idea | Folders and their order settled by the owner (K17): folders first, then loose frames by number, so position no longer equals size rank (SPEC 11.2) |
| Dark neutral field | A theme picked by category is an anti-pattern; the owner's Ghostty follows the system | Settled by the owner: two palettes, Graphite and Day. pli follows the system appearance, and a setting pins either (provisional) |
| Graphite and Day as the owner kept them | `textFaint`, Day's `textDim`, `diffAdd` and `diffDel` on `surfaceRaised`, and Day's `diffAdd` on `surface` read under the 4.5 to 1 of RUL-A11Y-001 | Settled by the owner: he kept the five tokens as tuned, each moved the smallest step in OKLCH lightness that clears the floor at its own hue and chroma, and text on `surfaceRaised` takes `textDim` or stronger (SPEC 15.1) |
| Motion from the doctrine, swap animated | The doctrine strips motion from frequent keyboard actions | Provisional: the swap stays, short and never blocking |
| Cursor blink off | The doctrine treats the blinking caret as a sign the system is alive | Kept for the idle budget; reported only |
| No blur, gradients or glows | The doctrine fixes overlapping layers with a small blur | Rejected: z-order, opaque snapshots and fast exits instead |
| Headlines in New York | A system face in a display role (RUL-TYP-003) | Resolved by declaring pli system native |
| No SwiftUI on hot paths | AppKit's spring bridge lives in the SwiftUI module | Resolved: Core Animation's own spring |
