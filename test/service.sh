#!/bin/bash
# Finder 우클릭 서비스가 앱까지 닿는지 본다. 확인 창이 잠깐 뜬다. 사용: test/service.sh [찍을 그림.png]
cd "$(dirname "$0")/.."; B=$(test/copy.sh service); A=${B%/Contents/*}; H=$(mktemp -d) && H=$(cd "$H" && pwd -P) || exit 1; T=$(mktemp -d)
LR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
trap 'kill $P 2>/dev/null; wait $P 2>/dev/null; $LR -u "$PWD/$A" 2>/dev/null; $LR -u "$A" 2>/dev/null; /System/Library/CoreServices/pbs -update; defaults delete com.seisalab.hangulkeeper.test.service 2>/dev/null; rm -rf "$H" "$T" .build/test-service' EXIT
mkdir -p "$H/Desktop" "$H/Documents" "$H/Downloads" "$H/Library/Application Support"; F=$(python3 -c "import sys,unicodedata as U;p=sys.argv[1]+'/'+U.normalize('NFD','우클릭 시험.xlsx');open(p,'w').write('a');print(p)" "$T")
$LR -f "$A"; /System/Library/CoreServices/pbs -update; sleep 1
CFFIXED_USER_HOME="$H" HOME="$H" "$B" -started YES -paused NO -quiet YES & P=$!; sleep 2
cat > "$T/s.swift" <<'S'
import Cocoa
let b = NSPasteboard(name: .init("jaso-test")); b.clearContents(); b.writeObjects([URL(fileURLWithPath: CommandLine.arguments[1]) as NSURL])
func child() -> String { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-P", CommandLine.arguments[2]]; p.standardOutput = o; try? p.run(); return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
print(NSPerformService("한글 이름 시험", b) ? "통과 우클릭 서비스를 부름" : "실패 우클릭 서비스가 없음"); RunLoop.main.run(until: Date() + 2.5)
let kid = child()
print(NSWorkspace.shared.frontmostApplication.map { "\($0.processIdentifier)" } == kid ? "통과 창이 맨 앞으로 나옴" : "참고 창이 맨 앞은 아님")
for w in CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]] where "\(w["kCGWindowOwnerPID"]!)" == kid && ((w["kCGWindowBounds"] as! [String: Double])["Height"]!) > 300 { print("창", w["kCGWindowNumber"]!); break }
S
echo 'print(NSPerformService("한글 압축 시험", b) ? "통과 압축 서비스를 부름" : "실패 압축 서비스가 없음"); RunLoop.main.run(until: Date() + 1)' >> "$T/s.swift"
swiftc "$T/s.swift" -o "$T/s"; O=$("$T/s" "$F" $P "$A"); echo "$O" | grep -v '^창 '; I=$(echo "$O" | sed -n 's/^창 //p')
[ -n "$I" ] && echo "통과 확인 창이 열림" || echo "실패 확인 창이 안 열림"; [ -n "$1" ] && [ -n "$I" ] && screencapture -x -o -l$I "$1"
python3 -c "import os,sys,unicodedata as U;n=[x for x in os.listdir(sys.argv[1]) if x.endswith('xlsx')][0];print('통과 확인만 하고 이름은 그대로' if n!=U.normalize('NFC',n) else '실패 확인만 했는데 이름이 바뀜')" "$T"
python3 -c "import sys,os,zipfile,glob;z=glob.glob(sys.argv[1]+'/*.zip');n=zipfile.ZipFile(z[0]).namelist() if z else [];print('통과 옆에 영어 이름으로 압축이 생기고 안의 이름이 온전함' if n==['우클릭 시험.xlsx'] and os.path.basename(z[0]).startswith('files-') else '실패 압축 '+str(n))" "$T"
