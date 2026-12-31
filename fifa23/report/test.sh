#!/bin/bash
# Builds and runs the report's test on this Mac.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$(mktemp -d)
xcrun swiftc -swift-version 5 -O "$here/ReportBody.swift" "$here/main.swift" -o "$out/report"
"$out/report"
