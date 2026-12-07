#!/bin/sh
# Builds tools/analysis/sections_bench (the app's section finder, offline). Runs in GitHub Actions
# (the private test-songs repository's workflow), never on the Mac. Needs g++ and Qt 6 Core.
# Usage: sections_bench.sh OUT
set -e
R=$(cd "$(dirname "$0")/../.." && pwd)
Q="$R/lib/qm-dsp"
g++ -O2 -std=c++17 -fPIC -DDJMANTRA_SECTIONS_BENCH -o "${1:-sections_bench}" -Dkiss_fft_scalar=double \
  -I"$R/src" -I"$Q" -I"$Q/ext/kissfft" $(pkg-config --cflags Qt6Core) \
  "$R/tools/analysis/sections_bench.cpp" "$R/src/engine/controls/sectiondetector.cpp" \
  "$R/src/analyzer/rbxanalysis.cpp" "$R/src/analyzer/sectionnames.cpp" "$Q/dsp/transforms/FFT.cpp" \
  "$Q/maths/MathUtilities.cpp" -x c "$Q/ext/kissfft/kiss_fft.c" "$Q/ext/kissfft/tools/kiss_fftr.c" -x none \
  $(pkg-config --libs Qt6Core) -lm
