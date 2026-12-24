#!/bin/bash
# 창에서 누른 것이 앱에 닿는지, 창과 앱이 같이 잘 꺼지는지 가짜 홈 폴더에서 본다. 창이 잠깐 뜬다. 사용: test/window.sh
cd "$(dirname "$0")/.."; ID=com.seisalab.hangulkeeper.test.window; H=$(mktemp -d) && H=$(cd "$H" && pwd -P) || exit 1; B=$(test/copy.sh window)
trap 'kill $P 2>/dev/null; wait $P 2>/dev/null; defaults delete $ID 2>/dev/null; chmod -R u+w "$H"; rm -rf "$H" .build/test-window' EXIT
python3 - "$H" <<'P'
import os,sys,unicodedata as U
h=sys.argv[1]; N=lambda s:U.normalize("NFD",s)
for d in ("Desktop","Documents","Downloads","own","send","Library/Application Support","Library/Preferences"): os.makedirs(h+"/"+d)
for d,n in (("Desktop","발표.pptx"),("Documents","견적서.xlsx"),("own","직접 고른 폴더.txt"),("send","보낼 것.hwp")): open(f"{h}/{d}/{N(n)}","w").write("a")
g=h+"/own/"+N("행사 자료"); os.mkdir(g); open(g+"/"+N("주문페이지.png"),"w").write("a"); os.chmod(g,0o555) # 압축을 풀면 이렇게 쓰기가 꺼진 폴더가 생긴다
P
look() { python3 - "$H" "$1" <<'P'
import os,sys,unicodedata as U,zipfile,json
h,w=sys.argv[1:]; bad=lambda d:sum(x!=U.normalize("NFC",x) for x in os.listdir(h+"/"+d))
def t(n,v): print("통과" if v else "실패",n)
if w=="1":
    z=h+"/send.zip"; t("압축 파일 만들기",os.path.exists(z) and zipfile.ZipFile(z).namelist()==["send/","send/보낼 것.hwp"]); t("원본은 그대로",bad("send")==1)
    t("직접 고른 폴더까지 모두 고치기",bad("own")==0 and bad("Documents")==0); t("뺀 폴더는 그대로",bad("Desktop")==1)
    t("쓰기가 꺼진 폴더 안도 고치고 권한은 그대로",bad("own/행사 자료")==0 and os.stat(h+"/own/행사 자료").st_mode&0o777==0o555)
if w=="2":
    t("창을 닫아도 계속 고침",bad("own")==0)
P
}
run() { CFFIXED_USER_HOME="$H" HOME="$H" "$B" -started YES -paused NO -quiet YES "$@" & P=$!; }
dead() { for i in $(seq 40); do kill -0 $1 2>/dev/null || return 0; sleep .1; done; return 1; }
ok() { [ $? = 0 ] && echo "통과 $1" || echo "실패 $1"; }
run -show YES -do "ask|$H/send;pack;done;folder|$H/own|1;folder|${H#/private}/Desktop|0;fixAll"; sleep 10; look 1
W=$(pgrep -P $P); [ -n "$W" ]; ok "창이 따로 떠 있음"
kill $W; dead $W; ok "창이 꺼짐"; kill -0 $P; ok "창이 꺼져도 앱은 살아 있음"
python3 -c "import sys,unicodedata as U;open(sys.argv[1]+'/own/'+U.normalize('NFD','또 저장.txt'),'w').write('a')" "$H"; sleep 1.5; look 2
kill $P; dead $P; ok "종료됨"
# 고친 파일이 창에 빨간 글씨로 남지 않는지 찍어서 본다. 화면이 잠겨 있으면 못 찍는다
python3 -c "import sys,unicodedata as U;[open(sys.argv[1]+'/Documents/'+U.normalize('NFD',n),'w').write('a') for n in ('가나.txt','다라.txt')]" "$H"
run -show YES -do "fixAll"; sleep 5.5; W=$(pgrep -P $P); swift - $W "$H" <<'X'
import Cocoa
let a = CommandLine.arguments, w = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).first { "\($0["kCGWindowOwnerPID"]!)" == a[1] && ($0["kCGWindowLayer"] as? Int) == 0 }
guard let n = w?["kCGWindowNumber"] else { print("건너뜀 고친 파일의 글씨 색(화면이 잠겨 창을 못 찍음)"); exit(0) }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l\(n)", a[2] + "/w.png"]; try! p.run(); p.waitUntilExit()
guard let d = try? Data(contentsOf: URL(fileURLWithPath: a[2] + "/w.png")), let b = NSBitmapImageRep(data: d) else { print("건너뜀 고친 파일의 글씨 색(찍지 못함)"); exit(0) }
var red = 0, dark = 0
for y in b.pixelsHigh / 5..<b.pixelsHigh { for x in 0..<b.pixelsWide { guard let c = b.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
  if c.redComponent > 0.7, c.greenComponent < 0.4, c.blueComponent < 0.4 { red += 1 }; if c.redComponent < 0.3 { dark += 1 } } }
print(dark > 500 && red < 20 ? "통과" : "실패", "고친 파일이 빨갛게 남지 않음 (빨강 \(red))")
X
kill $P; dead $P
run -show YES; sleep 3; W=$(pgrep -P $P); kill $P; dead $P && dead $W; ok "앱을 종료하면 창도 꺼짐"
run -show YES; sleep 3; W=$(pgrep -P $P); kill -9 $P; wait $P 2>/dev/null; dead $W; ok "앱이 갑자기 꺼져도 창이 남지 않음"
