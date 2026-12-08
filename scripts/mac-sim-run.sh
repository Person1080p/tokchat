#!/usr/bin/env bash
# Install + launch TokChat in the iOS Simulator on the Mac, open links, screenshot, copy shots + log back.
#   ./mac-sim-run.sh [--device NAME] [--os 27.0|17.0] [--url https://...]... [--shots DIR] [--wait SECS] [--keep-data]
# Links are passed as the -tcOpenURL launch argument (one fresh launch per URL), because `simctl openurl` shows an
# "Open in TokChat?" prompt that can't be dismissed from the CLI.
# Shots: 00-launch.png, then NN-<slug>.png per --url; log: app.log.
set -euo pipefail
MAC="${MAC_HOST:-mac}"
DEVICE=""; OS=27.0; WAIT=8; WIPE=1
SHOTS="$(cd "$(dirname "$0")/.." && pwd)/.sim-shots"
URLS=()
while [[ $# -gt 0 ]]; do case $1 in
  --device) DEVICE=$2; shift 2;; --os) OS=$2; shift 2;; --url) URLS+=("$2"); shift 2;;
  --shots) SHOTS=$2; shift 2;; --wait) WAIT=$2; shift 2;; --keep-data) WIPE=0; shift;;
  *) echo "unknown arg $1"; exit 2;; esac; done
if [[ -z $DEVICE ]]; then [[ $OS == 17.0 ]] && DEVICE="iPhone 15 Pro" || DEVICE="iPhone 18 Pro"; fi
mkdir -p "$SHOTS"
TAG="${OS//./-}"
RDIR="~/tokchat-ci/shots/$TAG"
ssh "$MAC" "rm -rf $RDIR; mkdir -p $RDIR"
QURLS=""; for u in "${URLS[@]:-}"; do [[ -n $u ]] && QURLS+=" '${u//\'/}'"; done
ssh "$MAC" "DEVICE='$DEVICE' OS='$OS' WAIT='$WAIT' RDIR='$RDIR' WIPE='$WIPE' bash -s --$QURLS" <<'REMOTE'
set -euo pipefail
RDIR=${RDIR/#\~/$HOME}
START=$(date +%s)
RT="com.apple.CoreSimulator.SimRuntime.iOS-${OS//./-}"
UDID=$(xcrun simctl list devices "$OS" available | grep -F "    $DEVICE (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)
if [[ -z $UDID ]]; then
  DT="com.apple.CoreSimulator.SimDeviceType.$(echo "$DEVICE" | tr ' ' '-')"
  UDID=$(xcrun simctl create "$DEVICE" "$DT" "$RT")
fi
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 --operatorName "" || true
xcrun simctl terminate "$UDID" com.tokchat.app 2>/dev/null || true
[[ $WIPE == 1 ]] && xcrun simctl uninstall "$UDID" com.tokchat.app 2>/dev/null || true
xcrun simctl install "$UDID" ~/tokchat-ci/out/TokChat.app
xcrun simctl launch "$UDID" com.tokchat.app >/dev/null
sleep "$WAIT"
xcrun simctl io "$UDID" screenshot "$RDIR/00-launch.png" 2>/dev/null
i=1
for u in "$@"; do
  [[ -z $u ]] && continue
  xcrun simctl terminate "$UDID" com.tokchat.app 2>/dev/null || true
  xcrun simctl launch "$UDID" com.tokchat.app -tcOpenURL "$u" >/dev/null
  sleep "$WAIT"
  slug=$(echo "$u" | sed -E 's|^[a-z]+://||; s|[^A-Za-z0-9]+|-|g; s|-+$||' | cut -c1-60)
  xcrun simctl io "$UDID" screenshot "$RDIR/$(printf %02d $i)-$slug.png" 2>/dev/null
  i=$((i+1))
done
MINS=$(( ( $(date +%s) - START ) / 60 + 2 ))
xcrun simctl spawn "$UDID" log show --style compact --last ${MINS}m \
  --predicate 'subsystem == "com.tokchat.app"' > "$RDIR/app.log" 2>&1 || true
REMOTE
rm -rf "${SHOTS:?}/$TAG"; rsync -a "$MAC:tokchat-ci/shots/$TAG/" "$SHOTS/$TAG/" 2>/dev/null \
  || { mkdir -p "$SHOTS/$TAG"; ssh "$MAC" "tar -C ~/tokchat-ci/shots/$TAG -cf - ." | tar -C "$SHOTS/$TAG" -xf -; }
echo "shots in $SHOTS/$TAG:"; ls "$SHOTS/$TAG"
