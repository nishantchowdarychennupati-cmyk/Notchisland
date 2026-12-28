#!/bin/bash
# The checks that only happen while compiling (exclusive access, escaping closures, missing returns), for the files given.
. "$(dirname "$0")/env.sh"; A=arm64; mapfile -t F < <(find $SRC/Sources/NotchIsland -name '*.swift' | sort); args=(); for f in "${F[@]}"; do p=; for w in "$@"; do [[ $f == *"$w" ]] && p=1; done; [ $p ] && args+=(-primary-file "$f") || args+=("$f"); done
outs=(); for w in "$@"; do outs+=(-o /dev/null); done
$TC/swift-frontend -frontend -emit-sil -Onone "${args[@]}" "${outs[@]}" $(common $A) -module-name NotchIsland -parse-as-library 2>&1 | grep -E '^/.*(error|warning):' | sed "s|$SRC/Sources/NotchIsland/||" | sort -u; echo "sil done"
