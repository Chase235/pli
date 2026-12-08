#!/bin/bash
# Builds a pli release for Apple silicon (SPEC 18): an arm64 release of pli.app signed with the Developer ID
# Application identity under the hardened runtime, in a disk image with an Applications link, notarized by Apple and
# stapled. Writes dist/pli-<version>-arm64.dmg, and beside it dist/pli.dmg, the same file under the one name the
# landing page links to through GitHub's releases/latest/download/pli.dmg, and dist/appcast.xml, Sparkle's feed.
# Upload pli.dmg and appcast.xml to the GitHub release v<version>, published as a full release: the latest/download
# links skip prereleases.
#
# The version is CFBundleShortVersionString in Resources/Info.plist. A release commit, "pli <version>", changes it.
# dist/notes.md, written before the release as "- " lines, becomes the notes in Sparkle's window.
#
# Bedford's setup serves pli: the Developer ID Application certificate in the login keychain, the notary profile made
# with xcrun notarytool store-credentials (PLI_NOTARY_PROFILE, default bedford-notary, a team key that is not tied to
# one app), and the EdDSA key Sparkle's generate_keys keeps in the login Keychain, whose public half is in
# build-app.sh.
#
# A signed release is built only in a clone of github.com/Chase235/pli with nothing uncommitted, so what ships is a
# commit anyone can read. PLI_SCAN_TERMS names a file of words, one a line, that no file in the app may hold in any
# case; the release stops before signing if one does.
#
# --unsigned makes a local test image that is not for sharing. --install swaps the notarized app into
# ~/Applications/pli.app, the copy Sparkle then keeps current. It never replaces an app with no update feed, which was
# built on this Mac rather than released.
set -euo pipefail
root="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
cd "$root"
unsigned=false
install=false
for arg in "$@"; do
  case "$arg" in
    --unsigned) unsigned=true ;;
    --install) install=true ;;
    *) echo "usage: scripts/release.sh [--unsigned] [--install]" >&2; exit 2 ;;
  esac
done
$unsigned && $install && { echo "--install takes a signed release only." >&2; exit 2; }
if ! $unsigned; then
  origin="$(git remote get-url origin 2>/dev/null || true)"
  case "$origin" in
    https://github.com/Chase235/pli|https://github.com/Chase235/pli.git|git@github.com:Chase235/pli.git) ;;
    *) echo "A release is built in a clone of github.com/Chase235/pli. This folder's origin is ${origin:-unset}." >&2; exit 1 ;;
  esac
  [ -z "$(git status --porcelain)" ] || { echo "Commit first: a release is built from a commit." >&2; exit 1; }
fi
installed="$HOME/Applications/pli.app"
if $install && [ -e "$installed" ] \
  && ! /usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$installed/Contents/Info.plist" >/dev/null 2>&1; then
  echo "$installed has no update feed, so it was built on this Mac. Move it aside to install a release." >&2
  exit 1
fi
if [ -n "${PLI_SCAN_TERMS:-}" ]; then
  # An empty folder scans clean on a sound list, so a broken one stops here rather than after the build.
  scripts/scan-terms.sh "$PLI_SCAN_TERMS" "$(mktemp -d)" >/dev/null
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
# Sparkle compares the feed's build against the running app's CFBundleVersion, a whole number one higher each release.
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info.plist)"
profile="${PLI_NOTARY_PROFILE:-bedford-notary}"

identity="$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)"/\1/' || true)"
if ! $unsigned; then
  [ -n "$identity" ] || { echo "No Developer ID Application identity in the keychain." >&2; exit 1; }
  xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
    || { echo "No notary credentials under the profile $profile." >&2; exit 1; }
fi

app="build.noindex/pli.app"
dmg="dist/pli-$version-arm64$($unsigned && echo -test || true).dmg"
# A resumed run (PLI_NOTARY_ID) notarizes the image already built, so the submission and the file stay the same bytes.
resume=false
[ -n "${PLI_NOTARY_ID:-}" ] && resume=true
if $resume; then
  $unsigned && { echo "PLI_NOTARY_ID takes a signed release only." >&2; exit 2; }
  [ -f "$dmg" ] || { echo "No $dmg to resume." >&2; exit 1; }
else
  release=1
  $unsigned && release=0
  PLI_RELEASE="$release" PLI_ARCH=arm64 ./scripts/build-app.sh release >/dev/null
  if ! $unsigned; then
    token="$(/usr/libexec/PlistBuddy -c 'Print :PliUsageToken' "$app/Contents/Info.plist" 2>/dev/null || true)"
    [ -n "$token" ] || { echo "No PostHog token in build-app.sh." >&2; exit 1; }
  fi
  for binary in MacOS/pli Helpers/pli-helper Resources/bin/pli PlugIns/PliDockTile.docktileplugin/Contents/MacOS/PliDockTile; do
    [ "$(lipo -archs "$app/Contents/$binary")" = "arm64" ] || { echo "$binary is not arm64 alone." >&2; exit 1; }
  done
  if [ -n "${PLI_SCAN_TERMS:-}" ]; then
    scripts/scan-terms.sh "$PLI_SCAN_TERMS" "$app" >&2 || { echo "The app holds terms from $PLI_SCAN_TERMS." >&2; exit 1; }
  fi

  if ! $unsigned; then
    sign() { codesign --force --options runtime --timestamp --sign "$identity" "$@"; }
    # Inside out: each nested piece before what holds it, and the app last.
    sign --identifier com.chasegobble.pli.helper "$app/Contents/Helpers/pli-helper"
    sign --identifier com.chasegobble.pli.cli "$app/Contents/Resources/bin/pli"
    sign --identifier com.chasegobble.pli.docktile "$app/Contents/PlugIns/PliDockTile.docktileplugin"
    for part in Versions/B/Autoupdate Versions/B/Updater.app ""; do
      sign "$app/Contents/Frameworks/Sparkle.framework/$part"
    done
    sign "$app"
    codesign --verify --strict --deep "$app"
  fi

  mkdir -p dist
  stage="$(mktemp -d)"
  trap 'rm -rf "$stage"' EXIT
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  # The window's layout, from installer-window.sh. Its picture is found by the volume's name, so the name stays "pli".
  mkdir "$stage/.background"
  cp Resources/Installer/grid.tiff "$stage/.background/grid.tiff"
  cp Resources/Installer/DS_Store "$stage/.DS_Store"
  rm -f "$dmg"
  hdiutil create -volname pli -srcfolder "$stage" -ov -format UDZO -fs APFS "$dmg" >/dev/null
  $unsigned || codesign --force --timestamp --sign "$identity" "$dmg"
fi

if ! $unsigned; then
  # The upload and the wait are separate, so a dropped connection while waiting does not lose a finished upload.
  # PLI_NOTARY_ID resumes a submission Apple already holds for this same image.
  id="${PLI_NOTARY_ID:-}"
  if [ -z "$id" ]; then
    id="$(xcrun notarytool submit "$dmg" --keychain-profile "$profile" --no-wait --output-format json \
      | /usr/bin/python3 -I -c 'import json, sys; print(json.load(sys.stdin)["id"])')"
  fi
  echo "Notary submission $id"
  for attempt in 1 2 3 4 5; do
    xcrun notarytool wait "$id" --keychain-profile "$profile" --timeout 30m && break
    [ "$attempt" = 5 ] && { echo "Apple has not answered for $id. Rerun with PLI_NOTARY_ID=$id." >&2; exit 1; }
    sleep 20
  done
  status="$(xcrun notarytool info "$id" --keychain-profile "$profile" --output-format json \
    | /usr/bin/python3 -I -c 'import json, sys; print(json.load(sys.stdin)["status"])')"
  if [ "$status" != "Accepted" ]; then
    xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
    echo "Notarization ended $status." >&2
    exit 1
  fi
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature -v "$dmg"
  cp "$dmg" dist/pli.dmg

  # The update feed: one item for this release, signed with the EdDSA key in the login Keychain.
  signature="$(.build/artifacts/sparkle/Sparkle/bin/sign_update "$dmg")"
  notes=""
  [ -f dist/notes.md ] && notes="$(sed -n 's/^- \(.*\)$/<li>\1<\/li>/p' dist/notes.md | sed 's/`//g')"
  minimum="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
  cat > dist/appcast.xml <<FEED
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>pli</title>
    <item>
      <title>pli ${version}</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>${build}</sparkle:version>
      <sparkle:shortVersionString>${version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${minimum}</sparkle:minimumSystemVersion>
      <link>https://github.com/Chase235/pli/releases/tag/v${version}</link>
      <description><![CDATA[<ul>${notes}</ul>]]></description>
      <enclosure url="https://github.com/Chase235/pli/releases/download/v${version}/pli.dmg" ${signature} type="application/octet-stream"/>
    </item>
  </channel>
</rss>
FEED
  echo "Wrote dist/appcast.xml"
fi

if $install; then
  # The same one-step swap build-app.sh uses, so the path never points at a half-copied bundle.
  # The old copy stays in the stage folder until the next install, since a running pli still reads from it.
  dest="$HOME/Applications/pli.app"
  next="$HOME/Applications/.pli-stage.app"
  if [ -e "$next" ]; then
    [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$next/Contents/Info.plist" 2>/dev/null)" = "com.chasegobble.pli" ] \
      || { echo "$next is not a pli build; leaving it alone." >&2; exit 1; }
    rm -rf "$next"
  fi
  # From the image itself, so the copy installed is the one Apple notarized.
  mount="$(mktemp -d)"
  hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$mount" >/dev/null
  ditto "$mount/pli.app" "$next"
  hdiutil detach "$mount" >/dev/null
  if [ -e "$dest" ]; then
    /usr/bin/python3 -I -c 'import ctypes, sys; libc = ctypes.CDLL(None, use_errno=True); sys.exit(0 if libc.renamex_np(sys.argv[1].encode(), sys.argv[2].encode(), 2) == 0 else ctypes.get_errno())' "$next" "$dest"
  else
    mv "$next" "$dest"
  fi
  echo "Installed $dest"
fi
shasum -a 256 "$dmg"
echo "Wrote $dmg$($unsigned || echo ' and dist/pli.dmg')"
