#!/usr/bin/env bash
# Compiles and runs the C tests (audio kernel, effects, window physics, particles, skin).
# Works on macOS, Linux and Windows (with gcc/clang).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
AUDIO=Packages/MixerKit/Sources/RealtimeAudio
MOTION=Packages/MixerKit/Sources/MotionCore
FLAGS="-std=c11 -D_DEFAULT_SOURCE -Wall -Wextra -Werror -O2 ${EXTRA_CFLAGS:-}"
${CC:-cc} $FLAGS -DMX_STUB_COREAUDIO -I tests/dsp -I "$AUDIO" -I "$AUDIO/include" \
    tests/dsp/test_render.c "$AUDIO/render.c" "$AUDIO/effects.c" -lm -o build/test_render
./build/test_render
${CC:-cc} $FLAGS -I "$AUDIO/include" tests/dsp/test_effects.c "$AUDIO/effects.c" "$AUDIO/analysis.c" \
    -lm -lpthread -o build/test_effects
./build/test_effects
if [ -f tests/motion/test_motion.c ]; then
    ${CC:-cc} $FLAGS -I "$MOTION/include" tests/motion/test_motion.c "$MOTION/motion.c" "$MOTION/particles.c" \
        -lm -o build/test_motion
    ./build/test_motion
fi
SKIN=Packages/MixerKit/Sources/SkinKit
${CC:-cc} $FLAGS -I "$SKIN/include" tests/skin/skin_test.c "$SKIN"/*.c -lm -o build/test_skin
./build/test_skin
