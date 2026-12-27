#!/bin/bash
# Builds MediaRemoteAdapter (the helper perl loads) for one arch.
. "$(dirname "$0")/env.sh"; A=${1:-arm64}; [ $A = arm64 ] && RT=$B/compiler-rt/lib/darwin/libclang_rt.osx.a || RT=$M/rt/$A/os_version_check.o; P=$SRC/ThirdParty/mediaremote-adapter; O=$M/obj/$A/mra; rm -rf $O; mkdir -p $O $M/bin
for f in $P/src/adapter/*.m $P/src/private/*.m $P/src/utility/*.m; do
  $TC/clang -target $A-apple-macosx$MIN -isysroot $SDK -O2 -fobjc-arc -fvisibility=default -I$P/include -I$P/src -c "$f" -o $O/$(basename "$f" .m).o 2>&1 | grep -E 'error' ; done
$LD -dylib -arch $A -platform_version macos $MIN $SDKV -syslibroot $SDK -L$SDK/usr/lib -F$SDK/System/Library/Frameworks -lSystem -lobjc $RT \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter -headerpad_max_install_names -o $M/bin/MediaRemoteAdapter.$A $O/*.o
ls -l $M/bin/MediaRemoteAdapter.$A | awk '{print $5}'
