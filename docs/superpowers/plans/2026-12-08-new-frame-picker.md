# New Frame picker: plan

The owner approved the design on 2026-12-08. Cmd-T and Cmd-Shift-T open a list in the command palette's card. The list holds the active frame's folder, the favorites and "Other…". Other opens the macOS folder panel. The sidebar's Favorites section goes away. The feature is public. Lab's model step runs after the pick, as any room's step does.

## Decisions carried in

- **Rows, top to bottom.**
  - The active frame's folder comes first when it is not a favorite. It has no number, so Cmd-T then Return still opens a frame where the active frame works.
  - Then the favorites in pinned order. Each shows its folder name over its path, written with `~`, and its number 1 to 9 at the right.
  - "Other…" comes last.
- **Highlight.** It starts on the active frame's folder, in either place, or on the first row when no frame is open.
- **Keys.**
  - Typing filters, as in the palette. A digit typed into the empty field opens that favorite.
  - Cmd-Backspace in the empty field unpins the highlighted favorite.
  - Return opens the highlighted row and Escape closes the list. Any command run while the list is open closes it.
- **Other…** opens NSOpenPanel for folders only. The panel's title is "Choose a Folder" and its button is "Open". It takes the room's appearance, dark or light, and starts in the home folder. The chosen folder's repository resolves as `pli open` resolves one. A folder chosen there is not pinned.
- **Words.**
  - Headers: "New Frame" and "New Claude Code Frame".
  - Field hint: "Search favorites". With no favorites, it reads "Cmd-D pins a frame's folder here".
- **Pinning.** Cmd-D pins the active frame's folder, and unpins it when it is pinned already.
- **Opening a favorite.** The palette's favorite targets stay, and they open a frame directly.
- **Sidebar.** The Favorites section, the empty-favorites line and their metrics leave the sidebar. The list starts at the navigator's header: the switch in the public edition, the Frames label in the private one.

## Tasks

1. **Content.** `NewFramePickerContent` gives the header, the hint and the entries for a kind, the favorites and the active place. Test the words, the order, the numbers, the active row, Other last and the empty hint.
2. **Picker.** `NewFramePicker` is the palette overlay and card, after `ModelPicker`. Test that a digit opens a favorite, that Cmd-Backspace unpins, that Escape and any other command choose nothing, and that the highlight starts on the active row.
3. **Folder panel.** A `FolderChoosing` protocol, an NSOpenPanel implementation and repository resolution. Test with a fake panel.
4. **Wiring.** `.newFrame` and `.newClaudeFrame` open the picker. A pick runs `requestLeaf(kind, in: place)`, so a room's step still follows. Test that Cmd-T opens the picker and a pick opens a frame in that place.
5. **Sidebar.** Remove the favorites from `SidebarLayout`, the controller, the rows, the metrics and the captures. Keep Cmd-D. Update the sidebar tests.
6. **SPEC.** Cover 6.2 New Frame, 11's list, 14's keyboard map, 15.3's metrics and the private sidebar paragraph.
7. **Captures and the full suite.** Capture the picker in both palettes. Run the full suite and the public copy.
