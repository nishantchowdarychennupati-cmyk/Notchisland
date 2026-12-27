#!/bin/bash
# Gets everything needed to build NotchIsland for the Mac on a Linux PC (x86_64, Ubuntu or Debian): no Mac, no Xcode, no
# GitHub Actions. About 10 GB in $NOTCH_BUILD (default ~/notch-build) and 5 to 10 minutes. Safe to run again: it carries on.
#
# Every download is checked against its published hash. Note that Apple's licence only allows its SDK to be used on
# Apple computers; whether that suits you is for you to decide.
set -euo pipefail
. "$(dirname "$0")/env.sh"; mkdir -p $M/{bin,dep,obj,mod,lib/arm64,lib/x86_64,rt/x86_64} $B/tools; cd $B
say() { echo "▸ $*"; }
need=(); for c in zstd:zstd xz:xz-utils mkfs.hfsplus:hfsprogs cmake:cmake g++:g++ make:make curl:curl python3:python3 7z:p7zip-full; do command -v ${c%%:*} >/dev/null || need+=(${c##*:}); done
[ -f /usr/include/bzlib.h ] || need+=(libbz2-dev); [ -f /usr/include/zlib.h ] || need+=(zlib1g-dev)
if [ ${#need[@]} -gt 0 ]; then say "installing ${need[*]}"; S=; [ $(id -u) = 0 ] || S=sudo; $S apt-get update -q >/dev/null; DEBIAN_FRONTEND=noninteractive $S apt-get install -y -q "${need[@]}" >/dev/null; fi
[ -n "$LD" ] || { echo "No linker for the Mac found. Install Rust (https://rustup.rs) for its ld64.lld, or set LD64=/path/to/ld64.lld (LLVM 19 or newer)."; exit 1; }

get() { [ -e "$2" ] || { say "$3"; python3 -I $L/nixget.py $1 "$2.part" >/dev/null; mv "$2.part" "$2"; }; }      # from cache.nixos.org
mkdir -p /nix/store 2>/dev/null || { sudo mkdir -p /nix/store; sudo chown $(id -u) /nix /nix/store; }
jobs=()
( [ -x $TC/swiftc ] || { say "Swift 6.3.3 for Linux"; python3 -I $L/swiftlayer.py 6.3.3-noble sw63.tgz; mkdir -p sw63; tar xzf sw63.tgz -C sw63; rm sw63.tgz; } ) & jobs+=($!)
get 7rr0xvr5rvn2hnzfn057lb584ycf898c $B/sdk26 "macOS 26.5 SDK" & jobs+=($!)
get m1czchc6s75fai595jj56yldmhlag8nv $B/stdlib "Swift 6.3.3's library for Apple silicon" & jobs+=($!)
get bcv79skm4qwgwi97ckmf1pqlqqz0gbj5 $B/compiler-rt "LLVM's runtime helpers" & jobs+=($!)
# To check that nothing newer than macOS 14 is needed (optional: SKIP_CHECK_SDKS=1).
[ -n "${SKIP_CHECK_SDKS:-}" ] || { get 9pnhs1dpzc97m75hp1gvcyvkfx8bfx5p $B/sdk27 "macOS 27.0 SDK, for checking" & jobs+=($!); }
# Header packages the SDK points to by their full names.
for p in 2525f8irl75n5f3i3cmbq0xbjvbynd29-libiconv-115.100.1-dev 274cwwwc25zalhl4gps231534cv48k53-libsbuf-14.1.0-dev h79xx17mfi3rd4gq1v8lghmg4vyvwnww-cups-headers-2.4.21 \
  jminqgr1r8268s9vnzml31mznbv8s5ni-libutil-73 m64ky8yzz591chdnsihmzk1gv5004rv0-ncurses-6.6-dev xvkbrk5chdzwdj00lrb0ma9zzrwkw068-libresolv-96-dev; do get ${p%%-*} /nix/store/$p "headers: ${p#*-}" & jobs+=($!); done
( [ -d swiftsrc/stdlib ] || { say "Swift's sources"; mkdir -p swiftsrc; curl -sSfL --retry 3 https://codeload.github.com/swiftlang/swift/tar.gz/refs/tags/swift-6.3.3-RELEASE | tar xz -C swiftsrc --strip-components=1 --wildcards '*/stdlib/*' '*/Runtimes/*' '*/utils/*' '*/include/swift/Runtime/*'; } ) & jobs+=($!)
( [ -x tools/rc/rcodesign ] || { say "rcodesign"; U=https://github.com/indygreg/apple-platform-rs/releases/download/apple-codesign%2F0.29.0/apple-codesign-0.29.0-x86_64-unknown-linux-musl.tar.gz
  curl -sSfL --retry 3 $U -o rc.tgz; [ "$(curl -sSfL $U.sha256 | cut -c1-64)" = "$(sha256sum rc.tgz | cut -c1-64)" ]; mkdir -p tools/rc; tar xzf rc.tgz -C tools/rc --strip-components=1; rm rc.tgz; } ) & jobs+=($!)
( [ -x tools/dmgb/dmg/dmg ] || { say "tools for disk images"; mkdir -p tools/dmgsrc tools/dmgb; curl -sSfL --retry 3 https://codeload.github.com/mozilla/libdmg-hfsplus/tar.gz/master | tar xz -C tools/dmgsrc --strip-components=1
  # (Without support for encrypted images: it needs an OpenSSL that no longer exists.)
  sed -i -E 's/.*HAVE_CRYPT.*//; s/if *\( *OPENSSL_FOUND *\)/if(FALSE)/I' tools/dmgsrc/dmg/CMakeLists.txt
  cd tools/dmgb; rm -rf ./*; cmake ../dmgsrc -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 >/dev/null 2>&1; make -j2 dmg-bin hfsplus >/dev/null 2>&1; [ -x dmg/dmg ] && [ -x hfs/hfsplus ]; } ) & jobs+=($!)
( [ -d pyds/ds_store ] || python3 -m pip install -q --no-deps --target pyds ds_store==1.3.1 mac_alias==2.2.4 2>/dev/null; [ -d pyds/ds_store ] ) & jobs+=($!)
( ls $M/dep/SkyLightWindow-* >/dev/null 2>&1 || curl -sSfL --retry 3 https://codeload.github.com/Lakr233/SkyLightWindow/tar.gz/a28588bc5222b8daf6c4b46afb462a5d31495685 | tar xz -C $M/dep ) & jobs+=($!)
( [ -f $M/rt/os_version_check.c ] || curl -sSfL --retry 3 -o $M/rt/os_version_check.c https://raw.githubusercontent.com/llvm/llvm-project/llvmorg-21.1.0/compiler-rt/lib/builtins/os_version_check.c ) & jobs+=($!)
for j in "${jobs[@]}"; do wait $j || { echo "A download failed; run this again to carry on."; exit 1; }; done

say "putting the library together"
if [ ! -f $M/res/.ready ]; then
  rm -rf $M/res $M/cache; mkdir -p $M/res/host; for d in shims clang apinotes; do ln -s $B/sw63/usr/lib/swift/$d $M/res/$d; done; ln -s $B/sw63/usr/lib/swift/host/plugins $M/res/host/plugins
  cp -r $B/stdlib/lib/swift/macosx $M/res/macosx; chmod -R u+w $M/res/macosx; cp $B/stdlib/lib/swift/module.modulemap $M/res/; ln -s $B/stdlib/lib/swift/_InternalSwiftStaticMirror $M/res/_InternalSwiftStaticMirror
  cp $B/stdlib/lib/*.tbd $M/lib/arm64/; chmod u+w $M/lib/arm64/*
  # Intel: the package has Apple silicon only. The library's *declarations* are made from Swift's sources, and the others
  # are the same as for Apple silicon but for the name of the chip (and Float16, which Intel Macs don't have).
  python3 $L/x86std.py x86_64
  python3 - $M <<'P'
import os,re,shutil,glob,sys
M=sys.argv[1]; R=M+"/res/macosx"
for d in sorted(os.listdir(R)):
    a=f"{R}/{d}/arm64-apple-macos.swiftinterface"; x=f"{R}/{d}/x86_64-apple-macos"
    if d=="Swift.swiftmodule":
        for e in ("swiftmodule","swiftinterface"): shutil.copy(f"{M}/x86std/Swift.x86_64/x86_64-apple-macos.{e}",f"{R}/{d}/")
    elif os.path.exists(a):
        s=open(a).read().replace("-target arm64-apple-macos","-target x86_64-apple-macos")
        if d=="Synchronization.swiftmodule":
            i=s.index("extension Swift.Float16 : Synchronization.AtomicRepresentable {"); s=s[:s.rfind("@available",0,i)]+s[s.index("\n}\n",i)+3:]
        open(x+".swiftinterface","w").write(s)
for t in glob.glob(M+"/lib/arm64/*.tbd"): open(M+"/lib/x86_64/"+os.path.basename(t),"w").write(open(t).read().replace("arm64-macos","x86_64-macos"))
P
  touch $M/res/.ready; fi
$TC/clang -target x86_64-apple-macosx$MIN -isysroot $SDK -O2 -fvisibility=hidden -c $M/rt/os_version_check.c -o $M/rt/x86_64/os_version_check.o
say "the one package the app uses"; for a in arm64 x86_64; do $L/dep.sh $a & done; wait
echo "✓ Ready. Now: $L/build.sh"
