#!/bin/bash
# 빨간 점을 켠 앱을 가짜 홈 폴더에서 돌려 본다. 만든 지 1분 지난 파일이 필요해서 먼저 make를 부르고 그사이 빌드한다. 사용: test/dots.sh make, test/dots.sh
cd "$(dirname "$0")/.."; H="$PWD/.build/dots-home"
if [ "$1" = make ]; then rm -rf "$H"; mkdir -p "$H"; python3 - "$H" <<'P'
import os,sys,unicodedata as U
h=sys.argv[1]; N=lambda s:U.normalize("NFD",s)
for d in ("Desktop","Documents","Downloads","Library/Application Support","Library/Preferences"): os.makedirs(h+"/"+d)
for i in range(120): p=f"{h}/Downloads/{N('옛날 '+str(i))}.txt"; open(p,"w").write("a"); os.utime(p,(1.7e9,1.7e9))
open(h+"/Downloads/괜찮은 파일.txt","w").write("a")
import plistlib,subprocess
subprocess.run(["xattr","-wx","com.apple.metadata:_kMDItemUserTags",plistlib.dumps(["업무\n4"],fmt=plistlib.FMT_BINARY).hex(),f"{h}/Downloads/{N('옛날 0')}.txt"],check=True) # 쓰는 사람이 붙인 태그
P
exit; fi
A=$(( $(date +%s) - $(stat -f %B "$H/Downloads/괜찮은 파일.txt") )); [ $A -lt 62 ] && sleep $((62-A))
B=$(test/copy.sh dots); trap 'kill $P 2>/dev/null; wait $P 2>/dev/null; defaults delete com.seisalab.hangulkeeper.test.dots 2>/dev/null; rm -rf "$H" .build/test-dots' EXIT
on() { CFFIXED_USER_HOME="$H" HOME="$H" "$B" -started YES -paused NO & P=$!; sleep 4; }
gone() { for i in $(seq 50); do kill -0 $P 2>/dev/null || return 0; sleep .1; done; echo "실패 안 꺼짐"; }
count() { python3 - "$H" "$1" "$2" <<'P'
import os,sys,unicodedata as U,subprocess,plistlib
d=sys.argv[1]+"/Downloads"; N=lambda s:U.normalize("NFD",s); names=[x.decode() for x in os.listdir(d.encode())]
def tags(n):
    r=subprocess.run(["xattr","-px","com.apple.metadata:_kMDItemUserTags",d+"/"+n],capture_output=True,text=True); return plistlib.loads(bytes.fromhex(r.stdout)) if r.returncode==0 else []
t={n:tags(n) for n in names}; ours=sum(any(x.startswith("이름 깨짐") for x in v) for v in t.values()); old=[n for n in names if n.startswith(N("옛날"))]
ok=ours==int(sys.argv[3]) and len(old)==120 and "업무\n4" in t[N("옛날 0")+".txt"]
print("통과" if ok else "실패",sys.argv[2],f"(점 {ours}개, 옛날 이름 그대로 {len(old)}개, 다른 태그 {'있음' if '업무'+chr(10)+'4' in t[N('옛날 0')+'.txt'] else '없어짐'})")
P
}
on
python3 - "$H" <<'P'
import os,sys,unicodedata as U,time,subprocess
d=sys.argv[1]+"/Downloads"; N=lambda s:U.normalize("NFD",s); ls=lambda:[x.decode() for x in os.listdir(d.encode())]
old=lambda:[n for n in ls() if n.startswith(N("옛날"))]
dot=lambda n:"_kMDItemUserTags" in subprocess.run(["xattr",d+"/"+n],capture_output=True,text=True).stdout
def t(n,v): print("통과" if v else "실패",n)
t("깨지는 옛날 파일 120개에 점이 붙음",len(old())==120 and all(map(dot,old()))); t("괜찮은 파일에는 안 붙음",not dot("괜찮은 파일.txt"))
t("수정한 날짜 그대로",all(os.stat(d+"/"+n).st_mtime==1.7e9 for n in old()))
for i in range(300): open(f"{d}/{N('새것 '+str(i))}.txt","w").write("a")
time.sleep(4); new=[n for n in ls() if n.startswith("새것")]
t("한꺼번에 300개가 생겨도 새것만 고침",len(new)==300 and len(old())==120); t("고친 파일에는 점이 없음",not any(map(dot,new)))
P
cat > "$H/q.swift" <<'X'
import Cocoa
NSRunningApplication(processIdentifier: Int32(CommandLine.arguments[1])!)?.terminate(); RunLoop.main.run(until: Date() + 0.3)
X
swiftc "$H/q.swift" -o "$H/q"
"$H/q" $P; gone; count "종료하면 점이 모두 떨어짐" 0
on; count "다시 켜면 다시 붙음" 120
kill $P; gone; count "종료 신호로 꺼도 떨어짐" 0
# 멈춰 둔 동안 만든 파일: 다시 켜면 바로 점이 붙고 이름은 그대로다가, 다시 저장하면 고쳐진다
defaults write com.seisalab.hangulkeeper.test.dots paused -bool YES
CFFIXED_USER_HOME="$H" HOME="$H" "$B" -started YES -do resume & P=$!
python3 - "$H" <<'P'
import os,sys,unicodedata as U,time,subprocess
d=sys.argv[1]+"/Downloads"; N=lambda s:U.normalize("NFD",s); f=N("멈춘 동안")+".docx"; p=d+"/"+f
names=lambda:[x.decode() for x in os.listdir(d.encode())]; dot=lambda:"_kMDItemUserTags" in subprocess.run(["xattr",p],capture_output=True,text=True).stdout
def t(n,v): print("통과" if v else "실패",n)
time.sleep(.8); open(p,"w").write("a"); b=time.time(); time.sleep(.6); t("멈춰 있을 때는 점도 이름도 그대로",f in names() and not dot())
while not dot() and time.time()-b<20: time.sleep(.1)
w=time.time()-b; t(f"다시 켜면 바로 점이 붙음(만든 지 {w:.1f}초)",w<8)
time.sleep(5); t("점을 붙였다고 이름을 고치지는 않음",f in names())
n=N("켜져 있을 때")+".docx"; open(d+"/"+n,"w").write("a"); open(p,"a").write("b"); time.sleep(2)
t("다시 저장하면 고쳐지고 점이 떨어짐",f not in names() and U.normalize("NFC",f) in names() and not dot()); t("켜져 있을 때 만든 파일은 바로 고쳐짐",n not in names() and U.normalize("NFC",n) in names())
P
kill $P; gone
