#!/bin/bash
# 크롬 웹 스토어에 올릴 zip을 만든다. 사용: ./pack-chrome.sh
set -e; cd "$(dirname "$0")"; V=$(python3 -c 'import json;print(json.load(open("chrome/manifest.json"))["version"])'); mkdir -p dist; Z="$PWD/dist/keeper-chrome-$V.zip"; rm -f "$Z"; node --check chrome/fix.js
(cd chrome && zip -q -X "$Z" manifest.json fix.js icons/16.png icons/32.png icons/48.png icons/128.png); unzip -l "$Z"
