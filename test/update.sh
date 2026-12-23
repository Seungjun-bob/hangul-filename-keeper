#!/bin/bash
# 가짜 새 판을 내 컴퓨터 안에서만 열어 두고, 앱이 스스로 받아 바꾸고 다시 켜지는지 본다(1분쯤). 진짜 폴더는 보지 않는다. 사용: test/update.sh
# REAL=1 을 주면 임시 서명 대신 내놓는 판처럼 배포용 인증서로 서명해서 본다
cd "$(dirname "$0")/.."; ROOT=$PWD; ID=com.seisalab.hangulkeeper.test.update${REAL:+real}; T=$(mktemp -d) && T=$(cd "$T" && pwd -P) || exit 1; mkdir -p "$T/look" "$T/feed" "$T/app"; PORT=$(python3 -c "import socket; s=socket.socket(); s.bind(('127.0.0.1', 0)); print(s.getsockname()[1])") # 비어 있는 포트를 고른다. 정해 두면 다른 서버와 겹쳐 엉뚱하게 실패한다
LR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; A="$T/app/KeeperTest.app"
trap 'pkill -TERM -f "^$A/Contents/MacOS/HangulKeeper" 2>/dev/null; sleep 1; kill $WEB 2>/dev/null; wait $WEB 2>/dev/null; $LR -u "$A" 2>/dev/null; defaults delete $ID 2>/dev/null; rm -rf "$HOME/Library/Caches/$ID" "$HOME/Library/HTTPStorages/$ID" "$HOME/Library/Application Support/$ID"; rm -rf "$T"' EXIT
cat > "$T/k.swift" <<'K'
import CryptoKit
import Foundation
let a = CommandLine.arguments
if a[1] == "new" { let k = Curve25519.Signing.PrivateKey(); try! k.rawRepresentation.write(to: URL(fileURLWithPath: a[2])); print(k.publicKey.rawRepresentation.base64EncodedString()) }
else { let k = try! Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: URL(fileURLWithPath: a[2]))); print(try! k.signature(for: Data(contentsOf: URL(fileURLWithPath: a[3]))).base64EncodedString()) }
K
swiftc "$T/k.swift" -o "$T/k"; PUB=$("$T/k" new "$T/key")
one() { # 버전, 자리
  ditto dist/HangulKeeper.app "$2"; P="$2/Contents/Info.plist"; mkdir -p "$2/Contents/Frameworks"; ditto vendor/Sparkle.framework "$2/Contents/Frameworks/Sparkle.framework"
  for kv in "CFBundleIdentifier $ID" "CFBundleShortVersionString $1" "CFBundleVersion $1"; do plutil -replace ${kv% *} -string "${kv#* }" "$P"; done
  plutil -remove NSServices "$P"; plutil -insert SUFeedURL -string "http://localhost:$PORT/feed.xml" "$P"; plutil -insert SUPublicEDKey -string "$PUB" "$P"; plutil -insert SUEnableAutomaticChecks -bool YES "$P"; plutil -insert SUAutomaticallyUpdate -bool YES "$P"; plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$P"
  if [ -n "$REAL" ]; then codesign --force --deep --options runtime --timestamp=none --sign "Developer ID Application" "$2" 2>/dev/null; else codesign --force --deep --sign - "$2" 2>/dev/null; fi; }
one 0.4.0 "$A"; one 9.9.9 "$T/new/KeeperTest.app"; ditto -c -k --keepParent "$T/new/KeeperTest.app" "$T/feed/new.zip"
feed() { cat > "$T/feed/feed.xml" <<F
<?xml version="1.0"?><rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><title>9.9.9</title><sparkle:version>9.9.9</sparkle:version><sparkle:shortVersionString>9.9.9</sparkle:shortVersionString><enclosure url="http://localhost:$PORT/new.zip" length="$(stat -f %z "$T/feed/new.zip")" type="application/octet-stream" sparkle:edSignature="$1"/></item></channel></rss>
F
}
(cd "$T/feed" && exec python3 -m http.server $PORT --bind 127.0.0.1 >/dev/null 2>&1) & WEB=$!
defaults write $ID started -bool YES; defaults write $ID folders -array "$T/look"; defaults write $ID updateNow -bool YES; defaults write $ID mine -string 그대로
ver() { plutil -extract CFBundleShortVersionString raw "$A/Contents/Info.plist" 2>/dev/null; }
up() { "$A/Contents/MacOS/HangulKeeper" 2>/dev/null & P=$!; for i in $(seq $1); do [ "$(ver)" = 9.9.9 ] && break; sleep .5; done; }
"$T/k" new "$T/bad" >/dev/null; feed "$("$T/k" sign "$T/bad" "$T/feed/new.zip")"; up 24
[ "$(ver)" = 0.4.0 ] && kill -0 $P && echo "통과 다른 열쇠로 서명한 가짜 새 판은 안 받음" || echo "실패 가짜 새 판을 받음 ($(ver))"; kill $P; wait $P 2>/dev/null
rm -rf "$HOME/Library/Caches/$ID"; feed "$("$T/k" sign "$T/key" "$T/feed/new.zip")"; python3 -c "import sys,unicodedata as U;open(sys.argv[1]+'/'+U.normalize('NFD','켜기 전.txt'),'w')" "$T/look"; up 70
[ "$(ver)" = 9.9.9 ] && echo "통과 스스로 새 판으로 바뀜" || echo "실패 안 바뀜 ($(ver))"
for i in $(seq 20); do N=$(pgrep -f "^$A/Contents/MacOS/HangulKeeper" | head -1); [ -n "$N" ] && [ "$N" != "$P" ] && break; sleep .5; done; [ -n "$N" ] && [ "$N" != "$P" ] && echo "통과 다시 켜짐" || echo "실패 다시 안 켜짐"
[ "$(defaults read $ID mine)" = 그대로 ] && echo "통과 설정 그대로" || echo "실패 설정이 없어짐"
sleep 2; python3 -c "
import sys,os,time,unicodedata as U
d=sys.argv[1]; open(d+'/'+U.normalize('NFD','새 판에서 저장.txt'),'w').write('a'); time.sleep(2); print('통과 새 판이 계속 고침' if '새 판에서 저장.txt' in os.listdir(d) else '실패 새 판이 안 고침')" "$T/look"
