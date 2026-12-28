#!/bin/bash
# Expressions that take the compiler long: older versions of Xcode give up on them. slow.sh [milliseconds]
. "$(dirname "$0")/env.sh"; A=arm64; mapfile -t F < <(find $SRC/Sources/NotchIsland -name '*.swift' | sort); mapfile -t S < <(ls -S "${F[@]}")
N=4; for ((k=0;k<N;k++)); do ( args=(); for i in "${!S[@]}"; do if ((i%N==k)); then args+=(-primary-file "${S[$i]}"); else args+=("${S[$i]}"); fi; done
  $TC/swift-frontend -frontend -typecheck "${args[@]}" $(common $A) -module-name NotchIsland -parse-as-library -warn-long-expression-type-checking=${1:-120} >$M/slow.$k 2>&1 ) & done; wait
cat $M/slow.[0-3] | grep -E 'expression took' | sed "s|$SRC/Sources/NotchIsland/||; s/warning: expression took \([0-9]*\)ms.*/\1/" | sort -t' ' -k2 -rn | uniq
