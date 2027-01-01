#!/bin/bash
# Builds NotchIsland.app and NotchIsland.dmg into ./build.
#   ./build.sh            build, then launch the app
#   ./build.sh --no-open  build only (used by CI)
set -euo pipefail
cd "$(dirname "$0")"

# With Xcode: a universal app that runs natively on Apple silicon and Intel Macs. Apple's command line tools alone
# (xcode-select --install) build it for this Mac.
ARCHS=()
if xcodebuild -version >/dev/null 2>&1; then ARCHS=(--arch arm64 --arch x86_64); fi
echo "▸ Compiling (release, ${ARCHS[*]:-this Mac only})..."
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/NotchIsland"

APP="build/NotchIsland.app"
echo "▸ Assembling ${APP}..."
rm -rf build
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "$BIN" "${APP}/Contents/MacOS/NotchIsland"
lipo -info "${APP}/Contents/MacOS/NotchIsland"
# Some versions of Xcode mark the app as made with the oldest macOS it runs on instead of the one it was made with.
# macOS then gives it the looks and the behaviour of that time, without Liquid Glass. (Seen in 10.3.)
SDK="$(xcrun --sdk macosx --show-sdk-version)"
if ! xcrun vtool -show-build "${APP}/Contents/MacOS/NotchIsland" | grep -q "sdk ${SDK}"; then
  xcrun vtool -set-build-version macos 14.0 "$SDK" -replace -output "${APP}/Contents/MacOS/NotchIsland" "${APP}/Contents/MacOS/NotchIsland"
fi
cp Info.plist "${APP}/Contents/Info.plist"
# The icon: for macOS 14 and 15 a picture, for later ones its layers (Scripts/icon says how both are made).
cp Resources/AppIcon.icns Resources/Assets.car "${APP}/Contents/Resources/"
cp ThirdParty/LICENSES.md "${APP}/Contents/Resources/Licences.txt"
cp -R BrowserExtension "${APP}/Contents/Resources/BrowserExtension"
# The rooms the record plays in (rendered for NotchIsland).
cp -R Resources/Scenes "${APP}/Contents/Resources/Scenes"

# System-wide Now Playing helper (ungive/mediaremote-adapter, BSD-3-Clause). Without it only Music, Spotify and the
# browser extension could be read and controlled, so a build without it isn't worth having.
echo "▸ Building MediaRemoteAdapter.framework..."
MRA=ThirdParty/mediaremote-adapter
FW="${APP}/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$FW/Versions/A/Resources" "$FW/Versions/A/Headers"
clang -dynamiclib -O2 -fobjc-arc -fvisibility=default -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -I "$MRA/include" -I "$MRA/src" "$MRA"/src/adapter/*.m "$MRA"/src/private/*.m "$MRA"/src/utility/*.m \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter -o "$FW/Versions/A/MediaRemoteAdapter"
cp "$MRA/include/MediaRemoteAdapter.h" "$FW/Versions/A/Headers/"
cat > "$FW/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
  <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
  <key>CFBundleName</key><string>MediaRemoteAdapter</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>0.1.0</string>
</dict></plist>
PLIST
ln -s A "$FW/Versions/Current"
for part in MediaRemoteAdapter Resources Headers; do ln -s "Versions/Current/$part" "$FW/$part"; done
cp "$MRA/bin/mediaremote-adapter.pl" "${APP}/Contents/Resources/"
cp "$MRA/LICENSE" "${APP}/Contents/Resources/mediaremote-adapter-LICENSE.txt"
# Set NOTCH_SIGN_ID to a code signing certificate in your keychain and macOS keeps what you've allowed from one
# version to the next. Without one, every build is a new app to macOS and asks again.
codesign --force --deep --sign "${NOTCH_SIGN_ID:--}" "${APP}"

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
