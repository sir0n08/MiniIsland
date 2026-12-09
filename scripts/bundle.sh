#!/bin/bash
# MiniIsland.app 번들을 만든다.
# 블루투스·자동화 권한은 Info.plist의 사용 목적 문구가 있는 .app으로 실행해야 요청할 수 있다.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/MiniIsland.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MiniIsland "$APP/Contents/MacOS/"
cp Support/Info.plist "$APP/Contents/"
mkdir -p "$APP/Contents/Resources"
cp Support/AppIcon.icns "$APP/Contents/Resources/"   # 원본은 Support/AppIcon.png(1024px)
# 이 Mac의 로그인 키체인에 만든 자체 서명 인증서로 서명한다. 서명 주체가 매번 같아서
# 다시 빌드해도 손쉬운 사용·블루투스 권한이 유지된다. 인증서가 없으면 ad-hoc으로 서명한다(권한이 매번 풀림).
IDENTITY="MiniIsland Local Signing"
if security find-identity -p codesigning | grep -q "$IDENTITY"; then
    codesign --force --sign "$IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
fi

echo "$APP"
