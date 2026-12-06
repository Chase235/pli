#!/bin/bash
# Draws the installer window's ground, Day's canvas with its 16 pt dot grid, and has Finder lay out the window: pli's
# icon and the Applications folder on one row of the grid. Writes Resources/Installer/grid.tiff and
# Resources/Installer/DS_Store, which release.sh copies into every disk image. Run it only to change the window. It
# needs ImageMagick and a built app, and it opens a Finder window for a few seconds. Finder writes its labels in black
# over a picture in both appearances, so the ground is Day's, never Graphite's.
set -euo pipefail
root="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
cd "$root"
app="${1:-build.noindex/pli.app}"
out="Resources/Installer"
volume="/Volumes/pli"
[ -d "$app" ] || { echo "No app at $app. Build one first."; exit 1; }
[ ! -e "$volume" ] || { echo "Eject the disk named pli first."; exit 1; }
work="$(mktemp -d /tmp/pli-window.XXXXXX)"
trap 'hdiutil detach "$volume" -quiet 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir -p "$out"

# 640 by 400 pt, drawn at 2x. Dots of 1.5 pt on a 16 pt pitch, as the canvas draws them (Metrics.DotGrid), the first
# a half pitch in from each edge.
dots=()
for y in $(seq 16 32 799); do
  for x in $(seq 16 32 1279); do
    dots+=(-draw "circle $x,$y $((x + 1)).5,$y")
  done
done
magick -size 1280x800 xc:'#ECE6DE' -fill '#D2CABF' "${dots[@]}" -units PixelsPerInch -density 144 "$work/grid@2x.png"
magick "$work/grid@2x.png" -filter box -resize 50% -units PixelsPerInch -density 72 "$work/grid.png"
tiffutil -cathidpicheck "$work/grid.png" "$work/grid@2x.png" -out "$out/grid.tiff" >/dev/null 2>&1

hdiutil create -volname pli -size 120m -fs HFS+ "$work/window.dmg" >/dev/null 2>&1
hdiutil attach "$work/window.dmg" -noautoopen >/dev/null 2>&1
mkdir "$volume/.background"
cp "$out/grid.tiff" "$volume/.background/grid.tiff"
cp -R "$app" "$volume/pli.app"
ln -s /Applications "$volume/Applications"
# Both icons sit on dots, 184 and 456 across and 184 down, centered on the window's width.
osascript >/dev/null <<'A'
with timeout of 60 seconds
    tell application "Finder"
        tell disk "pli"
            open
            set w to container window
            set current view of w to icon view
            set toolbar visible of w to false
            set statusbar visible of w to false
            set bounds of w to {300, 160, 940, 588}
            set o to icon view options of w
            set arrangement of o to not arranged
            set icon size of o to 96
            set text size of o to 13
            set background picture of o to file ".background:grid.tiff"
            set position of item "pli.app" to {184, 184}
            set position of item "Applications" to {456, 184}
            update without registering applications
            delay 2
            close w
        end tell
    end tell
end timeout
A
sync
cp "$volume/.DS_Store" "$out/DS_Store"
# Finder records this Mac's disk IDs in the file, which is public. The picture is found without them.
perl -0pi -e 's/[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}/00000000-0000-0000-0000-000000000000/g' "$out/DS_Store"
echo "Wrote $out/grid.tiff and $out/DS_Store"
