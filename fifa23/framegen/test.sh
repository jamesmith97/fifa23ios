#!/bin/bash
# Tests the made pictures: on the CPU anywhere, and on the GPU too when run on a Mac. Usage: test.sh <work folder>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; kind=(); [ "$(uname)" = Darwin ] && kind=(-x objective-c++ -fobjc-arc -framework Foundation -framework Metal -framework CoreGraphics)
clang++ -std=c++20 -O2 -Wno-unknown-attributes "${kind[@]+"${kind[@]}"}" "$here/test.cpp" -o "$1/framegen_test" $([ "$(uname)" = Darwin ] || echo -lpthread)
"$1/framegen_test" "$here/framegen.metal"
