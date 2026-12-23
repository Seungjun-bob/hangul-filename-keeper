#!/bin/bash
# 시험용 사본을 만들고 실행 파일 자리를 알려 준다. 이름마다 설정(com.seisalab.hangulkeeper.test.이름)과 폴더가 따로라 같이 돌려도 된다. 사용: test/copy.sh 이름
# 메일 확장은 뺀다. 메일 설정에 같은 이름이 여럿 뜨지 않게
# 사본이 진짜 홈 폴더를 보지 않게: 맥이 저절로 켜면 빈 폴더만 보고(LSEnvironment), 우클릭 서비스는 service 시험에만 넣는다
cd "$(dirname "$0")/.."; N=${1:-app}; D=.build/test-$N; rm -rf "$D"; mkdir -p "$D" .build/nohome/{Desktop,Documents,Downloads,Library/Preferences}; ditto dist/HangulKeeper.app "$D/KeeperTest.app"; rm -rf "$D/KeeperTest.app/Contents/PlugIns"; A=$D/KeeperTest.app; I=$A/Contents/Info.plist
plutil -replace CFBundleIdentifier -string com.seisalab.hangulkeeper.test.$N $I; plutil -insert LSEnvironment -json "{\"CFFIXED_USER_HOME\":\"$PWD/.build/nohome\",\"HOME\":\"$PWD/.build/nohome\"}" $I
if [ $N = service ]; then i=0; for t in '한글 이름 시험' '한글 압축 시험'; do plutil -replace NSServices.$i.NSMenuItem.default -string "$t" $I; plutil -replace NSServices.$i.NSPortName -string KeeperTest $I; i=$((i+1)); done; else plutil -remove NSServices $I; fi
codesign --force --sign - $A 2>/dev/null; defaults delete com.seisalab.hangulkeeper.test.$N 2>/dev/null
echo "$PWD/$A/Contents/MacOS/HangulKeeper"
