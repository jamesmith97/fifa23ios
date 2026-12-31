#!/bin/bash
# Builds and runs the key's and the update list's test on this Mac.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$(mktemp -d)
xcrun swiftc -swift-version 5 -O "$here/License.swift" "$here/Updates.swift" "$here/main.swift" -o "$out/access"
"$out/access" "$here/../../store/updates.json"
