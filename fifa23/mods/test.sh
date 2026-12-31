#!/bin/bash
# Builds and runs the mod folder's test on this Mac.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$(mktemp -d)
xcrun swiftc -swift-version 5 -O "$here/Mods.swift" "$here/main.swift" -o "$out/mods"
"$out/mods"
