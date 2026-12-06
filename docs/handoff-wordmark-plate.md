# Handoff: wordmark plate

Branch `wordmark-plate`. The brief is `wordmark-plate-brief-2026-11-22.md` in the effort folder. SPEC 11.4, 11.5, 16.2, table row 22 and section 19 (item 25) carry the contract.

## What changed

The wordmark sits on a plate that is the foot of the sidebar card. `Metrics.Plate` derives its padding and height from the wordmark's height and the golden ratio: 57.21 pt of padding above and below, 149.79 pt from the plate's top edge to the card's bottom edge. `Appearance.opposite` names the palette the plate takes: Graphite's `surface` and `text` in Day, Day's in Graphite.

`WordmarkPlate` is a layer in the card's `steadyContent`, so the card's stack holds it and the card's shape clips it. It is two fixed layers, a `QuietShapeLayer` filled in the plate palette's `surface` and the `WordmarkLayer`. The shape's path is `CardShape.foot`, the card's own continuous outline cut at the plate's top edge, so the bottom corners are the card's and the top edge is straight. Nothing animates, nothing is rasterized, and nothing runs at rest.

The plate's top edge is moved to the nearest device pixel (`WordmarkPlate.rect(in:scale:)`), so the straight edge is crisp. That holds the height within half a pixel of the formula: 150 pt at 2x and at 1x, 149.67 pt at 3x. A capture draws at its own scale, so `SidebarView.scaleOverride` carries it.

The wordmark's optical center is the centroid of the filled area of its three paths, 23.563 pt across and 17.070 pt down the drawing (`Metrics.Plate.opticalCenter`). It sits at the plate's center in both directions. That is 0.04 pt right of and 0.61 pt above the box's center, so the mark sits 0.61 pt lower than a box-centered one. `WordmarkPlateTests` measures the centroid again from `WordmarkLayer.pathData`, with the curves flattened, and holds the recorded value to 0.001 pt.

Which center: the center of the x-height band falls exactly on the box's center, because the ascender above the x-height and the descender below the baseline are both 7.07 pt, so the band and the box agree and would change nothing. The centroid is the only candidate that differs. I rendered both at 2x and compared them zoomed with a crosshair on the plate's center (`optical-center-compare/compare-zoom.png`). They differ by 1.2 device pixels. I kept the centroid because it is the one measurable definition of where the mass of the mark is, the l with its ascender and the i's dot put more ink above the x-height than the p's stem puts below the baseline, and the lower position does not read as sagging at 2x. Setting `opticalCenter` to the box's center (23.525, 17.68) reverses it, with the measuring test changed to match. The owner's eye decides (SPEC 19, item 25).

The whole plate is the settings button. `WordmarkButton` now spans the plate, with the pointing-hand cursor over all of it. Hover moves the wordmark to the plate palette's `accentText`: 6.75 to 1 on Day's plate and 9.47 to 1 on Graphite's, over the 3 to 1 the brief asks for. `WordmarkLayer` used `accent` for this and now uses `accentText`. The focus ring moved off the button's own layer to a child layer inset 8 pt, with an 8 pt radius and the plate's `text`, so it reads on the plate and stays clear of the card's corners. The button's 44 pt minimum went with the glyph-sized hit area, and the plate is far over it. Cmd-comma is unchanged and Cmd-S hides the plate with the sidebar, since the plate is inside the card's tree and the button is a subview of the sidebar.

The list's clearance is measured from the plate's top edge: `listArea` ends 24 pt above it. `Metrics.Wordmark.baseline` and `WordmarkLayer.baseline` are gone, because nothing counts from the baseline now.

`CanvasCapture` no longer carries its own copy of the foot. Its empty-card branch places a `WordmarkPlate` with the same `place(in:scale:)` the app calls, and `CaptureScene.plate` reports the rect it drew. `SidebarScene.wordmarkHover` and the `wordmark-plate` mode of `pli-capture` add the hovered captures.

## Files

Design: `PlateMetrics.swift` (new), `Metrics.swift`, `Appearance.swift`. App: `WordmarkPlate.swift` (new), `CardShape.swift`, `WordmarkLayer.swift`, `WordmarkButton.swift`, `SidebarView.swift`, `CanvasCapture.swift`, `SidebarCapture.swift`, `Sources/PliCapture/main.swift`. Docs: `SPEC.md`. The decision record's section 8b is carried by SPEC 11.4 and was not edited.

Tests are `PlateMetricsTests` and `WordmarkPlateTests` (new), and changes to `MetricsTests`, `WordmarkTests`, `SidebarViewTests`, `SettingsTests` (the button), `SidebarCaptureTests` and `CanvasCaptureTests`.

## Verification

Captures come from `pli-capture <folder> wordmark-plate`, synthetic sessions only, in `captures/out/ui-captures/wordmark-plate/`: the sidebar alone at rest and hovered, and the window at rest and hovered on the 14-inch at 2x and the Odyssey at 1x, each in Graphite and Day. Compared by eye against the brief: the plate runs to the card's bottom edge with the card's rounded bottom corners and a straight top edge, it is the opposite palette in both, the wordmark is centered on it, the list ends well above it, and hover turns the wordmark brass on Graphite's plate and burnt orange on Day's plate over a Graphite card.

Measured from the 14-inch capture at 2x: the plate is 300 px, 150.0 pt, tall with its top edge on row 1942. The wordmark's gaps are 116 px above and 113 px below, which is the 1.2 px optical drop, and 213 px left and right.

## Left

The ring's inset and the choice of center are provisional. The curved bottom corners were checked zoomed at 8x in Day, where the dark plate meets the light card, and show no fringe of the card's fill or hairline.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
