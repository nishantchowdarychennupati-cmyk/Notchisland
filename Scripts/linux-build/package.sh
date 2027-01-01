#!/bin/bash
# package.sh <out.dmg> <archs…>: app bundle + signature + disk image. KIND=trial takes the trial build.
set -euo pipefail
. "$(dirname "$0")/env.sh"; OUT=$1; shift; ARCHS=("$@"); T=$B/tools; E=$([ ${KIND:-app} = app ] || echo .$KIND); W=$M/pkg$E; rm -rf $W; mkdir -p $W/stage; APP=$W/stage/NotchIsland.app
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
fat() { # out in…
  python3 -I $L/fat.py "$@"; }
fat $APP/Contents/MacOS/NotchIsland $(for a in "${ARCHS[@]}"; do echo $M/bin/NotchIsland.$a$E; done); chmod 755 $APP/Contents/MacOS/NotchIsland
cp $SRC/Info.plist $APP/Contents/Info.plist; printf 'APPL????' > $APP/Contents/PkgInfo
cp $SRC/Resources/AppIcon.icns $SRC/Resources/Assets.car $APP/Contents/Resources/; cp $SRC/ThirdParty/LICENSES.md $APP/Contents/Resources/Licences.txt; cp -R $SRC/BrowserExtension $APP/Contents/Resources/; cp -R $SRC/Resources/Scenes $APP/Contents/Resources/
MRA=$SRC/ThirdParty/mediaremote-adapter; FW=$APP/Contents/Frameworks/MediaRemoteAdapter.framework; mkdir -p $FW/Versions/A/Resources $FW/Versions/A/Headers
fat $FW/Versions/A/MediaRemoteAdapter $(for a in "${ARCHS[@]}"; do echo $M/bin/MediaRemoteAdapter.$a; done); chmod 755 $FW/Versions/A/MediaRemoteAdapter
cp $MRA/include/MediaRemoteAdapter.h $FW/Versions/A/Headers/
# The framework's Info.plist, as build.sh writes it.
sed -n "/Resources\/Info.plist\" <<'PLIST'/,/^PLIST$/p" $SRC/build.sh | sed '1d;$d' > $FW/Versions/A/Resources/Info.plist
ln -s A $FW/Versions/Current; for p in MediaRemoteAdapter Resources Headers; do ln -s Versions/Current/$p $FW/$p; done
cp $MRA/bin/mediaremote-adapter.pl $APP/Contents/Resources/; chmod 755 $APP/Contents/Resources/mediaremote-adapter.pl; cp $MRA/LICENSE $APP/Contents/Resources/mediaremote-adapter-LICENSE.txt
find $APP -name '.DS_Store' -delete; find $APP -type f ! -perm -u+x -exec chmod 644 {} +
python3 - "$APP/Contents/Info.plist" "$FW/Versions/A/Resources/Info.plist" <<'P'
import plistlib,sys
for f in sys.argv[1:]: plistlib.load(open(f,"rb"))
P
# With the app's own certificate when it's here (never in the repository): then macOS keeps what the owner has allowed from one
# build to the next. Without it every build is a new app to macOS.
[ -z "${SIGN_ARGS:-}" ] && [ -f $B/sign/NotchIsland-signing.p12 ] && SIGN_ARGS="--p12-file $B/sign/NotchIsland-signing.p12 --p12-password-file $B/sign/password.txt --timestamp-url none"
$T/rc/rcodesign sign ${SIGN_ARGS:-} $APP > $W/sign.log 2>&1 || { tail -5 $W/sign.log; exit 1; }
[ -n "${BEFORE_DMG:-}" ] && $BEFORE_DMG $W/stage
ln -s /Applications $W/stage/Applications; python3 $L/dswindow.py $W/stage/.DS_Store
MB=$(( $(du -sm $W/stage | cut -f1) + 12 )); truncate -s ${MB}M $W/raw.img; mkfs.hfsplus -v NotchIsland $W/raw.img >/dev/null
# (The tool follows links, so they are left out and made one by one.)
cp -a $W/stage $W/flat; find $W/flat -type l -delete; H="$T/dmgb/hfs/hfsplus $W/raw.img"; $H addall $W/flat > $W/hfs.log 2>&1
(cd $W/stage; find . -type l | sort) | while read -r l; do $H symlink "${l#./}" "$(readlink "$W/stage/$l")" >> $W/hfs.log 2>&1; done
(cd $W/stage; find . -type f -perm -u+x) | while read -r f; do $H chmod 755 "${f#./}" >> $W/hfs.log 2>&1; done
fsck.hfsplus -fn $W/raw.img > $W/fsck.log 2>&1 && grep -q 'appears to be OK' $W/fsck.log || { cat $W/fsck.log; exit 1; }
$T/dmgb/dmg/dmg build $W/raw.img $OUT > $W/dmg.log 2>&1; ls -l $OUT | awk '{print $5,$9}'
