#!/bin/bash
# A build for trying things out, from the source to the disk image: trial.sh <out.dmg> [arch]   (two minutes)
cd "$(dirname "$0")"; export KIND=trial; A=${2:-arm64}
./fast.sh $A && ./link.sh $A && ./package.sh "$1" $A
