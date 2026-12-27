#!/bin/bash
# Builds NotchIsland.app and NotchIsland.dmg into ./build.
#   ./build.sh            build, then launch the app
#   ./build.sh --no-open  build only (used by CI)
set -euo pipefail
cd "$(dirname "$0")"

# Universal app: runs natively on Apple silicon and Intel Macs.
echo "▸ Compiling (release, Apple silicon + Intel)..."
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/NotchIsland"

APP="build/NotchIsland.app"
echo "▸ Assembling ${APP}..."
rm -rf build
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "$BIN" "${APP}/Contents/MacOS/NotchIsland"
lipo -info "${APP}/Contents/MacOS/NotchIsland"
cp Info.plist "${APP}/Contents/Info.plist"
cp Resources/AppIcon.icns "${APP}/Contents/Resources/AppIcon.icns"
cp -R BrowserExtension "${APP}/Contents/Resources/BrowserExtension"
# The rooms the record plays in (rendered for NotchIsland).
cp -R Resources/Scenes "${APP}/Contents/Resources/Scenes"

# System-wide Now Playing helper (ungive/mediaremote-adapter, BSD-3-Clause).
# Optional: if it can't be built the app falls back to Music/Spotify/browser only.
if command -v cmake >/dev/null 2>&1; then
  echo "▸ Building MediaRemoteAdapter.framework..."
  MRA_BUILD="$(mktemp -d)"
  if cmake -S ThirdParty/mediaremote-adapter -B "$MRA_BUILD" -DCMAKE_BUILD_TYPE=Release >/dev/null \
     && cmake --build "$MRA_BUILD" --target MediaRemoteAdapter --config Release >/dev/null; then
    mkdir -p "${APP}/Contents/Frameworks"
    cp -R "$MRA_BUILD/MediaRemoteAdapter.framework" "${APP}/Contents/Frameworks/"
    cp ThirdParty/mediaremote-adapter/bin/mediaremote-adapter.pl "${APP}/Contents/Resources/"
    cp ThirdParty/mediaremote-adapter/LICENSE "${APP}/Contents/Resources/mediaremote-adapter-LICENSE.txt"
  else
    echo "⚠︎ MediaRemoteAdapter build failed; continuing without system-wide Now Playing."
  fi
  rm -rf "$MRA_BUILD"
else
  echo "⚠︎ cmake not found; skipping system-wide Now Playing helper."
fi
codesign --force --deep --sign - "${APP}"

echo "▸ Creating build/NotchIsland.dmg..."
STAGE="$(mktemp -d)"
cp -R "${APP}" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "NotchIsland" -srcfolder "$STAGE" -ov -format UDZO build/NotchIsland.dmg >/dev/null
rm -rf "$STAGE"

echo "✓ Built ${APP} and build/NotchIsland.dmg"
if [[ "${1:-}" != "--no-open" ]]; then
  pkill -x NotchIsland 2>/dev/null || true
  open "${APP}"
fi
