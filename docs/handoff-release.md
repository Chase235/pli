# Handoff: releases and updates

pli now ships the way Bedford does: a signed, notarized disk image on a GitHub release, and Sparkle inside the app to find the next one. SPEC 18 holds the rules. This page holds the steps and what is still the owner's to do.

## What exists on this Mac

- `dist/pli-0.1.0-arm64.dmg` and `dist/pli.dmg`, the same file: arm64, Developer ID, hardened runtime, notarized by Apple and stapled. `spctl` reads it as "Notarized Developer ID".
- `dist/appcast.xml`, Sparkle's feed for 0.1.0, its enclosure signed with the EdDSA key Bedford already uses.
- `dist/notes.md`, the five notes Sparkle's window shows.
- `dist/` is ignored by git. The same files are on the public release v0.1.0.

## Cutting a release

1. Change `CFBundleShortVersionString` to the new version and raise `CFBundleVersion`, a whole number, by one, in `Resources/Info.plist`, and commit that alone as "pli X.Y.Z". Edit the two strings in place; PlistBuddy reorders the whole file. Change `Release.version` in `Sources/PliProtocol/Release.swift` to the same version in that commit: it names the helper build and what pli reports to terminal programs, and a test holds it to the Info.plist.
2. Write `dist/notes.md`, one `- ` line per change.
3. Run `scripts/release.sh`. It stops before signing when `build-app.sh` holds no PostHog token (`usage_token`), so no release ships without its usage counts. It takes five to ten minutes, most of it Apple's. If the wait for Apple drops, it prints the submission's id; rerun with `PLI_NOTARY_ID=<id> scripts/release.sh` and it picks up the same image. Then run `scripts/public-copy.sh` and commit the public copy as "pli X.Y.Z".
4. Push, then publish: `gh release create vX.Y.Z dist/pli.dmg dist/appcast.xml --title "pli X.Y.Z" --notes-file <notes>`. A full release, never a prerelease, since the feed and the download link both read `releases/latest`.
5. On this Mac, `scripts/release.sh --install` swaps the notarized app into `~/Applications/pli.app`. Quit pli with plain Quit first; the sessions carry on in their helpers.

The release notes on GitHub end, as Bedford's do, with: "pli checks for updates once a day. To check now, choose Check for Updates in the pli menu."

## The installer window

`scripts/installer-window.sh` draws Day's dot grid and has Finder record the layout into `Resources/Installer/`. Run it only to change the window. It opens a Finder window for a few seconds.

## What waits on the owner

- **The repository.** Published 2026-12-05 on the owner's word, by Bedford's route: this repository is `Chase235/pli-private`, and `Chase235/pli` is the public copy that `scripts/public-copy.sh` writes into `../pli-public`, under GitHub's noreply address and without the retired Scraps handoffs. Release v0.1.0 carries `pli.dmg` and `appcast.xml`, and the download link and the feed both resolve.
- **The first install.** The installed pli is a local build under the Apple Development identity. The release build is signed by the Developer ID team, so macOS asks once more for each protected folder, Desktop first, the first time it opens. Until it is answered, helpers cannot reach worktrees under `~/Desktop`.
- **A run on macOS 14.** It is the declared minimum, and every run so far was on macOS 27.
