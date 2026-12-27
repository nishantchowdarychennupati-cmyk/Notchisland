#!/bin/bash
# Type-checks the app: every file, four processes. Usage: check.sh [arch]
. "$(dirname "$0")/env.sh"; A=${1:-arm64}
mapfile -t F < <(find $SRC/Sources/NotchIsland -name '*.swift' | sort)
# (Spread big and small files evenly.)
mapfile -t S < <(ls -S "${F[@]}")
N=4; for ((k=0;k<N;k++)); do ( args=(); for i in "${!S[@]}"; do if ((i%N==k)); then args+=(-primary-file "${S[$i]}"); else args+=("${S[$i]}"); fi; done
  $TC/swift-frontend -frontend -typecheck "${args[@]}" $(common $A) -module-name NotchIsland -parse-as-library >$M/check.$A.$k 2>&1; echo $? >$M/check.$A.$k.rc ) & done; wait
cat $M/check.$A.[0-3] | grep -E '^/.*(error|warning):' | sed "s|$SRC/Sources/NotchIsland/||" | sort -u > $M/check.$A.txt
echo "errors: $(grep -c 'error:' $M/check.$A.txt)  warnings: $(grep -c 'warning:' $M/check.$A.txt)  exit: $(cat $M/check.$A.[0-3].rc | tr '\n' ' ')"
