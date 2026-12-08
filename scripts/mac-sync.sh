#!/usr/bin/env bash
# Mirror the project to the Mac mini (mac:~/tokchat-ci/app). Excludes build output.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
MAC="${MAC_HOST:-mac}"
ssh "$MAC" 'mkdir -p ~/tokchat-ci/app'
if command -v rsync >/dev/null && ssh "$MAC" 'command -v rsync' >/dev/null; then
  rsync -a --delete --exclude '.build*' --exclude 'xtool/' --exclude '.sim-shots/' --exclude '__pycache__/' \
    --exclude '*.ipa' --exclude '.DS_Store' --exclude '.git/' "$HERE/" "$MAC:tokchat-ci/app/"
else
  ssh "$MAC" 'find ~/tokchat-ci/app -mindepth 1 -maxdepth 1 -exec rm -rf {} +'
  tar -C "$HERE" --exclude='.build*' --exclude=xtool --exclude=.sim-shots --exclude='*.ipa' --exclude=.git -cf - . \
    | ssh "$MAC" 'tar -C ~/tokchat-ci/app -xf -'
fi
echo "synced $HERE -> $MAC:~/tokchat-ci/app"
