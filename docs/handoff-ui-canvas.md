# Handoff: canvas track (ui-canvas)

The canvas is built from the card seams. Each frame is a CardLayer, a LeafCard that owns the 48 pt label strip, and the terminal host layer inside the faded content. The window carries the dot grid, the relayout spring and the folder lift. This file was written at integration from the track's report, because the track branch carried none.

## What is built

The card. LeafCard and LabelStrip are new. The strip sits at 20 pt from the left edge on the 24 pt midline, with the MarkLayer above the scrim. The name (textDim) and number (textFaint) are SF Mono 11 and fade with the content. The label reads "repo / worktree" from sessionsModel. The surface host is flipped so the IOSurface shows upright. LeafView holds one CardView and no other subview, and its backing layer carries the rise.

The dot grid. DotGridLayer and DotGridView draw one 16 pt tile once. A resize never redraws it; only an appearance or backing scale change does. The tile carries the ground, so nothing blends. It sits behind the sidebar and every card, with dots centred 8 pt from the top left.

The relayout spring. GeometrySnapshot (LayerMotion.swift) snapshots a frame's layers and adds additive springs on position and size for each layer that moved. Text layers move but are never stretched, and retargeting in flight keeps velocity. The canvas springs only when a leaf already there changes its place and the area is unchanged, so first layout, window resizes and live resize land at once, and so does everything under Reduce Motion. A transition holds the leaves, and one one-shot wake at the spring's settling duration (about 0.4 s) sends one resize per move, as SPEC 12.4 says. A move in flight re-arms the wake.

Shadows. A shadowPath cannot follow a spring, so CardLayer has shadowStyle .slice and shadowScale. Rest and lifted plates are baked nine-slice images (ShadowSlice.swift, Gaussian sigma equal to shadowRadius, the offset applied to the plate so the image is symmetric). Frames use .slice; the palette overlay and the sidebar keep path plates. A test compares slice and path renders within 4 levels in both palettes at 1x and 2x.

The lift. LiftTracker takes an injectable one-shot timer so tests turn a manual clock; the default is a 100 ms dispatch wake. Pointer dwell, instant switching between folders, no dwell for the keyboard, and the drop when the window resigns key all work as specified. Lifted members take surfaceLifted, hairlineActive, the 0.15 scrim and the lifted plates by opacity, and rise 2 pt on sublayerTransform.translation.y on additive springs: the relayout spring in, the exit spring out. Lifted views take zPosition 1, dropped through a transaction completion block once the exit spring ends.

## Open items

A frame leaving the canvas is removed at once. SPEC 12.1 lists an exit fade, which was not in this track's brief.

The idle check is structural. Offscreen, Core Animation never completes animations, so the tests assert that every spring is additive, finite, non-repeating and removed on completion, and that after settle or cut there are no animation keys, no pending wake and no display link change. The zPosition drop after an exit spring rides a CATransaction completion block and has no test.

CardLayer.swift was edited additively by this track and is shared with the sidebar and the palette.
