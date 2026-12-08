#!/usr/bin/env bash
# Builds the sideloadable IPA (unsigned: KravaSign signs it) → xtool/TokChat.ipa
#
#   ./scripts/package-ipa.sh              xtool dev build --ipa -c release, then stamp the version
#   ./scripts/package-ipa.sh --no-build   stamp the existing xtool/TokChat.ipa again
#
# Never `xtool dev build --sign` or `xtool setup`: signing happens on the phone with KravaSign.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/share/swiftly/bin:$HOME/.local/bin:$PATH"

if [[ "${1:-}" != "--no-build" ]]; then
  rm -rf xtool/TokChat.app xtool/TokChat.ipa
  xtool dev build --ipa -c release
fi
[[ -f xtool/TokChat.ipa ]] || { echo "xtool/TokChat.ipa not found"; exit 1; }

# Version stamp: the build number is the commit count (+1 for uncommitted changes), so every IPA is newer than
# the last one and KravaSign updates in place. The date is the commit's, so the IPA stays deterministic.
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 0)
COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo none)
if [[ -n "$(git status --porcelain -- . 2>/dev/null)" ]]; then BUILD=$((BUILD + 1)); COMMIT="$COMMIT+"; fi
BUILT_AT=$(git log -1 --format=%ct 2>/dev/null || date +%s)

python3 -I scripts/stamp_ipa.py --ipa xtool/TokChat.ipa \
  --short-version "1.0.$BUILD" --build-number "$BUILD" --commit "$COMMIT" --built-at "$BUILT_AT"
ls -la xtool/TokChat.ipa
