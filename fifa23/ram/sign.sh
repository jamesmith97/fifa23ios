#!/bin/bash
# sign.sh <ipa>: an ad-hoc signature that asks for the increased memory limit. The signing tools on the phone (ESign, AltStore...) sign the app again and keep only what the app itself
# asks for: an unsigned app asks for nothing and got 3.0 GB where the PES 2018 app, under the same certificate, got 4 GB
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); ipa=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
unzip -q "$ipa" -d "$tmp"; apps=("$tmp"/Payload/*.app); app=${apps[0]}
for lib in "$app"/Frameworks/*; do [ ! -e "$lib" ] || codesign --force --sign - "$lib"; done
codesign --force --sign - --entitlements "$here/entitlements.plist" "$app"
codesign --verify --strict "$app"
codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q com.apple.developer.kernel.increased-memory-limit
rm "$ipa"; (cd "$tmp" && zip -qry "$ipa" Payload)
echo "signed with the increased memory limit: $(basename "$ipa")"
