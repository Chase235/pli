# Handoff: spiral cascade

Every frame takes its slot in the spiral at every count up to ten, and a slot under the text floor is a miniature: a card that holds the terminal's last image, scaled down, and as much of the label strip as its size allows. This replaces the name rows of the ten-frames change. SPEC 5 is the contract, with 6.3, 8.5, 12.2, 16.2, 16.3 and 19 item 28 for what the change touches. The brief is `spiral-cascade-brief-2026-11-24.md` in the effort folder.

## The engine

`layout` cuts the spiral the same way and now cuts it all the way down. A cut takes the next side clockwise at 0.618034 of the remainder's longer side, the last frame takes what remains, and nothing is set aside for rows. A slot never depends on how many frames follow it, so one more frame leaves every slot before the last as it was and splits the last in two. A property test holds that over random inputs.

The text floor decides what a slot shows. `Engine.walk` records how many leading pieces keep 45 columns by 8 rows, `textRun` turns that into the frames that show text, and every slot after the first miniature is a miniature. A cut rounds to whole cells only while every piece before it keeps the floor and the piece it cuts would too, and falls back to a device pixel once that piece would show no text. `share` holds both rules, and `Splitter.isTextual` carries the state between cuts. A lone frame shows its text, and with more than one frame slot 0 does, so a canvas whose first slot cannot keep the floor holds one frame. The brief did not ask for that rule. Without it the active frame could be a miniature on a very small window, with no terminal size to send.

`cap` is the largest count up to ten at which every slot is a pixel each way after its gaps. The counts under `textCap` lay out exactly as before, which the existing golden tables hold. Without a cell nothing changes: no floor, no miniatures, a cap of three at most, and the old minimum-leaf guard on each cut.

`LeafKind` is now `.text` and `.miniature`, and `LeafLayout.label` is `.strip`, `.mark` or `.none`. A miniature shows the strip while it is 48 pt tall and its mark clears the right and foot edges by a gap, the mark alone where the strip's mark sits while that clears them and the slot is shorter, and nothing below. A miniature's `grid` is the area its image fills: the slot inset by the padding, or by a quarter of its shorter side when that is less, and under the strip while the strip shows. `LayoutMetrics` lost `row`, `rowFloor` and `rowWidth` and gained `mark`, held to `Metrics.Mark.diameter` by a test in `PliUITests`.

## Where the engine and the brief differ

The brief reads the 14-inch with the sidebar hidden as 1094 x 1111, 676 x 680, 412 x 421, 254 x 254, 151 x 157, 93 x 91, 51 x 56, 32 x 28, 14 x 18 and 8 x 18 pt. Rounded to pixels throughout, the engine gives 254.5 x 253.5, 151 x 157, 93.5 x 91, 51.5 x 56, 32 x 28.5, 13.5 x 17.5 and 8.5 x 17.5 for slots 4 to 10, which is the brief's list to the point. The default rounding snaps the three text frames to whole cells, so the text frames and the slots cut from what they leave differ by a few points: 1096 x 1111, 672 x 688, 408 x 410, then 256 x 254, 152 x 149, 94 x 86, 52 x 53, 32 x 26.5, 13.5 x 16.5 and 8.5 x 16.5. SPEC 5 holds both columns.

With the sidebar shown the 14-inch's third frame would keep 38 columns, so it is a miniature, and two frames show text where the Odyssey shows three. At ten frames the 14-inch shown has 2 text frames, 5 strip miniatures and 3 bare ones. Hidden it has 3, 4 and 3. The Odyssey has 3 text frames, 4 strip miniatures, 1 mark-only miniature and 2 bare ones either way. The stack runs out of pixels before ten and caps at 7 on both displays, which the brief does not need.

## The app

`CanvasGeometry` places a miniature with no terminal size, as it placed a name row. `CanvasView.apply` hands each miniature to `FrameDriver.miniature`, which keeps its image as the contents of one layer in the card's host, fitted by `MiniaturePicture.frame` to the grid area from the top left and never past 1:1. The layer is the renderer's own layer when the frame had a renderer, so it already exists in the move's `GeometrySnapshot` and scales with the card on the relayout spring. The compositor does the scaling. The image's surface is claimed so it is never purged while it shows, and a miniature with no renderer takes the surface an off-canvas frame left, or shows the card's ground. `pictureLimit` bounds how many pictures stay, and a miniature past it shows its ground.

A miniature that grows back keeps its picture until its first draw at the new size. `show` marks the leaf as waiting, `draw` skips it, and `resized` or `landed` ends the wait once the grid has reached the helper. The first present then drops the picture. A frame that shrinks again before it drew keeps the picture it had. A frame that leaves the canvas or closes drops its picture.

The scrim that faded a frame out as it shrank is gone (`LeafCard.veil`), since the image now scales instead of fading.

`LabelStrip` takes a form and a compact flag. A miniature's name runs up to its number's own digits and goes under 24 pt (`Metrics.Miniature.nameLeast`), the number goes before the mark does, and a bare miniature hides the mark. `CardLayer` follows the card's size: its corner radius is 12 pt or half its shorter side (`Metrics.cardRadius(width:height:)`), and the corner shapes of the top highlight and the accent edge are redrawn for the smaller radius once. A miniature is an accessibility button read as its sidebar row is (`LeafView.miniatureLabel`), and a click, a number key or a sidebar row trades it with slot 0 through the paths a name row used.

Nothing runs at rest. A miniature has no renderer, takes no draw tier and its output never wakes the display link, which `MiniatureViewTests` holds.

## Tests

The engine's tables are held by `GoldenTableTests` for the counts that all show text, by `SpiralCascadeTests` for one to ten frames on four displays at three sizes with the sidebar shown and hidden, and by the tables in SPEC 5, which `SpecContractTests` reads back out and checks. `TilingCheck` restates the rules apart from the engine: the cut walk, the share at each cut, the kinds, the label forms and the image areas. `PropertyTests` keeps its random and hostile runs. `MiniatureViewTests` covers the placements, the three label forms, a miniature's session never sized below the floor, a click, a number key and a sidebar row choosing a miniature, the accessibility label, the lift and rest. `MiniatureMotionTests` covers the image scaling with the card, the wait for the first draw, Reduce Motion, the picture limit and a closed frame. `MiniatureCardRadiusTests` covers the radius at small sizes.

## Captures

`pli-capture <folder> spiral-cascade` writes four, seven and ten frames with the sidebar shown and hidden on both displays in both palettes, and a swap of the fifth frame into slot 0 as seven stills sampled from the relayout spring, each alone and joined into a sheet. They are in `captures/out/ui-captures/spiral-cascade/`. A miniature's image in a capture is the frame's content drawn at the second text frame's size.

The frame-rename set is regenerated too, since its fourth frame was a name row and is now a miniature: `pli-capture <folder> frame-rename` rewrote all 28 stills in `captures/out/ui-captures/frame-rename/`. The fourth frame's strip crops and the 14-inch windows changed, and so did the third frame's 14-inch crops and the Odyssey windows.

## Left

The picture limit is four, the four-surface cap of the ten-frames change shared with the frames that left the canvas, so at ten frames the four miniatures nearest slot 0 that hold an image show it and the rest show the card's ground. At ten sessions each image costs about 6.7 MB at rest. Ten images cost 27 MB over three sessions and four cost 15 MB, so four was kept (SPEC 16.3). `FrameDriver.pictureLimit` is one constant, and the lead may raise it.

The shadow of a card under about 37 pt across is the nine-slice image baked for 12 pt corners, stretched. In the captures it reads as a soft halo on the smallest cards and was left alone.

The owner's two open calls stand as built: the gap holds at 10 pt, and ten is the ceiling.

## Review

A reviewer reproduced three findings, each fixed in its own commit.

The first was major. `FrameDriver` kept the four most recently adopted images, so a run of swaps could release the picture of slot 3 (256 x 248 pt) and keep those of slots 6 to 9, down to 8 x 18 pt, at about 6.7 MB each. The set is now the miniatures in the lowest slots that hold an image, up to the limit. `CanvasView.apply` hands each miniature its slot and calls `FrameDriver.keepNearestPictures` once the placements are made, so the set re-ranks on every layout and a picture that falls out is released at once. A frame that lands past every kept picture keeps its ground, and a miniature that rises into the set with no image left shows its ground, since no draw is made to give it one. A frame growing back into text keeps its picture until its first draw and does not count. `pictureLimit` is now a property of each driver instead of a static, so a test that lowers it cannot reach the tests running beside it. SPEC 6.3 and 16.3 state the rule. `MiniaturePictureRankTests` holds the reproduction (five images made in the order slots 3, 9, 8, 7, 6 leave slots 3, 6, 7 and 8), eviction past a limit of two, the release of the surface and layer, and the miniature that rises with nothing to show.

The second was wording. Five comments in sources and tests, and one test name, still said name row. They say miniature now, `CanvasGeometry.isMiniature` no longer says it shows only its name, and the top note of `handoff-ten-frames.md` says plainly that miniatures replaced its name rows in this handoff. The rest of that handoff is left as the record it is, and so are the other handoffs and the SPEC's decision rows that name name rows.

The third was the frame-rename capture set, regenerated as described under Captures.
