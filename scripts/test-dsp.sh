#!/usr/bin/env bash
# Compiles and runs the real-time kernel tests. Works on macOS, Linux and Windows (with gcc/clang).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
SRC=Packages/MixerKit/Sources/RealtimeAudio
${CC:-cc} -std=c11 -Wall -Wextra -Werror -O2 -DMX_STUB_COREAUDIO \
    -I tests/dsp -I "$SRC" tests/dsp/test_render.c "$SRC/render.c" -lm -o build/test_render
./build/test_render
