#!/bin/bash
# Builds the universal app and its DMG:  ./build.sh [out.dmg]   (about 3 minutes on 4 cores; ./check.sh takes 10 seconds and only looks for mistakes)
set -euo pipefail
. "$(dirname "$0")/env.sh"; OUT=${1:-$SRC/build/NotchIsland.dmg}; mkdir -p "$(dirname "$OUT")"; cd $L
[ -f $M/res/.ready ] || { echo "Run ./setup.sh first."; exit 1; }
echo "▸ Compiling for Apple silicon and Intel…"; ./compile.sh arm64 & a=$!; ./compile.sh x86_64 & b=$!; wait $a; wait $b
for x in arm64 x86_64; do ./framework.sh $x >/dev/null; [ -e $M/obj/$x/webp/webp_enc.o ] || ./webp.sh $x >/dev/null; rm -f $M/bin/NotchIsland.$x; ./link.sh $x | { grep -E 'error' || true; }; [ -s $M/bin/NotchIsland.$x ]; python3 -I ./imports.py $x $M/bin/NotchIsland.$x | grep '^macOS' | sed "s/^/  $x · /;s/; not checked.*//"; done
./package.sh "$OUT" x86_64 arm64; python3 -I ./sigcheck.py $M/pkg/stage/NotchIsland.app | tail -1; echo "✓ $OUT"
