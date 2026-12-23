#!/bin/bash
# 내놓을 설치 파일과 새 판 목록을 dist/site/ 에 만들고 애플 인증(공증)까지 받는다. 어디에도 올리지는 않는다. 사용: ./release.sh
# dist/site/ 의 두 파일을 https://seisalab.com/keeper/ 아래에 그대로 올리면, 깔려 있는 앱이 하루 안에 스스로 새 판으로 바뀐다
# 업데이트 서명 열쇠는 키체인에 seisa-hangulkeeper 로 있다(공개 열쇠는 vendor/update-key.pub). 도구는 Sparkle 2.11.1 공식 파일의 bin 에서 꺼내 vendor/bin 에 둔다. 처음 쓸 때 맥이 물으면 "항상 허용"
# 앱 암호는 키체인에 seisa라는 이름으로 넣어 둔다: xcrun notarytool store-credentials seisa --team-id GWY5AXTX2Z
# NONOTARY=1 을 주면 애플에 보내지 않고 서명과 설치 파일만 만들어 본다
set -euo pipefail
cd "$(dirname "$0")"; V=$(cat VERSION); APP=dist/HangulKeeper.app; O=dist/site; DMG="$O/HangulKeeper-$V.dmg"; P=seisa; WEB=https://seisalab.com/keeper
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
if [ -z "${NONOTARY:-}" ]; then xcrun notarytool history --keychain-profile $P >/dev/null 2>&1 || { echo "앱 암호가 없거나 맞지 않아요. 이 파일 위쪽 설명대로 넣어 주세요"; exit 1; }; fi
EDKEY=$(cat vendor/update-key.pub); K() { vendor/bin/sign_update --account seisa-hangulkeeper "$@"; }
echo ok >"$T/try"; K "$T/try" >/dev/null || { echo "업데이트 서명 열쇠를 쓸 수 없어요"; exit 1; } # 애플에서 오래 기다리기 전에 먼저 확인한다
send() { # 애플에 보내고 답을 기다린다. 통과가 아니면 까닭을 보여 주고 멈춘다
  xcrun notarytool submit "$1" --keychain-profile $P --wait --timeout 1h --output-format json >"$T/r.json" || { cat "$T/r.json"; exit 1; }
  local id st; id=$(plutil -extract id raw "$T/r.json"); st=$(plutil -extract status raw "$T/r.json"); echo "애플 답: $st ($(basename "$1"))"
  [ "$st" = Accepted ] || { xcrun notarytool log "$id" --keychain-profile $P; exit 1; }
}
RELEASE=1 FEED="$WEB/appcast.xml" EDKEY="$EDKEY" ./build.sh; rm -rf "$O"; mkdir -p "$O"
if [ -z "${NONOTARY:-}" ]; then # 앱에도 인증을 붙여 두면 인터넷 없이도 열린다
  ditto -c -k --keepParent "$APP" "$T/HangulKeeper.zip"; send "$T/HangulKeeper.zip"; xcrun stapler staple -q "$APP"
fi
mkdir "$T/dmg"; ditto "$APP" "$T/dmg/HangulKeeper.app"; ln -s /Applications "$T/dmg/Applications"
rm -f "$DMG"; hdiutil create -quiet -volname HangulKeeper -srcfolder "$T/dmg" -fs HFS+ -format UDZO "$DMG"
codesign --sign "Developer ID Application" --timestamp "$DMG"
if [ -z "${NONOTARY:-}" ]; then
  send "$DMG"; xcrun stapler staple -q "$DMG"; xcrun stapler validate -q "$APP"; xcrun stapler validate -q "$DMG"
  spctl -a -t exec -vv "$APP" 2>&1; spctl -a -t open --context context:primary-signature -vv "$DMG" 2>&1
fi
# 새 판 목록. 서명은 인증까지 붙인 마지막 파일로 한다
cat >"$O/appcast.xml" <<F
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>한글 파일명 지킴이</title><link>https://seisalab.com/ko/keeper/</link><language>ko</language>
<item><title>$V</title><pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate><sparkle:version>$V</sparkle:version><sparkle:shortVersionString>$V</sparkle:shortVersionString><sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
<enclosure url="$WEB/HangulKeeper-$V.dmg" type="application/octet-stream" $(K "$DMG")/></item></channel></rss>
F
xmllint --noout "$O/appcast.xml"; K --verify "$DMG" "$(sed -n 's/.*edSignature="\([^"]*\)".*/\1/p' "$O/appcast.xml")" && echo "업데이트 서명 정상"
echo "만듦: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
