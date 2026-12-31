#!/bin/bash
# Usage: test.sh <folder for the pictures>. Runs main.m in a simulator, plugs in a 1080p display and looks at both screens
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$1; id=com.jpcphone.fifa23.tvtest; mkdir -p "$out"; app=$(mktemp -d)/TV.app; mkdir -p "$app"
cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string><key>CFBundleExecutable</key><string>TV</string><key>CFBundleName</key><string>TV</string>
<key>CFBundleShortVersionString</key><string>1</string><key>CFBundleVersion</key><string>1</string><key>CFBundlePackageType</key><string>APPL</string>
<key>MinimumOSVersion</key><string>26.0</string><key>UIDeviceFamily</key><array><integer>1</integer></array><key>UILaunchScreen</key><dict/>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationLandscapeRight</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict><key>UISceneConfigurationName</key><string>Default</string><key>UISceneDelegateClassName</key><string>SceneDelegate</string></dict></array></dict></dict>
</dict></plist>
P
xcodebuild -version
xcrun -sdk iphonesimulator clang -target "$(uname -m)-apple-ios26.0-simulator" -fobjc-arc -w -I"$here/.." -I"$here/../../picture" "$here/main.m" -o "$app/TV" -framework UIKit -framework Metal -framework QuartzCore -framework Foundation -framework CoreGraphics
codesign -s - -f "$app"
runtime=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"]=="iOS"][-1])')
type=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; r=[r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"]=="iOS"][-1]; print([t["identifier"] for t in r["supportedDeviceTypes"] if t["name"].startswith(("iPhone 16","iPhone 17"))][0])')
echo "$type on $runtime"
dev=$(xcrun simctl create tv "$type" "$runtime"); xcrun simctl boot "$dev"; xcrun simctl bootstatus "$dev" > /dev/null
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # a permission question on the runner would hold osascript for good
sim=$(ls -d "$(xcode-select -p)"/Applications/{Simulator,"Device Hub",DeviceHub}.app 2> /dev/null | head -1 || true); [ -n "$sim" ] || ls "$(xcode-select -p)/Applications" "$(xcode-select -p)/../Applications" || true
echo "simulator app: $sim"
[ -z "$sim" ] || open -a "$sim" --args -CurrentDeviceUDID "$dev" || true
sleep 10
xcrun simctl install "$dev" "$app"
SIMCTL_CHILD_TV_BACK=1 xcrun simctl launch --stderr="$out/tv.log" "$dev" $id; sleep 5
xcrun simctl help 2>&1 | grep -iE 'display|io |ui ' || true; xcrun simctl help io 2>&1 | grep -i display | head || true
name=$(basename "$sim" .app)
limit 15 osascript -e "tell application \"System Events\" to tell process \"$name\" to get name of every menu item of menu 1 of every menu bar item of menu bar 1" || true
limit 15 osascript -e "tell application \"System Events\" to tell process \"$name\" to click (first menu item of menu 1 of menu item \"External Displays\" of menu 1 of menu bar item \"I/O\" of menu bar 1 whose name contains \"1080\")" || true
sleep 8
xcrun simctl io "$dev" enumerate | grep -iE 'class|size|Port:|width|height|display' | head -40 || true
xcrun simctl io "$dev" screenshot --display=internal "$out/phone.png" || true
xcrun simctl io "$dev" screenshot --display=external "$out/tv.png" || true
sleep 15; xcrun simctl io "$dev" screenshot --display=internal "$out/phone-back.png" || true
xcrun simctl shutdown "$dev"; sed 's/^.*TV\[/[/' "$out/tv.log" | head -60
grep -q 'the game is on it' "$out/tv.log" && grep -q 'back on the phone' "$out/tv.log"
