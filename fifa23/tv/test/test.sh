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
read -r runtime type < <(xcrun simctl list runtimes -j | python3 -c '
import json, sys
found = [(r["identifier"], t["identifier"]) for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"] == "iOS" for t in r["supportedDeviceTypes"] if t["name"].startswith(("iPhone 16", "iPhone 17"))]
print(*found[-1])')
echo "$type on $runtime"
dev=$(xcrun simctl create tv "$type" "$runtime"); xcrun simctl boot "$dev"; xcrun simctl bootstatus "$dev" > /dev/null
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # a permission question on the runner would hold osascript for good
x=$(xcode-select -p); sim=$(ls -d "$x/Applications/Simulator.app" "$x/../Applications/DeviceHub.app" 2> /dev/null | head -1 || true)   # Xcode 27 has Device Hub in its place
echo "simulator app: $sim"
[ -z "$sim" ] || open -a "$sim" --args -CurrentDeviceUDID "$dev" || true
sleep 10
xcrun simctl install "$dev" "$app"
SIMCTL_CHILD_TV_BACK=1 xcrun simctl launch --stderr="$out/tv.log" "$dev" $id; sleep 5
xcrun simctl help 2>&1 | grep -iE 'display|io |ui ' || true; xcrun simctl help io 2>&1 | grep -i display | head || true
name=$(basename "$sim" .app)
if [ "$name" = DeviceHub ]; then
  limit 20 osascript -e 'tell application "System Events" to get name of every process whose background only is false' || true
  limit 40 osascript -e 'tell application "System Events" to tell (first process whose name contains "Hub")' -e 'set out to name of every window & linefeed' -e 'repeat with b in menu bar items of menu bar 1' -e 'repeat with m in menu items of menu 1 of b' -e 'set out to out & (name of b) & " > " & (name of m)' -e 'if exists menu 1 of m then set out to out & " > " & ((name of every menu item of menu 1 of m) as text)' -e 'set out to out & linefeed' -e 'end repeat' -e 'end repeat' -e 'return out' -e 'end tell' || true
fi
limit 15 osascript -e "tell application \"System Events\" to tell process \"$name\" to get name of every menu item of menu 1 of every menu bar item of menu bar 1" || true
limit 15 osascript -e "tell application \"System Events\" to tell process \"$name\" to click (first menu item of menu 1 of menu item \"External Displays\" of menu 1 of menu bar item \"I/O\" of menu bar 1 whose name contains \"1080\")" || true
look() {   # small pictures of both screens go into the log as text
  sleep "$1"; echo "== $2 $(date +%T)"
  for d in internal external; do
    xcrun simctl io "$dev" screenshot --display=$d "$out/$2-$d.png" > /dev/null 2>&1 || { echo "$2-$d: none"; continue; }
    sips -Z 220 -s format jpeg -s formatOptions 50 "$out/$2-$d.png" --out "$out/$2-$d.jpg" > /dev/null; echo "PICTURE $2-$d $(base64 < "$out/$2-$d.jpg" | tr -d '\n')"
  done
}
look 4 early; look 6 late
xcrun simctl io "$dev" enumerate | grep -iE 'class|size|Port:|width|height|display' | head -40 || true
look 20 after
xcrun simctl shutdown "$dev"; cut -c12-300 "$out/tv.log" | head -60
grep -q 'the game is on it' "$out/tv.log" && grep -q 'back on the phone' "$out/tv.log"
