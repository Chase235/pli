# Handoff: usage gauges

Branch `usage-gauges`. The design is Route A, round 3, in the Figma file's page "pli · gauges · round 1". The research behind it is `reports/Gauge design from Braun Audi Porsche.md` in the effort folder. SPEC 11.12, the `limit` row of 15.1 and 16.2 carry the contract.

## What changed

Two dials sit above the wordmark plate and read the account's week limit and its Fable limit. Each is an open arc of 240 degrees, zero at 8 o'clock and the limit at 4, 92 pt across. A 3 pt fill in `text` runs over thin ticks in `textFaint`, a pace mark in `textDim` stands where an even spend would be, and the number sits at the center in SF Mono 20. One line under the pair reads "resets Sun 4:59 PM", because both windows reset together.

A dial takes the new `limit` token for its fill and number once its limit is spent or runs 10 points ahead of the week. `limit` is the terminal's bright red in each palette, `#CF8576` in Graphite and `#682418` in Day, at 6.08 and 10.08 to 1 on `surface`.

`Metrics.Gauge` in PliDesign holds the geometry, the fit rule for narrow cards and the warning rule. `UsageGauges` and `GaugeDial` in PliUI draw it as fixed shape and text layers in the card's `content`, redrawn only when the reading, the palette or the card's width changes. `SidebarView.showUsage` brings the band into the card, and `listArea` and the Scraps status line now stop 24 pt above the band.

`UsageMonitor` holds the reading. `ClaudeUsage` gets it by running `claude` once through the git module's `Runner`, with Claude Code's usage control request on stdin over stream-json. The run spends no tokens and takes under a second. It turns hooks and MCP servers off and strips `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT` and `ANTHROPIC_API_KEY`, so it answers for the owner's own login. `CLAUDE_CONFIG_DIR` names the account, which is how rooms will point each room at its own. Until rooms land it reads the default login, which is Personal on this Mac. The monitor asks at launch, after a frame's agent leaves `working`, and every 15 minutes, never twice inside 2 minutes. `SessionManager.onReplyFinished` is the new hook.

The request is not in Anthropic's public docs. It was found in Claude Code 2.1.337 and checked live on both logins on 2026-12-05: Personal read week 79.1 percent and Fable 20.7, Work read 0.4 and 0. If a later Claude Code drops it, the dials read "No reading" and nothing else breaks.

## Files

Design: `GaugeMetrics.swift` (new), `ColorTokens.swift`. App: `UsageReading.swift`, `UsageMonitor.swift`, `UsageGauges.swift` (new), `SidebarView.swift`, `SidebarText.swift` (baseline placement), `Fonts.swift`, `SessionManager.swift`, `AppController.swift`, `SidebarCapture.swift`, `Sources/PliCapture/main.swift`. Docs: `SPEC.md`.

Tests are `GaugeMetricsTests` and `UsageGaugeTests` (new), and `ColorTokenTests` for `limit` on `surface`.

## Verification

`swift test`: every suite passes but one test, `WorktreesRepositoriesTests.aChangeToTheAddedListShowsAtOnceOnTheNextStart`, which failed once in the full parallel run on a watcher count and passes alone. It touches nothing this branch changed.

Captures come from `pli-capture <folder> usage-gauges`, synthetic readings at a fixed time, in `captures/out/ui-captures/usage-gauges/`: rest, ahead, spent, no reading and waiting, each in Graphite and Day. Compared by eye against round 3. They match on the arc, ticks, pace mark, warning color, type and spacing.

## Left

The Figma's reset line says "Sat". 2026-12-06 is a Sunday, so the build's "resets Sun 4:59 PM" is right and the Figma text is wrong.

The dials carry no accessibility label yet. A reading older than its reset shows until the next request, at most 15 minutes. The stale state stays the report's open question.

The build is not installed. The lead merges, builds from main and installs with `scripts/build-app.sh release --install`.
