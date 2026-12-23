#!/bin/bash
# 그림을 앱에 넣을 파일로 바꾼다. icon.svg, bar.svg, bar-dot.svg를 고친 뒤에 한 번 돌린다. 글자 모양은 Gothic A1(OFL)에서 가져왔다
set -e; cd "$(dirname "$0")"; T=$(mktemp -d)/AppIcon.iconset; mkdir -p "$T"
for s in 16 32 128 256 512; do rsvg-convert -w $s -h $s icon.svg -o "$T/icon_${s}x$s.png"; rsvg-convert -w $((s*2)) -h $((s*2)) icon.svg -o "$T/icon_${s}x$s@2x.png"; done
iconutil -c icns "$T" -o AppIcon.icns; for b in bar bar-dot; do rsvg-convert -f pdf $b.svg -o $b.pdf; done; ls -la AppIcon.icns *.pdf | awk '{print $5,$9}'
