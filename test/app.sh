#!/bin/bash
# 가짜 홈 폴더에서 앱을 실제로 켜 본다. 진짜 폴더는 건드리지 않는다. 사용: test/app.sh [찍을 그림.png]
cd "$(dirname "$0")/.."; H=$(mktemp -d) && H=$(cd "$H" && pwd -P) || exit 1; B=$(test/copy.sh app)
back() { kill $P 2>/dev/null; wait $P 2>/dev/null; defaults delete com.seisalab.hangulkeeper.test.app 2>/dev/null; rm -rf "$H" .build/test-app; }
trap back EXIT
python3 - "$H" make <<'P'
import os,sys,unicodedata as U
h=sys.argv[1]; N=lambda s:U.normalize("NFD",s)
for d in ("Desktop","Documents","Downloads","Library/Application Support","Library/Preferences"): os.makedirs(h+"/"+d)
for d,n in (("Desktop","발표 자료.pptx"),("Documents","견적서 최종.xlsx")): open(f"{h}/{d}/{N(n)}","w").write("a")
P
CFFIXED_USER_HOME="$H" HOME="$H" "$B" -started YES -paused NO -reopen YES & P=$!
sleep 3
python3 - "$H" <<'P'
import os,sys,unicodedata as U,time,json,subprocess
h=sys.argv[1]; N=lambda s:U.normalize("NFD",s); bad=lambda d:[x.decode() for x in os.listdir((h+"/"+d).encode()) if x.decode()!=U.normalize("NFC",x.decode())]
ok=True
def t(n,v):
    global ok; ok&=bool(v); print("통과" if v else "실패",n)
t("원래 있던 파일은 묻지 않고 고치지 않는다",len(bad("Desktop"))==1 and len(bad("Documents"))==1)
open(h+"/Documents/"+N("새 보고서.docx"),"w").write("a"); subprocess.run(["ditto","-c","-k",h+"/Desktop",h+"/Downloads/x.zip"]); time.sleep(3)
t("새로 저장한 파일은 바로 고친다",bad("Documents")==[N("견적서 최종.xlsx")])
s=h+"/Library/Application Support/com.seisalab.hangulkeeper.test.app/"
t("고친 기록",any(c["after"]=="새 보고서.docx" for c in json.load(open(s+"recent.json"))))
sys.exit(not ok)
P
R=$?; kill -0 $P 2>/dev/null && echo "통과 앱이 살아 있다" || { echo "실패 앱이 꺼졌다"; R=1; }
if [ -n "$1" ]; then W=$(pgrep -P $P); I=$(swift - ${W:-0} <<'E2'
import Cocoa
for w in CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]] where (w["kCGWindowOwnerPID"] as? Int) == Int(CommandLine.arguments[1]) && ((w["kCGWindowBounds"] as? [String: Double])?["Height"] ?? 0) > 300 { print(w["kCGWindowNumber"]!); break }
E2
); [ -n "$I" ] && screencapture -x -o -l$I "$1"; [ -n "$I" ] && echo "통과 앱을 다시 열면 확인 창이 뜬다" || { echo "실패 앱을 다시 열어도 창이 없다"; R=1; }; fi
exit $R
