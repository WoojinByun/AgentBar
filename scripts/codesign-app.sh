#!/bin/bash
# 빌드된 AgentBar.app 을 안쪽부터 바깥쪽 순서로 다시 서명한다 (Sparkle 문서의 순서).
# 신뢰되지 않은 자체 서명 인증서도 codesign 은 받아 주므로, 키체인에 신뢰 설정을 추가하지 않아도 된다
# (xcodebuild 는 신뢰된 인증서만 쓰므로 Release 빌드는 ad-hoc 으로 하고 이 스크립트로 다시 서명한다).
#
# 사용법: scripts/codesign-app.sh <AgentBar.app> <인증서 이름 또는 SHA-1> [키체인 경로]
# 환경 변수: HARDENED_RUNTIME=YES 이면 앱 본체에 Hardened Runtime(-o runtime)과 타임스탬프를 넣는다.
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -ge 2 ] || { echo "사용법: $0 <AgentBar.app> <identity> [keychain]" >&2; exit 1; }
APP="$1"
IDENTITY="$2"
KEYCHAIN="${3:-}"
ENTITLEMENTS="AgentBar/AgentBar.entitlements"

KEYCHAIN_ARGS=()
[ -n "$KEYCHAIN" ] && KEYCHAIN_ARGS=(--keychain "$KEYCHAIN")

sign() {
    codesign --force --sign "$IDENTITY" ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} "$@"
}

FW="$APP/Contents/Frameworks/Sparkle.framework"
[ -d "$FW/Versions/B" ] || { echo "error: $FW/Versions/B 가 없습니다." >&2; exit 1; }

# Sparkle 구성요소: 원래 플래그(runtime 등)와 엔타이틀먼트를 유지한다 (Xcode 의 Embed Frameworks 와 같음).
PRESERVE=--preserve-metadata=identifier,entitlements,flags
sign "$PRESERVE" "$FW/Versions/B/XPCServices/Installer.xpc"
sign "$PRESERVE" "$FW/Versions/B/XPCServices/Downloader.xpc"
sign "$PRESERVE" "$FW/Versions/B/Autoupdate"
sign "$PRESERVE" "$FW/Versions/B/Updater.app"
sign "$PRESERVE" "$FW"

APP_ARGS=(--entitlements "$ENTITLEMENTS")
if [ "${HARDENED_RUNTIME:-NO}" = "YES" ]; then
    APP_ARGS+=(--options runtime --timestamp)
fi
sign "${APP_ARGS[@]}" "$APP"

codesign --verify --deep --strict "$APP"
