#!/bin/bash
# Builds the launcher and the touch buttons alone for the iOS simulator and takes a picture of each screen on an iPad and an iPhone.
# Usage: preview.sh <patched touchline23 checkout> <folder for the pictures> [pad|phone]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); src=$1; out=$2; id=com.jpcphone.fifa23.preview
mkdir -p "$out"; app=$(mktemp -d)/Preview.app; mkdir -p "$app/dm"
make -s -C "$src/dm/host" game_profile GAME=01001C8016B4E000
python3 "$here/launcher_json.py" "$src/dm/games/settings.tsv" > "$app/dm/launcher.json"
cp "$src/dm/ios/Sources"/fifa23-*.webp "$app/"
cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string><key>CFBundleExecutable</key><string>Preview</string>
<key>CFBundleName</key><string>FIFA 23</string><key>CFBundleDisplayName</key><string>FIFA 23</string>
<key>CFBundleShortVersionString</key><string>1.0.3</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string><key>MinimumOSVersion</key><string>26.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array><key>UILaunchScreen</key><dict/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>UIRequiresFullScreen</key><true/><key>UIStatusBarHidden</key><true/>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationLandscapeRight</string></array>
</dict></plist>
P
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path); target=$(uname -m)-apple-ios26.0-simulator; obj=$(mktemp -d)
inc=$(find "$src/dm" -name game_profile.h -exec dirname {} \; | head -1)
for f in "$src"/dm/ios/Sources/{DmGamepad,Chat}.m "$here/main.m"; do
  xcrun clang -target $target -isysroot "$sdk" -fobjc-arc -w -I"$src/dm/host" -I"$inc" -I"$src/dm/ios/Sources" -I"$src/dm/gfx/nvn" -c "$f" -o "$obj/$(basename "$f" .m).o"
done
xcrun swiftc -target $target -sdk "$sdk" -swift-version 5 -parse-as-library -suppress-warnings -o "$app/Preview" \
  "$src"/dm/apple/{AboutTouchline,LauncherSettings,ResourceDiscovery}.swift "$src/gui/Sources/PackagingModel/Localization.swift" \
  "$src"/dm/ios/Sources/{BundledResources,Mods,License,Updates,Report,ReportBody,Translate,Launcher}.swift "$obj"/*.o -framework UIKit -framework GameController -framework CoreMotion
codesign -s - -f "$app"

# A made-up chat, so that no player's words are in the pictures
python3 "$here/chat_server.py" 8123 & server=$!; trap 'kill $server 2> /dev/null || true' EXIT
export SIMCTL_CHILD_PREVIEW_CHAT_SERVER=http://127.0.0.1:8123

shot() {   # device, name, then the app's settings
  local dev=$1 name=$2; shift 2
  xcrun simctl terminate "$dev" $id 2> /dev/null || true
  env "$@" xcrun simctl launch --stderr="$out/$name.log" "$dev" $id > /dev/null
  sleep "${wait:-8}"
  xcrun simctl io "$dev" screenshot "$out/$name.png" > /dev/null 2>&1
}
runtime=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"]=="iOS"][-1])')
for kind in ${3:-pad phone}; do
  type=$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
names = {"pad": ("iPad Air 11-inch", "iPad Pro 11-inch"), "phone": ("iPhone 16 Plus", "iPhone 15 Pro Max", "iPhone 17 Pro Max")}[sys.argv[1]]
types = json.load(sys.stdin)["devicetypes"]
print(next(t["identifier"] for n in names for t in reversed(types) if t["name"].startswith(n)))' $kind)
  echo "$kind: $type on $runtime"
  dev=$(xcrun simctl create "fifa-$kind" "$type" "$runtime")
  xcrun simctl boot "$dev"; xcrun simctl bootstatus "$dev" > /dev/null
  xcrun simctl install "$dev" "$app"
  wait=25 shot "$dev" $kind-play SIMCTL_CHILD_DM_LAUNCHER_PAGE=play
  shot "$dev" $kind-set SIMCTL_CHILD_DM_LAUNCHER_PAGE=set
  wait=20 shot "$dev" $kind-files SIMCTL_CHILD_DM_LAUNCHER_PAGE=files SIMCTL_CHILD_PREVIEW_MISSING=1 SIMCTL_CHILD_DM_TITLE_ID=01001C8016B4E000
  # two mods put where the app keeps them
  mods=$(xcrun simctl get_app_container "$dev" $id data)/Documents/mods
  mkdir -p "$mods/ภาษาไทย/data/loc" "$mods/ชุดแข่งใหม่"; head -c 3000000 /dev/zero > "$mods/ภาษาไทย/data/loc/locale.big"; head -c 9000000 /dev/zero | tee "$mods/ชุดแข่งใหม่/data1.big" > "$mods/ชุดแข่งใหม่/data1.bh"
  shot "$dev" $kind-mods SIMCTL_CHILD_DM_LAUNCHER_PAGE=mods
  shot "$dev" $kind-donate SIMCTL_CHILD_DM_LAUNCHER_PAGE=donate
  shot "$dev" $kind-about SIMCTL_CHILD_DM_LAUNCHER_PAGE=about
  shot "$dev" $kind-memory SIMCTL_CHILD_DM_LAUNCHER_PAGE=memory
  shot "$dev" $kind-key SIMCTL_CHILD_DM_LAUNCHER_PAGE=key
  wait=18 shot "$dev" $kind-typing SIMCTL_CHILD_DM_LAUNCHER_PAGE=key SIMCTL_CHILD_PREVIEW_TYPING=1
  shot "$dev" $kind-disk SIMCTL_CHILD_DM_LAUNCHER_PAGE=play SIMCTL_CHILD_PREVIEW_DISK=1.4
  shot "$dev" $kind-update SIMCTL_CHILD_DM_LAUNCHER_PAGE=update
  shot "$dev" $kind-buttons SIMCTL_CHILD_PREVIEW_PAD=1
  shot "$dev" $kind-gear SIMCTL_CHILD_PREVIEW_PAD=1 SIMCTL_CHILD_PREVIEW_GEAR=1
  shot "$dev" $kind-report SIMCTL_CHILD_PREVIEW_PAD=1 SIMCTL_CHILD_PREVIEW_REPORT=1
  shot "$dev" $kind-chat SIMCTL_CHILD_DM_LAUNCHER_PAGE=play SIMCTL_CHILD_PREVIEW_CHAT=1
  wait=24 shot "$dev" $kind-chat-game SIMCTL_CHILD_PREVIEW_PAD=1 SIMCTL_CHILD_PREVIEW_CHAT=1
  wait=28 shot "$dev" $kind-chat-translate SIMCTL_CHILD_PREVIEW_PAD=1 SIMCTL_CHILD_PREVIEW_CHAT=1 SIMCTL_CHILD_PREVIEW_TRANSLATE=1
  shot "$dev" $kind-moved SIMCTL_CHILD_PREVIEW_PAD=1 SIMCTL_CHILD_PREVIEW_EDIT=1
  shot "$dev" $kind-edit SIMCTL_CHILD_PREVIEW_PAD=1 SIMCTL_CHILD_PREVIEW_EDIT=1 SIMCTL_CHILD_PREVIEW_STAY=1
  xcrun simctl shutdown "$dev"
done
ls "$out"
grep -h "PASS:\|FAIL:" "$out"/*.log || true
! grep -q "FAIL:" "$out"/*.log
