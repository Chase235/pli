# Handoff: settings and the app icons

The settings card, its scrim, the wordmark button and the three app icons. SPEC 11.5 and 11.6 are the contract, the brief is `settings-brief-2026-11-21.md` in the effort folder, and this page covers how the parts fit and what to look at.

## The parts

`SettingsModel` holds the four choices: the icon and the Option key, which it writes to the user defaults under `appIcon` and `optionKey` and hands to the app, the appearance, which goes through `AppearanceModel`'s pin, and the text size, which runs the commands behind Cmd-plus, Cmd-minus and Cmd-0. It reads how many frames show their text from the canvas, whose text cap is that number.

`SettingsGeometry` is the card's layout as plain rectangles, counted down from its top left. `SettingsLayer` draws the card as layers inside a `CardLayer` at the overlay depth, so a capture draws it with the same renderer as the app. `SettingsPanelView` takes the pointer and the keys and holds the accessibility tree, with radio groups for the icons, the appearance and the Option key. `SettingsOverlay` is the scrim: its layer carries a Gaussian blur as a background filter and a tint of `bg`. `SettingsPresenter` adds the overlay to `WindowHost` when settings open and removes it when they close, so the filter exists only while the card shows.

The wordmark in the sidebar is a `WordmarkButton` over the glyph, 44 pt each way at least. A click runs the `settings` command, which Cmd-comma and the palette also run. Tab in the sidebar list moves focus to it.

The Option key setting replaces the old `OptionAsAlt` default, because nothing had shipped. Both sends Alt for either key, Left only for the left key, and Both compose sends neither.

## The icon mechanism

The bundle's icon is Field, compiled from `Resources/AppIcon.icon` by `actool`. While pli runs, `AppController` sets the Dock image from `Resources/AppIcons` inside the bundle. While it is closed, the `PliDockTile` plug-in draws the stored choice.

Two mechanisms were tested on built, signed copies under `captures/out/settings-icon-test/`.

`NSWorkspace.setIcon` on the bundle returned true and showed the new icon in Finder, and `codesign --verify --deep --strict` then failed: it adds an `Icon` file and a `com.apple.FinderInfo` attribute to the bundle. A bundle that fails strict verification loses its privacy grants and its Gatekeeper standing.

The Dock tile plug-in leaves the signature valid, `codesign --verify --deep --strict` passes on the bundle and on the plug-in, the plug-in loads with its principal class conforming to `NSDockTilePlugIn`, and the app launches (a smoke run on the copy). The cost is a second signed bundle and a notification the app posts so a running Dock redraws. It was chosen for the signature.

Not verified: the Dock's own drawing of a non-Field choice with pli closed. Putting a copy in the Dock would change the owner's Dock, so that check is left to a hand test: choose Petals, quit, and look at the Dock.

## Checks

The layer-tree test opens settings, finds the background filter in the window's layers, closes, and finds none. The idle test walks every layer while settings are open and still and finds no animation. A smoke run with three synthetic sessions and settings open for 5, 20 and 60 seconds used 19.4, 19.9 and 20.4 ms of CPU, so the cost is the one-time open and nothing runs while the card sits. The window in a smoke run is never shown, so the compositor's work on the blur is not in that number.

The captures are in `captures/out/ui-captures/settings/`: settings open in Graphite and Day with Field chosen, with Moon chosen and a larger text size, and with a tile hovered, and the wordmark hovered with settings closed. The capture renderer draws the scrim's blur, so the scenes show the real filter. They are not a screenshot of a running window.

## Open items

The names Field, Petals and Moon, the scrim's blur and tint, the hover in brass, and whether opening and closing should move stay with the owner. Text size and the Option key were added on the lead's judgment.

The source artwork is 512 px, so the largest Finder sizes are soft until a larger source exists.

The captures show a thin darker rim along the window's border under the scrim. The blur is not sampling past the edge. The scene under the scrim already has a 10 pt strip of `bg` around the window, darker than the card surface (Day 236, 230, 222 against 246, 241, 234; Graphite 19, 18, 17 against 26, 25, 23), and a 12 pt Gaussian blur spreads that strip about 24 pt inward. Clamping the filter's input before the blur changes nothing: the three settings captures come out byte for byte the same. In the Day capture the top 4 px average 237.5, 231.6, 223.0 against 240.7, 235.5, 227.5 at 96 to 120 px in, about 3.5 of 255. In the Graphite capture the same rows read 24.4, 23.1, 19.8 against 21.6, 21.5, 19.6, so no darker rim shows there. All pixel values are from `pli-capture` at 2x, and a live window was not checked.

If the rim should go, the scrim would have to blur a scene without the inset, or tint more at the edge. Either departs from SPEC 11.5, which tints the whole window evenly, so it stays with the owner as a design choice and the filter stays as it is.
