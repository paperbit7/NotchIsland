#!/bin/zsh
# 빌드해서 build/NotchIsland.app 을 만든다.
#   ./build.sh          빌드만
#   ./build.sh install  ~/Applications 에 설치하고 실행
set -euo pipefail
cd "${0:A:h}"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/NotchIsland"
APP=build/NotchIsland.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Helper/bridge.pl "$APP/Contents/Resources/"

# perl 은 arm64e 로 돌기 때문에 세 아키텍처를 모두 넣는다.
clang -fobjc-arc -dynamiclib -arch arm64e -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
    -framework Foundation -O2 -o "$APP/Contents/Resources/libMediaBridge.dylib" Helper/MediaBridge.m

# 개발 인증서로 서명해야 다시 빌드해도 자동화 권한이 유지된다. 없으면 임시 서명.
ID="$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')"
codesign -f -s "${ID:--}" "$APP/Contents/Resources/libMediaBridge.dylib"
codesign -f -s "${ID:--}" "$APP"
codesign --verify --deep --strict "$APP"
echo "완성: $APP"

if [[ "${1:-}" == install ]]; then
    osascript -e 'quit app id "local.notchisland"' 2>/dev/null || true
    mkdir -p ~/Applications
    rm -rf ~/Applications/NotchIsland.app
    ditto "$APP" ~/Applications/NotchIsland.app
    open ~/Applications/NotchIsland.app
    echo "설치: ~/Applications/NotchIsland.app"
fi
