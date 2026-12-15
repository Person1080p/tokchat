#!/usr/bin/env bash
# Real touch gestures for an already-running app in an iOS Simulator on the Mac (XCUITest runner in ~/tokchat-touch).
#   sim-touch.sh [--udid UDID] [--app BUNDLE_ID] start | stop | status
#   sim-touch.sh [--udid UDID] tap X Y | longpress X Y SECS | swipe X1 Y1 X2 Y2 SECS | edgeswipe X2 SECS
#                            | pinch X Y SCALE SECS | type TEXT | app BUNDLE_ID | activate | dump
# Coordinates are points (screenshot pixels / 3). A gesture auto-starts the runner, blocks until done, prints the result.
# The target app is never launched (only activated); default bundle id com.tokchat.app, switch with `app <id>`.
set -euo pipefail
MAC="${MAC_HOST:-mac}"; UDID=${TC_UDID:-0783DE4E-DB2F-4A27-BC0D-C2AD6EC0851C}; APP=com.tokchat.app
while [[ ${1:-} == --* ]]; do case $1 in
  --udid) UDID=$2; shift 2;; --app) APP=$2; shift 2;; --mac) MAC=$2; shift 2;; *) echo "unknown option $1" >&2; exit 2;; esac; done
[[ $# -ge 1 ]] || { sed -n 2,7p "$0" >&2; exit 2; }
D=/tmp/tc-touch
rssh() { ssh -o BatchMode=yes "$MAC" "$@"; }

send() { # $1 = command line; waits up to $2 s for the result
  rssh "D=$D; rm -f \$D/result; printf '%s\n' '$1' > \$D/cmd.tmp && mv \$D/cmd.tmp \$D/cmd
    for i in \$(seq 1 \$((${2:-60}*20))); do [ -s \$D/result ] && { cat \$D/result; echo; exit 0; }; sleep 0.05; done
    echo 'error timeout waiting for runner'; exit 1" | grep -v '^$' | tee /tmp/.tc-last >/dev/null; cat /tmp/.tc-last
  ! grep -q '^error' /tmp/.tc-last
}

running() { rssh "[ -f $D/ready ] && [ \"\$(cat $D/udid 2>/dev/null)\" = $UDID ] && pgrep -f 'TCTouchUITests' >/dev/null"; }

start() {
  running && { echo "runner already running on $UDID"; return 0; }
  rssh "mkdir -p $D; [ -f $D/ready ] && { printf 'quit\n' > $D/cmd; sleep 1; }; pkill -f 'xcodebuild.*TCTouchUITests' || true; rm -f $D/ready $D/cmd; echo $UDID > $D/udid; echo $APP > $D/app
    cd ~/tokchat-touch
    [ -d build/Build/Products ] || xcodebuild build-for-testing -project TCTouch.xcodeproj -scheme TCTouchUITests -destination 'id=$UDID' -derivedDataPath build >$D/build.log 2>&1
    nohup xcodebuild test-without-building -project TCTouch.xcodeproj -scheme TCTouchUITests -destination 'id=$UDID' -derivedDataPath build -only-testing:TCTouchUITests/TouchTests/testRunner >$D/xcodebuild.log 2>&1 </dev/null &
    for i in \$(seq 1 1800); do [ -f $D/ready ] && exit 0; sleep 0.1; done; echo "runner did not come up:"; tail -20 $D/xcodebuild.log; exit 1" && echo "runner started on $UDID" \
    
}

case $1 in
  start) start;;
  stop) rssh "[ -f $D/ready ] && { printf 'quit\n' > $D/cmd; sleep 1; }; pkill -f 'xcodebuild.*TCTouchUITests' || true; rm -f $D/ready"; echo stopped;;
  status) running && echo running || echo stopped;;
  *) running >/dev/null 2>&1 || start; send "$*" 60;;
esac
