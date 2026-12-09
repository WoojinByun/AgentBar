#!/bin/bash
# 최초 1회: AgentBar 전용 Sparkle EdDSA 키를 파일로 만든다 (키체인 · 암호 창 없음).
#   개인 키: ~/.agentbar-release/sparkle-ed25519-private.key (base64 32바이트 seed, Sparkle --ed-key-file 형식)
#   공개 키: AgentBar/Info.plist 의 SUPublicEDKey (저장소에 커밋)
# 키 파일이 이미 있으면 새로 만들지 않고 공개 키만 Info.plist 와 대조한다. 개인 키는 출력하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."

DIR="${AGENTBAR_RELEASE_DIR:-$HOME/.agentbar-release}"
KEY_FILE="${SPARKLE_ED_KEY_FILE:-$DIR/sparkle-ed25519-private.key}"
PLIST="AgentBar/Info.plist"
PLIST_BUDDY=/usr/libexec/PlistBuddy

if [ -f "$KEY_FILE" ]; then
    PUBLIC_KEY="$(swift scripts/sparkle-ed.swift public-key "$KEY_FILE")"
else
    umask 077
    mkdir -p "$(dirname "$KEY_FILE")"
    PUBLIC_KEY="$(swift scripts/sparkle-ed.swift generate "$KEY_FILE")"
    echo "새 키를 만들었습니다: $KEY_FILE"
fi

CURRENT="$("$PLIST_BUDDY" -c 'Print :SUPublicEDKey' "$PLIST" 2>/dev/null || true)"
if [ "$CURRENT" = "$PUBLIC_KEY" ]; then
    echo "공개 키가 $PLIST 과 일치합니다: $PUBLIC_KEY"
else
    "$PLIST_BUDDY" -c "Set :SUPublicEDKey $PUBLIC_KEY" "$PLIST" 2>/dev/null ||
        "$PLIST_BUDDY" -c "Add :SUPublicEDKey string $PUBLIC_KEY" "$PLIST"
    echo "공개 키를 $PLIST 의 SUPublicEDKey 에 넣었습니다: $PUBLIC_KEY"
    echo "warning: 이미 배포된 앱은 이전 공개 키를 갖고 있어 새 키로 서명한 업데이트를 거부합니다." >&2
    echo "         의도한 변경일 때만 커밋하세요." >&2
fi
echo ""
echo "개인 키를 백업하고(WoojinByun/keys 의 agentbar/) scripts/set-release-secrets.sh 로 GitHub 시크릿에 올리세요."
echo "개인 키를 잃으면 기존 사용자에게 업데이트를 배포할 수 없습니다. 개인 키는 절대 커밋하지 마세요."
