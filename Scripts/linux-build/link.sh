#!/bin/bash
# Links the app for one arch.
. "$(dirname "$0")/env.sh"; A=${1:-arm64}; [ $A = arm64 ] && RT=$B/compiler-rt/lib/darwin/libclang_rt.osx.a || RT=$M/rt/$A/os_version_check.o; mkdir -p $M/bin
$LD -arch $A -platform_version macos $MIN $SDKV -syslibroot $SDK -o $M/bin/NotchIsland.$A \
  $M/obj/$A/app/*.o $M/obj/$A/SkyLightWindow.o $M/obj/$A/webp/*.o \
  -L$M/lib/$A -L$SDK/usr/lib/swift -L$SDK/usr/lib -F$SDK/System/Library/Frameworks \
  -lSystem -lobjc $RT \
  -rpath /usr/lib/swift -dead_strip -dead_strip_dylibs -headerpad_max_install_names -objc_relative_method_lists "${@:2}" 2>&1 | head -${LINES_MAX:-40}
ls -l $M/bin/NotchIsland.$A 2>/dev/null | awk '{print $5}'
