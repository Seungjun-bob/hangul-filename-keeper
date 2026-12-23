#!/bin/bash
# 새로 만든 앱을 응용 프로그램 폴더의 앱과 바꾸고 다시 연다. 설정은 그대로 남는다. Finder는 건드리지 않는다.
set -e; cd "$(dirname "$0")"; A="${DEST:-/Applications}"; D="$A/HangulKeeper.app"; N=dist/HangulKeeper.app; T=$(mktemp -d); GO=()
OLD="$A/Jaso.app"; WAS=${WAS:-com.seisalab.jaso}; ID=${ID:-com.seisalab.hangulkeeper}; S="${SUPPORT:-$HOME/Library/Application Support}"
[ -d "$N" ] || { echo "새로 만든 앱이 없어요. 먼저 ./build.sh"; exit 1; }
codesign --verify --strict --deep "$N"
away() { # 앱을 끄고 치운다. 점을 떼고 끝날 때까지 기다린다. 치운 앱이 저절로 다시 켜지지 않게 압축해서 둔다
  P=$(pgrep -f "^$1/Contents/MacOS/" || true)
  if [ -n "$P" ]; then kill $P 2>/dev/null || true; for i in $(seq 75); do pgrep -f "^$1/Contents/MacOS/" >/dev/null || break; sleep .2; done; fi
  if pgrep -f "^$1/Contents/MacOS/" >/dev/null; then echo "쓰던 앱이 안 꺼졌어요. 메뉴 막대에서 종료한 뒤 다시 해 주세요."; exit 1; fi
  mv "$1" "$T/"; B="$T/$(basename "$1")"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$B" 2>/dev/null || true
  ditto -c -k --keepParent "$B" "$B.zip" && rm -rf "$B"
}
if [ -d "$OLD" ]; then # 이름이 Jaso이던 때의 앱
  away "$OLD"
  if ! defaults read $ID started >/dev/null 2>&1; then
    defaults export $WAS "$T/set.plist" && defaults import $ID "$T/set.plist"
    if [ -d "$S/$WAS" ] && [ ! -e "$S/$ID" ]; then ditto "$S/$WAS" "$S/$ID"; fi
    GO=(--args -do "login|1"); echo "Jaso에서 쓰던 설정과 고친 기록을 옮겼어요."
  fi
fi
if [ -d "$D" ]; then away "$D"; fi
mv "$N" "$D"; [ -n "$NOOPEN" ] || open "$D" "${GO[@]}"
echo "바꿨어요. 한글 파일명 지킴이 $(defaults read "$D/Contents/Info" CFBundleShortVersionString)"
