#!/bin/bash
# Compiles Google's WebP encoder for one arch.
. "$(dirname "$0")/env.sh"; A=${1:-arm64}; W=$SRC/ThirdParty/libwebp; O=$M/obj/$A/webp; rm -rf $O; mkdir -p $O; n=0
for f in $W/src/enc/*.c $W/src/dsp/*.c $W/src/utils/*.c $W/sharpyuv/*.c; do
  $TC/clang -target $A-apple-macosx$MIN -isysroot $SDK -O2 -DNDEBUG -I$W -I$W/src -c "$f" -o $O/$(basename "$f" .c).o 2>>$O/log.txt & n=$((n+1)); ((n%4==0)) && wait; done; wait
grep -E 'error' $O/log.txt | head; echo "$(ls $O/*.o | wc -l) objects"
