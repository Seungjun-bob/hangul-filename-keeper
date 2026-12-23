#!/bin/bash
# 창에서 누른 것이 앱에 닿는지, 창과 앱이 같이 잘 꺼지는지 가짜 홈 폴더에서 본다. 창이 잠깐 뜬다. 사용: test/window.sh
cd "$(dirname "$0")/.."; ID=com.seisalab.hangulkeeper.test.window; H=$(mktemp -d) && H=$(cd "$H" && pwd -P) || exit 1; B=$(test/copy.sh window)
trap 'kill $P 2>/dev/null; wait $P 2>/dev/null; defaults delete $ID 2>/dev/null; chmod -R u+w "$H"; rm -rf "$H" .build/test-window' EXIT
python3 - "$H" <<'P'
import os,sys,unicodedata as U
h=sys.argv[1]; N=lambda s:U.normalize("NFD",s)
for d in ("Desktop","Documents","Downloads","own","send","Library/Application Support","Library/Preferences"): os.makedirs(h+"/"+d)
for d,n in (("Desktop","발표.pptx"),("Documents","견적서.xlsx"),("own","직접 고른 폴더.txt"),("send","보낼 것.hwp")): open(f"{h}/{d}/{N(n)}","w").write("a")
P
look() { python3 - "$H" "$1" <<'P'
import os,sys,unicodedata as U,zipfile,json
h,w=sys.argv[1:]; bad=lambda d:sum(x!=U.normalize("NFC",x) for x in os.listdir(h+"/"+d))
def t(n,v): print("통과" if v else "실패",n)
if w=="1":
    z=h+"/send.zip"; t("보낼 압축 만들기",os.path.exists(z) and zipfile.ZipFile(z).namelist()==["send/","send/보낼 것.hwp"]); t("원본은 그대로",bad("send")==1)
    t("직접 고른 폴더까지 모두 고치기",bad("own")==0 and bad("Documents")==0); t("뺀 폴더는 그대로",bad("Desktop")==1)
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
run -show YES; sleep 3; W=$(pgrep -P $P); kill $P; dead $P && dead $W; ok "앱을 종료하면 창도 꺼짐"
run -show YES; sleep 3; W=$(pgrep -P $P); kill -9 $P; wait $P 2>/dev/null; dead $W; ok "앱이 갑자기 꺼져도 창이 남지 않음"
