#!/bin/bash
# Prints how many times each release's pli.dmg was downloaded, from GitHub's own counts. Sparkle fetches the same file
# for updates, so each count is downloads and updates together. Needs the GitHub CLI.
set -euo pipefail
gh api --paginate repos/Chase235/pli/releases \
  --jq '.[] | .tag_name as $tag | .assets[] | select(.name == "pli.dmg") | "\($tag)\t\(.name)\t\(.download_count)"'
echo "Counts include Sparkle's update downloads."
