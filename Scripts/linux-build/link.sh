#!/bin/bash
# Links the app for one arch. KIND=trial takes what fast.sh made.
. "$(dirname "$0")/env.sh"; A=${1:-arm64}; [ $A = arm64 ] && RT=$B/compiler-rt/lib/darwin/libclang_rt.osx.a || RT=$M/rt/$A/os_version_check.o; mkdir -p $M/bin
K=${KIND:-app}; OUT=$M/bin/NotchIsland.$A$([ $K = app ] || echo .$K); rm -f $OUT; [ -d $M/obj/$A/$K ] || { echo "nothing to link: $M/obj/$A/$K"; exit 1; }
$LD -arch $A -platform_version macos $MIN $SDKV -syslibroot $SDK -o $OUT \
  $M/obj/$A/$K/*.o $M/obj/$A/SkyLightWindow.o $M/obj/$A/webp/*.o \
  -L$M/lib/$A -L$SDK/usr/lib/swift -L$SDK/usr/lib -F$SDK/System/Library/Frameworks \
  -lSystem -lobjc $RT \
  -rpath /usr/lib/swift -dead_strip -dead_strip_dylibs -headerpad_max_install_names -objc_relative_method_lists "${@:2}" > $M/link.$A.$K.log 2>&1; r=$?; grep -v "^$" $M/link.$A.$K.log | head -${LINES_MAX:-40}
[ $r = 0 ] && [ -s $OUT ] || { echo "linking failed"; rm -f $OUT; exit 1; }
ls -l $OUT | awk '{print $5}'
