#!/usr/bin/env bash
# Build TokChat for the iOS Simulator (arm64) on the Mac mini and assemble ~/tokchat-ci/out/TokChat.app.
#   ./mac-sim-build.sh [--no-sync] [--release]
# SwiftPM library products don't link into an app under xcodebuild (it only emits TokChat.o, which holds the
# SwiftUI @main's _main), so this script links the executable itself. Same approach as YTP's mac-sim-build.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MAC="${MAC_HOST:-mac}"
SYNC=1; CONFIG=Debug
for a in "$@"; do case $a in --no-sync) SYNC=0;; --release) CONFIG=Release;; esac; done
[[ $SYNC == 1 ]] && "$HERE/mac-sync.sh"
ssh "$MAC" CONFIG=$CONFIG bash -s <<'REMOTE'
set -euo pipefail
cd ~/tokchat-ci/app
DD=~/tokchat-ci/dd
xcodebuild -scheme TokChat -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" \
  -configuration "$CONFIG" ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CLANG_ENABLE_CODE_COVERAGE=NO build 2>&1 \
  | grep -E 'error:|warning:.*TokChat/|BUILD (SUCCEEDED|FAILED)' || true
P="$DD/Build/Products/$CONFIG-iphonesimulator"
[[ -f "$P/TokChat.o" ]] || { echo "build failed: no $P/TokChat.o"; exit 1; }
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
OUT=~/tokchat-ci/out; APP="$OUT/TokChat.app"
rm -rf "$OUT"; mkdir -p "$APP" "$OUT/obj"
for t in TokChat TokChatCore; do
  lipo "$P/$t.o" -thin arm64 -output "$OUT/obj/$t.o" 2>/dev/null || cp "$P/$t.o" "$OUT/obj/$t.o"
done
xcrun swiftc -target arm64-apple-ios17.0-simulator -sdk "$SDK" "$OUT"/obj/*.o -o "$APP/TokChat" \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks -profile-generate
cp Info.plist "$APP/Info.plist"
PB=/usr/libexec/PlistBuddy
setk() { $PB -c "Set :$1 $2" "$APP/Info.plist" 2>/dev/null || $PB -c "Add :$1 ${3:-string} $2" "$APP/Info.plist"; }
setk CFBundleExecutable TokChat; setk CFBundleIdentifier com.tokchat.app; setk CFBundleName TokChat
setk CFBundlePackageType APPL; setk CFBundleVersion 1; setk MinimumOSVersion 17.0
setk CFBundleIconFile AppIcon.png
$PB -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string iPhoneSimulator" "$APP/Info.plist" 2>/dev/null || true
$PB -c "Add :UIDeviceFamily array" -c "Add :UIDeviceFamily:0 integer 1" -c "Add :UIDeviceFamily:1 integer 2" "$APP/Info.plist" 2>/dev/null || true
cp Resources/AppIcon.png "$APP/AppIcon.png"
find "$P" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/" \;
plutil -lint "$APP/Info.plist" >/dev/null
codesign --force -s - "$APP" 2>&1
echo "built $APP"
REMOTE
