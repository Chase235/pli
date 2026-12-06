# naming

pli has two words of its own, pli and frame. Every other noun stays plain. This page records where the two words come from and the rules for using them, and it is the test for any name the app needs later.

## The source

The name comes from Gilles Deleuze's *Le Pli: Leibniz et le baroque* (1988), in English *The Fold: Leibniz and the Baroque*. pli is French for fold.

For Deleuze, a fold is how one thing becomes many without being cut apart. Fold a sheet of paper into a crane and it has wings, a beak and a tail, and it is still one sheet. He takes this from Leibniz, who held that matter is like cloth, creased finer and finer without end, and not like sand made of separate grains. Deleuze argues that the Baroque did in stone and paint what Leibniz did in ideas. It folded, and never stopped.

## Why it fits

- **One canvas, many sessions.** The canvas is one surface creased into frames. It is never split into separate windows.
- **A worktree is the whole seen from one position.** Leibniz's monad is closed and self-contained, yet it expresses the entire world from its own point of view. A worktree is the entire repository from one position.
- **The active frame is the clear zone.** Each monad holds the whole world dimly and one small region clearly. Every session is present, and one is lit.
- **Nothing closes, it changes scale.** For Deleuze, unfolding leads into the next fold. Frames resize around the active one. They do not open and shut.
- **Code as fabric.** In the owner's reading, code is a continuous fabric, and AI is code without right angles, something organic and flowing. The golden ratio layout carries that. Its proportions come from growth.

## Why frame

Frame comes from the same circle as pli. Deleuze took two concepts from the architect Bernard Cache's *Earth Moves*, inflection and frame (1995, p. xii). Inflection is the fold that pli names, and Cache calls architecture "the art of the frame" (p. 2). So pli and frame are the fold and the frame from one source.

Older sources hold the same picture. In *De pictura* (1435), Alberti takes the rectangle he draws on the picture surface as an open window onto what will be painted (Book I; the Italian text in Janitschek's edition, 1877, pp. 78 to 79). Kandinsky's Bauhaus book *Point and Line to Plane* (1926) bounds the Basic Plane with two horizontal and two vertical lines, so that it is "set off as an individual thing in the realm of its surroundings" (English edition, 1947, p. 115). On pli's canvas the dot grid is those surroundings, and each frame is set off from it.

The word also carries building. Middle English framen meant to construct or build, and a frame is still a building's structure as much as a window's border (Wiktionary, "frame"). Frame was the owner's word in the brief, three separate lines of research came back to it, and he kept it (K12).

## Rules for pli

- Always lowercase in anything a person reads: the app name, the menu bar, the About window, window titles, the README, docs, commit messages and release notes. Lowercase holds at the start of a sentence or a heading too.
- The command, the repository and the bundle display name are all `pli`.
- Code capitalizes only where Swift requires it, as in a type name such as `PliApp`. Everywhere else it is `pli`.
- Never "Pli", "PLI" or "PLi" in text a person reads.

## Rules for frame

- A frame is one session's place on the canvas. Every session has exactly one frame, on canvas or off canvas.
- A session is still the running shell process. Worktree, favorite and folder keep their names.
- Everything a person reads says frame, as in "frame 3", "New Frame", "Close Frame", "4 frames open" and "the active frame".
- The sidebar view that lists open sessions is the Frames view. The other view stays Worktrees.
- Each frame keeps its label strip of state mark, name and number.
- The plain verbs open, close, move and swap stay.

## The code noun

The code keeps `Leaf` as its noun, as in `LeafLayout`, `LeafFloor`, `LeafSurface`, `leafCount` and `activeLeaf`. A frame on screen is a leaf in code, so `frame` in Swift keeps the meanings it already has and never names a session's place. That is the owner's call (K12): he kept `Leaf` in the code.

## Words with a second meaning

- **phi** stays wherever it means the golden ratio: constants, layout math, and docs about the 0.618 and 0.382 splits.
- **frame** in code still means a rectangle (`NSView.frame`, `CGRect`, `LeafLayout.frame`), an animation or render frame (`FramePacer`, `FrameSignpost`) or a protocol frame (`PliProtocol`'s `Frame`). In the interface it means a session's place. Where a doc needs a code sense beside the interface sense, it names the code sense, as in wire frame, display frame or frame rate.

## Alternates

The research kept two other words.

- **bay** is architecture's word for one compartment of a framed building (American Heritage Dictionary, fifth edition, "bay", n. 2). It collides with nothing in Apple's frameworks or in pli's code, and it reads as a compartment before it reads as a window.
- **pane** is clear, but it is tmux's word (the tmux manual, "Windows and panes"), and it brings the split model pli rejects.

## Restraint

The concept lives in two words. Session, worktree, favorite, folder, sidebar and canvas stay plain. Theme no further without the owner's yes. A new term, if one is ever needed, comes from this book or the sources it draws on, as frame comes from Cache, and never from Heidegger.

## The owner's answer

On 2026-11-21 the owner kept frame as the word for a session's place and `Leaf` as the code's noun (effort ledger K12). Both are his calls. Bay and pane stay on this page as the alternates the research kept.

## Open

Three verbs from the same book are proposed and not adopted: fold (make a frame active), unfold (bring an off-canvas frame onto the canvas) and refold (send it back off). Deleuze's own triad is pli, dépli, repli. Until the owner decides, the plain verbs stay.
