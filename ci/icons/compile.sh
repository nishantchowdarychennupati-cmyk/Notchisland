#!/bin/bash
# Turns the icon's layers into Assets.car, which macOS 26 and later read (older ones take AppIcon.icns).
# On a Mac with Xcode 26 or later:  Scripts/icon/compile.sh [the .icon] [where to]
set -e
home=$(cd "$(dirname "$0")/../.." && pwd); icon=${1:-$home/Resources/AppIcon.icon}; to=${2:-$home/Resources}; made=$(mktemp -d)
xcrun actool "$icon" --compile "$made" --app-icon AppIcon --include-all-app-icons --enable-on-demand-resources NO \
  --development-region en --target-device mac --platform macosx --minimum-deployment-target 26.0 \
  --output-partial-info-plist "$made/info.plist" --output-format human-readable-text --notices --warnings
cp "$made/Assets.car" "$to/"
