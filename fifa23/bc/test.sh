#!/bin/bash
# Tests the BC texture converter: on the CPU anywhere, and on the GPU too when run on a Mac. Usage: test.sh <work folder>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); w=$1; mkdir -p "$w/io"
get() { [ -d "$w/$1" ] || { git init -q "$w/$1"; git -C "$w/$1" fetch -q --depth 1 "$2" "$3"; git -C "$w/$1" checkout -q FETCH_HEAD; }; }
get bcdec https://github.com/iOrange/bcdec 80859ed3b7afb1c527a2a99d70c61457bea72d0c
get astcenc https://github.com/ARM-software/astc-encoder 15adc31bc45120cd630e3d937d6277912c0af757
c++ -std=c++20 -O2 -w -DASTCENC_SSE=0 -DASTCENC_AVX=0 -DASTCENC_POPCNT=0 -DASTCENC_F16C=0 -DASTCENC_NEON=0 -DASTCENC_SVE=0 -I"$here" -I"$w/bcdec" -I"$w/astcenc/Source" "$here/bcx_test.cpp" $(ls "$w"/astcenc/Source/astcenc_*.cpp | grep -v astcenccli) -lpthread -o "$w/bcx_test"
# Random bits are far harder than any picture, so the least quality asked of them is low
kinds="1 - 21 2 - 50 3 - 27 4 - 30 5 - 35 6 - 35 7 - 35 8 - 35 9 - 24.5 10 - 90 11 - 60"
BCX_SAVE="$w/io" "$w/bcx_test" $kinds
[ "$(uname)" = Darwin ] || exit 0
python3 "$here/embed.py" "$w/bcx_msl.inc" "$here"/bcx_tables.h "$here"/bcx_core.h "$here"/bcx_kernel.metal
clang -fobjc-arc -O1 -I"$here" -I"$w" "$here/bcx_gpu_test.m" "$here/bcx_gpu.m" -framework Foundation -framework Metal -o "$w/bcx_gpu_test"
"$w/bcx_gpu_test" "$w/io"
BCX_GPU="$w/io" "$w/bcx_test" $kinds
