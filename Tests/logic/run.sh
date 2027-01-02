#!/bin/bash
# Tests the parts of NotchIsland that don't need a screen, on Linux or a Mac. Each folder is one small program: the app's own
# source files, copied fresh from Sources/, with stand-ins for the Apple classes they touch.
#   ./run.sh              all of them, side by side (about half a minute)
#   ./run.sh typing       just one
#   SWIFTC=/path/swiftc   which compiler (Swift 6.1 on Linux was used)
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD; S=$HERE/../../Sources/NotchIsland; SWIFTC=${SWIFTC:-swiftc}; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
plain() { sed -e 's/^import AppKit$/import Foundation/' -e 's/^import ImageIO$/import Foundation/' "$1"; }
net() { printf 'import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\n'; plain "$1"; }
prepare() { # suite folder
  case $1 in
    words)    net $S/Services/LyricsService.swift > $2/LyricsService.swift; cp $S/Model/{QuickTimer,SongTitle,TextTools,PasteOrder,TextPieces}.swift $2/;;
    players)  net $S/Services/MediaController.swift | sed -e 's/\[CFString: Any\]/[String: Any]/' -e 's/ as CFDictionary)/ )/' -e 's/ as CFData,/ ,/' > $2/MediaController.swift; cp $S/Services/PlayerChoice.swift $2/;;
    typing)   cp $S/Model/{VoiceIntent,QuickThinking,SpokenName,TextTools}.swift $S/Services/SpeedTest.swift $2/
              python3 - "$S" "$2/Extract.swift" <<'P'
import sys
S,out=sys.argv[1:]; q=open(S+'/Services/AgentQuestions.swift').read(); t=open(S+'/Views/Tabs/TerminalView.swift').read()
def part(s,a,b): return s[s.index(a):s.index(b)]
open(out,'w').write('import Foundation\nenum Questions {\n'+part(q,'    private static func decision(','    // MARK: Words').replace('private static','static')
    +part(q,'    /// What a tool is about to do, in a title','    // MARK: Terminals')+'}\nenum Letters {\n'+part(t,'    /// How many bytes from the start make up complete letters.','    private var gathered = ""')+'}\n')
P
              ;;
    search)   cp $S/Model/{SearchThinking,QuickThinking}.swift $2/;;
    apps)     cp $S/Model/{HeldKey,MenuKeys,Leftovers,InstallRules,NameLines}.swift $2/;;
    tools)    for f in OneTimeCodes Passphrases SecretText TextSense RenameRules SnippetBook FeedParser Seams Contrast Equaliser HoursLog CloudPlace MeetingNotes ZoomPath; do
                sed 's/^import Foundation$/import Foundation\n#if canImport(FoundationXML)\nimport FoundationXML\n#endif/' $S/Model/$f.swift > $2/$f.swift; done;;
    marks)    for f in Marks PhotoEdits; do sed 's/^import CoreGraphics$//' $S/Convert/$f.swift > $2/$f.swift; done;;
    claude)   for f in AgentMonitor AgentQuestions; do plain $S/Services/$f.swift > $2/$f.swift; done;;
    convert)  for f in Tree TreeYAML TreeTOML DataTable Spreadsheet MiniZip Subtitles Prose ProseMarkdown ProseHTML ProseWord ProseBook ProsePages OfficePage Stretches MP3Encoder MP3Tables; do
                sed 's/^import Foundation$/import Foundation\n#if canImport(FoundationXML)\nimport FoundationXML\n#endif/' $S/Convert/$f.swift > $2/$f.swift; done
              [ "$(uname)" = Darwin ] && cp $S/Convert/Deflate.swift $2/ ;;
    progress) cp $S/Model/{Swelling,PointerPace,Droplet,HeaderRoom}.swift $2/
              python3 - "$S" "$2/Bar.swift" <<'P'
import sys
S,out=sys.argv[1:]; s=open(S+'/Views/Components.swift').read(); b=s[s.index('    final class BarView: NSView {'):s.index('// MARK: - HUD bar and meters')].rstrip()
b=b[:b.rindex('}')]  # without the brace of the struct around it
open(out,'w').write('import Foundation\n'+b.replace('    final class BarView','final class BarView',1).replace('@available(*, unavailable) required','required').replace('private let fill','let fill'))
P
              ;;
  esac; }
one() {
  local d=$W/$1 log=$W/$1.log; mkdir -p $d/home; cp $HERE/$1/*.swift $d/; prepare $1 $d
  "$SWIFTC" -swift-version 5 -suppress-warnings $d/*.swift -o $d/run > $log 2>&1 || { grep 'error' $log | head -5; echo "✗ $1: doesn't compile"; return 1; }
  HOME=$d/home CFFIXED_USER_HOME=$d/home $d/run $d/home > $log 2>&1; local code=$?
  if [ $code = 0 ] && ! grep -q '✗\|failed' $log; then echo "✓ $1: $(tail -1 $log)"; else tail -8 $log; echo "✗ $1"; return 1; fi; }
P=(); for s in "${@:-words players typing claude progress convert search apps marks tools}"; do for n in $s; do one $n & P+=($!); done; done; bad=0; for p in "${P[@]}"; do wait $p || bad=1; done; exit $bad
