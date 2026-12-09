#!/bin/bash
# Sparkle 명령줄 도구(generate_keys · generate_appcast · sign_update) 경로를 출력한다.
# 필요하면 Swift 패키지를 build/release-dd 에 내려받는다. 다른 스크립트가 source 하지 않고 실행해서 쓴다.
set -euo pipefail
cd "$(dirname "$0")/.."

DERIVED_DATA="${RELEASE_DERIVED_DATA:-build/release-dd}"
BIN="$DERIVED_DATA/SourcePackages/artifacts/sparkle/Sparkle/bin"

if [ ! -x "$BIN/generate_appcast" ]; then
    echo "==> Sparkle 패키지 내려받는 중 (xcodebuild -resolvePackageDependencies)" >&2
    xcodebuild -resolvePackageDependencies \
        -project AgentBar.xcodeproj -scheme AgentBar \
        -derivedDataPath "$DERIVED_DATA" -quiet >&2
fi
[ -x "$BIN/generate_appcast" ] || { echo "error: $BIN/generate_appcast 를 찾을 수 없습니다." >&2; exit 1; }
echo "$BIN"
