#!/bin/bash
# 앱을 만들어 dist/에 둔다. 사용: ./build.sh
# 남에게 내놓을 판은 ./release.sh
# 업데이트를 넣으려면 FEED(새 판 목록 주소)와 EDKEY(업데이트 공개 열쇠)를 준다. 없으면 업데이트 없는 판이 나온다
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(cat VERSION); APP="dist/HangulKeeper.app"
swift build -c release --arch arm64 --arch x86_64 2>&1 | grep -E 'error|warning|Compiling|Build' | tail -5
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Jaso
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"; cp "$BIN" "$APP/Contents/MacOS/HangulKeeper"
# 보이는 이름은 한글, 디스크에 적히는 이름은 영어
R="$APP/Contents/Resources"; mkdir -p "$R/ko.lproj"; cp art/AppIcon.icns art/bar.pdf art/bar-dot.pdf "$R/"
printf '"CFBundleDisplayName" = "한글 파일명 지킴이";\n"CFBundleName" = "한글 파일명 지킴이";\n' > "$R/ko.lproj/InfoPlist.strings"
UP=""
if [ -n "${FEED:-}" ]; then
  mkdir -p "$APP/Contents/Frameworks"; ditto vendor/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
  cp vendor/Sparkle-LICENSE "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Resources/LICENSE"
  UP="<key>SUFeedURL</key><string>$FEED</string><key>SUPublicEDKey</key><string>$EDKEY</string><key>SUEnableAutomaticChecks</key><true/><key>SUAutomaticallyUpdate</key><true/>"
fi
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.seisalab.hangulkeeper</string>
<key>CFBundleName</key><string>HangulKeeper</string>
<key>CFBundleDisplayName</key><string>HangulKeeper</string>
<key>LSHasLocalizedDisplayName</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleExecutable</key><string>HangulKeeper</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
$UP
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>None</string><key>LSItemContentTypes</key><array><string>public.item</string></array></dict></array>
<key>NSServices</key><array><dict><key>NSMenuItem</key><dict><key>default</key><string>전송 가능 여부 확인</string></dict><key>NSMessage</key><string>checkFiles</string><key>NSPortName</key><string>HangulKeeper</string><key>NSSendFileTypes</key><array><string>public.item</string></array><key>NSRequiredContext</key><dict/></dict><dict><key>NSMenuItem</key><dict><key>default</key><string>압축 파일 만들기</string></dict><key>NSMessage</key><string>packFiles</string><key>NSPortName</key><string>HangulKeeper</string><key>NSSendFileTypes</key><array><string>public.item</string></array><key>NSRequiredContext</key><dict/></dict></array>
<key>NSDesktopFolderUsageDescription</key><string>데스크탑에 저장한 파일의 한글 이름을 고칩니다. 파일 내용은 보지 않습니다.</string>
<key>NSDocumentsFolderUsageDescription</key><string>문서 폴더에 저장한 파일의 한글 이름을 고칩니다. 파일 내용은 보지 않습니다.</string>
<key>NSDownloadsFolderUsageDescription</key><string>다운로드 폴더에 있는 파일의 한글 이름을 고칩니다. 파일 내용은 보지 않습니다.</string>
</dict></plist>
P
# 평소에는 개발용으로, 내놓는 판(RELEASE=1, release.sh가 줌)은 배포용으로 서명한다. 애플 인증에는 서명 시각이 있어야 하고 인터넷이 필요하다
if [ -n "${RELEASE:-}" ]; then WHO='Developer ID Application'; TS=--timestamp; else WHO='Apple Development'; TS=--timestamp=none; fi
ID=$(security find-identity -v -p codesigning | grep "$WHO" | head -1 | awk '{print $2}' || true)
[ -n "$ID" ] || [ -z "${RELEASE:-}" ] || { echo "배포용 인증서가 이 맥에 없어요"; exit 1; }
S() { codesign --force --options runtime $TS --sign "${ID:--}" "$@"; }
K="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$K" ]; then # 안쪽 것부터 서명한다
  S "$K/Versions/B/XPCServices/Installer.xpc"; S --preserve-metadata=entitlements "$K/Versions/B/XPCServices/Downloader.xpc"; S "$K/Versions/B/Autoupdate"; S "$K/Versions/B/Updater.app"; S "$K"
fi
S "$APP"
codesign --verify --strict --deep "$APP" && echo "만듦: $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/HangulKeeper"), $(du -sh "$APP" | cut -f1))"
