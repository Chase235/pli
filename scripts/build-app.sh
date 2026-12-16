#!/bin/sh
# Assembles build.noindex/pli.app from the SwiftPM products, signs it, and with --install swaps it into ~/Applications/pli.app.
# The folder's .noindex suffix keeps Spotlight from listing the build beside the installed app.
# Signing uses PLI_SIGN_IDENTITY, or the one Apple Development identity in the login keychain. An ad hoc signature
# loses every privacy grant on each rebuild, because its designated requirement is the build's own hash.
set -eu
cd "$(dirname "$0")/.."
config=release
install=0
for arg in "$@"; do
  case "$arg" in
    debug|release) config="$arg" ;;
    --install) install=1 ;;
    *) echo "usage: scripts/build-app.sh [debug|release] [--install]" >&2; exit 2 ;;
  esac
done

# PLI_ARCH builds for one architecture, as the release does with arm64.
arch=""
[ -n "${PLI_ARCH:-}" ] && arch="--arch $PLI_ARCH"
swift build -c "$config" $arch --product PliApp
swift build -c "$config" $arch --product pli-helper
swift build -c "$config" $arch --product pli
swift build -c "$config" $arch --product PliDockTile
bin="$(swift build -c "$config" $arch --show-bin-path)"
app="build.noindex/pli.app/Contents"
mkdir -p "$app/MacOS" "$app/Helpers" "$app/Resources/bin"
cp -f Resources/Info.plist "$app/Info.plist"
# PostHog's public, write-only token for the pli project. Only a release build carries it, so a build made here never
# sends a usage count (docs/analytics-design.md).
usage_token="phc_or8y4NBvi2AkYBhCNNotzUqqV5uebSfQcypVBL6eLt8X"

# Only a release build carries the update feed and key (SPEC 18), so a build made here never checks and is never
# replaced by a released one. The key is the EdDSA key Sparkle's generate_keys keeps in the login Keychain.
if [ "${PLI_RELEASE:-}" = "1" ]; then
  plist="$app/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :SUFeedURL string https://github.com/Chase235/pli/releases/latest/download/appcast.xml" "$plist"
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string j34X2uJt0hbOy6B9Tx+0eNpmiA1NmjyHIc4Ly+/5/4U=" "$plist"
  /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool true" "$plist"
  if [ -n "$usage_token" ]; then
    /usr/libexec/PlistBuddy -c "Add :PliUsageToken string $usage_token" "$plist"
  fi
fi
cp -f "$bin/PliApp" "$app/MacOS/pli"
# Sparkle, the updater, sits in Contents/Frameworks. pli is not sandboxed, so its XPC services are left out.
rm -rf "$app/Frameworks"
mkdir -p "$app/Frameworks"
sparkle="$bin/Sparkle.framework"
[ -d "$sparkle" ] || sparkle=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
ditto "$sparkle" "$app/Frameworks/Sparkle.framework"
rm -rf "$app/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$app/Frameworks/Sparkle.framework/XPCServices"
otool -l "$app/MacOS/pli" | grep -q "@executable_path/../Frameworks" \
  || install_name_tool -add_rpath @executable_path/../Frameworks "$app/MacOS/pli"
cp -f "$bin/pli-helper" "$app/Helpers/pli-helper"
cp -f "$bin/pli" "$app/Resources/bin/pli"
if [ -d Resources/licenses ]; then cp -R Resources/licenses "$app/Resources/"; fi
if [ -d Resources/icons ]; then cp -R Resources/icons "$app/Resources/"; fi
# The bundle's own icon is Field, compiled from the Icon Composer package into the form macOS draws natively: Assets.car
# for the system's masking and light, and an icns for the readers that predate it.
if xcrun --find actool >/dev/null 2>&1; then
  compiled="$(mktemp -d)"
  xcrun actool "$(pwd -P)/Resources/AppIcon.icon" --compile "$compiled" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$compiled/partial.plist" --output-format human-readable-text >/dev/null
  cp -f "$compiled/Assets.car" "$compiled/AppIcon.icns" "$app/Resources/"
  rm -rf "$compiled"
else
  echo "warning: no actool; the bundle has no icon of its own" >&2
fi
# The Dock draws the chosen icon while pli is closed through this plug-in, which the Dock loads in its own process. It
# reads the `appIcon` default, so nothing inside the signed bundle changes when the choice does.
plug="$app/PlugIns/PliDockTile.docktileplugin/Contents"
rm -rf "$app/PlugIns"
mkdir -p "$plug/MacOS"
cp -f Resources/DockTile-Info.plist "$plug/Info.plist"
cp -f "$bin/libPliDockTile.dylib" "$plug/MacOS/PliDockTile"
# A release drops the debug map, which names the build Mac's folders. Function names stay for crash reports.
if [ "${PLI_RELEASE:-}" = "1" ]; then
  strip -S -no_code_signature_warning "$app/MacOS/pli" "$app/Helpers/pli-helper" "$app/Resources/bin/pli" "$plug/MacOS/PliDockTile"
fi
# The launch splash's image (SPEC 12.5). A larger file of the same aspect replaces it with no code change.
cp -f Resources/splash.png "$app/Resources/splash.png"
cp -f Resources/setup.md "$app/Resources/setup.md"
# The three choices of the settings window, which the running app puts in the Dock.
mkdir -p "$app/Resources/AppIcons"
cp -f Resources/AppIcons/*.png "$app/Resources/AppIcons/"

identity="${PLI_SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
  count="$(security find-identity -v -p codesigning 2>/dev/null | grep -c '"Apple Development: ' || true)"
  if [ "$count" = "1" ]; then
    identity="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p')"
  elif [ "$count" -gt 1 ]; then
    echo "error: several Apple Development identities; set PLI_SIGN_IDENTITY" >&2; exit 1
  else
    identity="-"
    echo "warning: no Apple Development identity; signing ad hoc, so privacy grants reset on every build" >&2
  fi
fi
codesign --force --timestamp=none --sign "$identity" --identifier com.chasegobble.pli.helper "$app/Helpers/pli-helper"
codesign --force --timestamp=none --sign "$identity" --identifier com.chasegobble.pli.cli "$app/Resources/bin/pli"
codesign --force --timestamp=none --sign "$identity" --identifier com.chasegobble.pli.docktile "$app/PlugIns/PliDockTile.docktileplugin"
# Sparkle's helpers are signed before the framework, and the framework before the app.
for part in Versions/B/Autoupdate Versions/B/Updater.app ""; do
  codesign --force --timestamp=none --sign "$identity" "$app/Frameworks/Sparkle.framework/$part"
done
codesign --force --timestamp=none --sign "$identity" build.noindex/pli.app

if [ "$install" = "1" ]; then
  dest="$HOME/Applications/pli.app"
  stage="$HOME/Applications/.pli-stage.app"
  mkdir -p "$HOME/Applications"
  if [ -e "$stage" ]; then
    if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$stage/Contents/Info.plist" 2>/dev/null)" != "com.chasegobble.pli" ]; then
      echo "error: $stage is not a pli build; leaving it alone" >&2; exit 1
    fi
    rm -rf "$stage"
  fi
  ditto build.noindex/pli.app "$stage"
  if [ -e "$dest" ]; then
    # One rename(2) swap, so the path never points at a half-copied bundle.
    /usr/bin/python3 -I -c 'import ctypes, sys; libc = ctypes.CDLL(None, use_errno=True); sys.exit(0 if libc.renamex_np(sys.argv[1].encode(), sys.argv[2].encode(), 2) == 0 else ctypes.get_errno())' "$stage" "$dest"
  else
    mv "$stage" "$dest"
  fi
  echo "$dest"
else
  echo "build.noindex/pli.app"
fi
