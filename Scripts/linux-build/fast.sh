#!/bin/bash
# Optimised build for trying things out: four processes side by side, each with a quarter of the files. (compile.sh makes the one to ship.)
. "$(dirname "$0")/env.sh"; A=${1:-arm64}; O=$M/obj/$A/app; rm -rf $O; mkdir -p $O
mapfile -t F < <(find $SRC/Sources/NotchIsland -name '*.swift' | sort); mapfile -t S < <(ls -S "${F[@]}")
N=4; for ((k=0;k<N;k++)); do ( args=(); out=(); for i in "${!S[@]}"; do if (( (i / N) % 2 ? N - 1 - i % N == k : i % N == k )); then args+=(-primary-file "${S[$i]}"); out+=(-o "$O/$(basename "${S[$i]}" .swift).o"); else args+=("${S[$i]}"); fi; done
  $TC/swift-frontend -frontend -c -O "${args[@]}" "${out[@]}" $(common $A) -module-name NotchIsland -parse-as-library -enforce-exclusivity=checked -file-prefix-map $SRC=/NotchIsland >$M/fast.$A.$k 2>&1 ) & done; wait
echo "$(ls $O/*.o 2>/dev/null | wc -l) objects of ${#F[@]} · errors $(cat $M/fast.$A.[0-3] | grep -c 'error:')"
