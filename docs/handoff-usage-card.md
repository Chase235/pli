# Handoff: usage card

Branch `rooms`, after the gauge fix at 9a7f3e7. The owner asked on 2026-12-05 for a card that opens from the gauges and shows the usage figures Claude serves that he can use and read, in tabs with Usage first, with a plain way out. He said "dive in", so the layout and words are the lead's and wait on his look. SPEC 11.14 carries the contract.

## What changed

A click on the gauges, or Show Usage in the palette, opens a 560 pt card over the settings scrim for the room on screen. Its title is the room's name, and its tabs, Usage, Stats and Models, sit in the title's row. Escape, Done, a click outside, Show Usage again or any other command closes it.

Usage lists Current session, All models this week and Fable this week, each with its share, its reset and a bar carrying the gauges' pace mark and warning color, then Extra usage. Opening asks the login for a fresh reading under the 11.12 spacing and backoff. Stats reads Claude Code's own stats file in the room's config folder: an activity grid of the last 34 weeks, sessions, messages, tool calls and active days for 30 days and all time, both streaks, the busiest day and the peak hour. Models ranks the last 30 days' models by their share of tokens.

`UsageReading` now carries the 5-hour session window, the plan and extra usage. `UsageMonitor` records when its last reading came. `UsageStats` reads the stats file. `UsageCard`, `UsageCardLayer` and `UsageCardView` hold the words, geometry, layers, view and presenter, and `UsageButton` is the gauges' click target. The window's minimum grew to hold the card, 608 by 602 pt.

## Files

Design: `UsageCardDesign.swift` (new). App: `UsageReading.swift`, `UsageMonitor.swift`, `UsageStats.swift`, `UsageCard.swift`, `UsageCardLayer.swift`, `UsageCardView.swift`, `UsageButton.swift`, `UsageCardCapture.swift` (all new but the first two), `SidebarView.swift`, `AppController.swift`, `CommandCatalog.swift`, `CommandRegistry.swift`, `Sources/PliCapture/main.swift`. Docs: `SPEC.md`.

Tests: `UsageCardTests` (new), and `KeyboardMapTests` for the seventh palette-only command.

## Verification

`swift test`: every target passes, 997 tests in the UI suite.

The stats reader was run once against the owner's Personal file, read-only and not committed: 179 sessions and 103,609 messages in 30 days, 1,004 and 288,972 all time, a 34-day streak, peak hour 2 PM, Opus 5.5 at 79 percent of tokens. Work's file stops on 2026-07-05, so its Stats tab shows July.

Captures come from `pli-capture <folder> usage-card`, synthetic readings and stats at a fixed time, in `captures/out/ui-captures/usage-card/`, with six states side by side in `review-sheet.png`. Checked by eye.

## Left

The words and layout wait on the owner's look before install. Claude Code's day and week breakdown by skill, agent, plugin and MCP server is left out until its shape can be seen on a login that has one; the longest session and the cost estimate are left out as misleading. The Personal login's live answer was refused during the build, so its extra-usage section is checked against Work's answer and synthetic ones only.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
