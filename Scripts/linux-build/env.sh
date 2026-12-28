# Shared settings. Everything big lives outside the repository, in $NOTCH_BUILD (about 10 GB).
L=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); SRC=${SRC:-$(cd "$L/../.." && pwd)}
B=${NOTCH_BUILD:-$HOME/notch-build}; export NOTCH_BUILD=$B; M=$B/mac
SDK=$B/sdk26/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk; SDKV=26.5; MIN=14.0
TC=$B/sw63/usr/bin                       # Swift 6.3.3 for Linux: it can also make code for the Mac
# LLVM's linker for Mac files. Swift's own copy refuses macOS; the one that comes with Rust doesn't.
LD=${LD64:-$(ls "$HOME"/.rustup/toolchains/*/lib/rustlib/*/bin/gcc-ld/ld64.lld /usr/bin/ld64.lld 2>/dev/null | head -1 || true)}
common() { echo "-target $1-apple-macosx$MIN -sdk $SDK -resource-dir $M/res -module-cache-path $M/cache -swift-version 5 -target-sdk-version $SDKV -enable-cross-import-overlays -I $M/mod/$1 -I $SRC/ThirdParty/libwebp/include"; }
