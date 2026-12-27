#!/bin/bash
# Builds the SkyLightWindow package module for one arch.
. "$(dirname "$0")/env.sh"; A=$1; mkdir -p $M/mod/$A $M/obj/$A
$TC/swift-frontend -frontend -c -O -whole-module-optimization $(common $A) -module-name SkyLightWindow -parse-as-library -emit-module-path $M/mod/$A/SkyLightWindow.swiftmodule -o $M/obj/$A/SkyLightWindow.o $M/dep/SkyLightWindow-*/Sources/SkyLightWindow/*.swift
