#!/bin/bash
# Optimised whole-module build of the app for one arch: one object per file, LLVM on four threads.
. "$(dirname "$0")/env.sh"; A=${1:-arm64}; O=$M/obj/$A/app; rm -rf $O; mkdir -p $O
mapfile -t F < <(find $SRC/Sources/NotchIsland -name '*.swift' | sort)
OUT=(); for f in "${F[@]}"; do OUT+=(-o "$O/$(basename "$f" .swift).o"); done
[ "$(printf '%s\n' "${OUT[@]}" | grep -v '^-o' | sort | uniq -d | wc -l)" = 0 ] || { echo "two files share a name"; exit 1; }
$TC/swift-frontend -frontend -c -O -whole-module-optimization -num-threads 4 $(common $A) -module-name NotchIsland -parse-as-library \
  -enforce-exclusivity=checked -file-prefix-map $SRC=/NotchIsland "${F[@]}" "${OUT[@]}" > $M/compile.$A.log 2>&1
r=$?; echo "$A: exit $r · $(ls $O/*.o 2>/dev/null | wc -l) objects of ${#F[@]} · errors $(grep -c 'error:' $M/compile.$A.log)"
exit $r
