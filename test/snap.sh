#!/bin/bash
# 받는 페이지에 넣을 창 사진을 가짜 홈 폴더에서 찍고 창 크기를 알려 준다. 창이 다섯 번 잠깐 뜬다. 사용: test/snap.sh 폴더 [settings]. settings를 붙이면 설정 창만
O=$(mkdir -p "$1" && cd "$1" && pwd -P) || exit 1; cd "$(dirname "$0")/.."; ID=com.seisalab.hangulkeeper.test.snap; H=$(mktemp -d) && H=$(cd "$H" && pwd -P) || exit 1; B=$(test/copy.sh snap)
trap 'kill $P 2>/dev/null; wait $P 2>/dev/null; defaults delete $ID 2>/dev/null; rm -rf "$H" .build/test-snap' EXIT
mkdir -p "$H"/{Desktop,Documents,Downloads,Library/Preferences,"Library/Application Support"}
fill() { python3 -c "import sys,unicodedata as U;[open(sys.argv[1]+'/Documents/'+U.normalize('NFD',n),'w').write('a') for n in ('발표 자료.pptx','견적서 최종.xlsx','행사 안내.pdf')]" "$H"; }
snap() { local n=$1; shift; CFFIXED_USER_HOME="$H" HOME="$H" "$B" -started YES -paused NO -quiet YES "$@" & P=$!; sleep 5; swift - "$(pgrep -P $P)" "$O/$n.png" <<'X'
import Cocoa
let a = CommandLine.arguments
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] where "\(w["kCGWindowOwnerPID"]!)" == a[1] && (w["kCGWindowLayer"] as? Int) == 0 {
  let b = w["kCGWindowBounds"] as! [String: Any]; print((a[2] as NSString).lastPathComponent, "\(b["Width"]!)x\(b["Height"]!)")
  let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l\(w["kCGWindowNumber"]!)", a[2]]; try! p.run(); p.waitUntilExit(); break
}
X
kill $P; wait $P 2>/dev/null; }
if [ "$2" = settings ]; then snap settings -do "settings"; exit; fi
mkdir "$H/행사 자료"; echo a >"$H/행사 자료/계약서.docx"; echo a >"$H/행사 자료/회의록.docx"
snap none -reopen YES; fill; snap bad -reopen YES; fill; snap fixed -reopen YES -do "fixAll"; rm "$H"/Documents/*; snap made -reopen YES -do "ask|$H/행사 자료;pack"; snap settings -do "settings"
