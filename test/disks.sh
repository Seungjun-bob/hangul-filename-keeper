#!/bin/bash
# 디스크 종류마다 저장하고 고쳐지는지 본다(1분쯤). 가짜 디스크를 숨겨서 붙였다가 뗀다. 사용: test/disks.sh
cd "$(dirname "$0")/.."; B=$PWD/dist/HangulKeeper.app/Contents/MacOS/HangulKeeper; T=$(mktemp -d) && T=$(cd "$T" && pwd -P) || exit 1; ALL=()
trap 'for m in "${ALL[@]}"; do hdiutil detach -force "$m" >/dev/null 2>&1; done; [ -n "$T" ] && rm -rf "$T"' EXIT
one() { # 이름, 형식, 고쳐져야 하나
  hdiutil create -quiet -size "$4" -fs "$2" -volname "JT$RANDOM" "$T/$1.dmg" && mkdir "$T/$1" && hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$T/$1" "$T/$1.dmg" || { echo "실패 $1 디스크를 못 만듦"; return; }
  "$B" --watch "$T/$1" > "$T/$1.log" & P=$!; sleep 1.5
  python3 - "$T/$1" "$1" "$3" "$T/$1.log" <<'P'
import os,sys,unicodedata as U,time,zipfile
d,n,want,log=sys.argv[1:]; N=lambda s:U.normalize("NFD",s); C=lambda s:U.normalize("NFC",s); ls=lambda:[x.decode() for x in os.listdir(d.encode()) if not x.startswith(b".")]
for i in range(20): open(f"{d}/{N('보고서 '+str(i))}.txt","w").write(str(i))
time.sleep(4); l=ls(); split=[x for x in l if x!=C(x)]; ok=len(l)==20 and all(open(f"{d}/{N('보고서 '+str(i))}.txt").read()==str(i) for i in range(20)); tries=sum(x.startswith("이름") for x in open(log).read().split("\n"))
print("통과" if ok and (not split)==(want=="예") and tries==(20 if want=='예' else 0) else "실패",n,"고쳐짐" if not split else "고칠 것이 아니라 그대로 둠",f"(파일 {len(l)}개, 고친 횟수 {tries})")
P
  kill $P 2>/dev/null; wait $P 2>/dev/null; }
(one APFS "APFS" 예 20m) & (one APFS대소문자 "Case-sensitive APFS" 예 20m) & (one HFS "HFS+" 아니오 20m) & (one USB메모리_exFAT "ExFAT" 아니오 20m) & (one USB메모리_FAT32 "MS-DOS FAT32" 아니오 40m) & wait
# 꽉 찬 디스크: 압축을 고칠 자리가 없으면 원래 것을 그대로 둔다
hdiutil create -quiet -size 6m -fs "MS-DOS" -volname JTFULL "$T/full.dmg"; mkdir "$T/full"; hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$T/full" "$T/full.dmg"; ALL+=("$T/full")
python3 - "$T/full" "$B" <<'P'
import os,sys,unicodedata as U,subprocess,time,hashlib,zipfile
d,b=sys.argv[1:]; p=subprocess.Popen([b,"--watch",d],stdout=subprocess.PIPE,text=True); time.sleep(1.5)
with zipfile.ZipFile(d+"/a.zip","w") as z: z.writestr(U.normalize("NFD","한글.bin"),os.urandom(3_000_000))
h=hashlib.sha256(open(d+"/a.zip","rb").read()).hexdigest()
try:
    with open(d+"/fill","wb") as f:
        while True: f.write(os.urandom(65536)); f.flush()
except OSError: pass
time.sleep(4); same=hashlib.sha256(open(d+"/a.zip","rb").read()).hexdigest()==h; left=[x for x in os.listdir(d) if x.endswith(".jaso.tmp")]
print("통과" if same and not left and p.poll() is None else "실패","꽉 찬 디스크에서 압축이 그대로 남음",left); p.kill()
P
for m in "$T"/*/; do hdiutil detach -force "$m" >/dev/null 2>&1; done
