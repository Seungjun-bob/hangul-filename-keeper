#!/bin/bash
# 시험을 모두 돌리고 한눈에 보여 준다(3분쯤). 하나라도 실패하면 끝 번호가 1. 확인 창이 잠깐 뜬다. 사용: test/all.sh
[ -n "$AWAKE" ] || AWAKE=1 exec caffeinate -i "$0" # 시험 도중에 잠들지 않게. 노트북을 덮으면 잠드니 덮지 않는다
cd "$(dirname "$0")/.."; L=$(mktemp -d) && L=$(cd "$L" && pwd -P) || exit 1; ./build.sh >"$L/build" 2>&1 || { tail -20 "$L/build"; exit 1; }
r() { local n=$1; shift; "$@" >"$L/$n" 2>&1; echo $? >"$L/$n.end"; }
two() { "$1" "$2" && "$1"; }
(r 자동시험 swift test --parallel) & (r 디스크 test/disks.sh) & (r 앱 test/app.sh "$L/shot.png") & (r 점 two test/dots.sh make) & (r 업데이트 test/update.sh) & (r 창 test/window.sh; r 서비스 test/service.sh) & (r 사파리엔진 test/webkit.sh; r 크롬 node test/chrome.mjs) & wait
r 강제종료 test/kill.py
F=0; for n in 자동시험 디스크 앱 점 업데이트 창 서비스 사파리엔진 크롬 강제종료; do
  bad=$(grep -cE '^실패|error:' "$L/$n"); ok=$(grep -cE '^통과|Testing JasoCoreTests' "$L/$n"); [ "$(cat "$L/$n.end")" = 0 ] && [ "$bad" = 0 ] && [ "$ok" -gt 0 ] && w=통과 || { w=실패; F=1; }
  echo "$w $n (${ok}개)"; [ $w = 실패 ] && grep -E '^실패|error:' "$L/$n" | head -5; done
python3 test/weight.py; [ $F = 0 ] && echo "모두 통과" || echo "실패한 것이 있음. 기록: $L"; exit $F
