# Sets a fresh test Mac up: the app, the helpers, and every permission given beforehand.
set +e; mkdir -p shots; hdiutil attach -nobrowse ci/Trial.dmg | tail -1; cp -R /Volumes/NotchIsland/NotchIsland.app /Applications/
for t in mouse ui frames press beat menubar pulse widths; do [ -e ci/$t.swift ] && (swiftc -O ci/$t.swift -o $t 2>&1 | grep error:) & done; [ -e ci/dummy.m ] && clang -fobjc-arc -framework AppKit -o dummy ci/dummy.m & [ -e ci/retina.m ] && clang -fobjc-arc -framework AppKit -o retina ci/retina.m 2>&1 | grep error: ; wait
U="$HOME/Library/Application Support/com.apple.TCC/TCC.db"; G="/Library/Application Support/com.apple.TCC/TCC.db"
allow() { sudo sqlite3 "$1" "INSERT OR REPLACE INTO access(service,client,client_type,auth_value,auth_reason,auth_version,csreq,flags) VALUES('$2','$3',$4,2,3,1,NULL,0)"; }
may() { sudo sqlite3 "$U" "INSERT OR REPLACE INTO access(service,client,client_type,auth_value,auth_reason,auth_version,csreq,indirect_object_identifier_type,indirect_object_identifier,flags) VALUES('kTCCServiceAppleEvents','$1',$2,2,3,1,NULL,0,'$3',0)"; }
for s in SystemPolicyDesktopFolder BluetoothAlways Calendar Reminders Microphone SpeechRecognition Camera AddressBook AudioCapture; do allow "$U" kTCCService$s local.notchisland.app 0; done
for s in Accessibility ScreenCapture PostEvent ListenEvent; do allow "$G" kTCCService$s local.notchisland.app 0; done
for c in /bin/bash /usr/bin/osascript $(sudo sqlite3 "$U" "SELECT DISTINCT client FROM access WHERE client LIKE '/%'"); do for t in com.apple.Music com.apple.finder com.apple.systemevents com.apple.Notes com.apple.TextEdit; do may "$c" 1 $t; done; done
for t in com.apple.Music com.apple.systemevents com.apple.Notes com.apple.finder; do may local.notchisland.app 0 $t; done
sudo killall tccd 2>/dev/null
# (Now and then macOS refuses every script after that, the test's own ones too, without asking. Then: whose files they are, and once more.
# Not on macOS 27, where nobody may write there anyway.)
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 27 ]; then
  for i in 1 2 3 4; do
    r=$(perl -e 'alarm 20; exec @ARGV' osascript -e 'tell application "System Events" to get name of first process' 2>&1); echo "may the test steer other apps? $r"
    case "$r" in *1743*) ls -la "${U%/*}"; sudo chown "$(id -u):$(id -g)" "${U%/*}"/*; killall tccd; sudo killall tccd; sleep 2;; *) break;; esac
  done
fi
for k in reduceMotion reduceTransparency; do echo "$k was $(defaults read com.apple.universalaccess $k 2>&1 | tail -1)"; sudo defaults write /Users/runner/Library/Preferences/com.apple.universalaccess $k -bool false 2>&1 | tail -1; defaults write com.apple.universalaccess $k -bool false 2>&1 | tail -1; done
sudo chown runner /Users/runner/Library/Preferences/com.apple.universalaccess.plist 2>/dev/null; killall cfprefsd universalaccessd 2>/dev/null; sleep 1.5
for k in reduceMotion reduceTransparency; do echo "$k is $(defaults read com.apple.universalaccess $k 2>&1 | tail -1)"; done
ls -la mouse ui press 2>/dev/null | awk '{print $5,$9}'
