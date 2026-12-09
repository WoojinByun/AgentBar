#!/bin/bash
# 최초 1회: AgentBar 전용 Sparkle EdDSA 키를 만든다.
#   개인 키: 로그인 키체인 (계정 이름 "AgentBar", Paster 의 기본 계정 키와 별개)
#   공개 키: AgentBar/Info.plist 의 SUPublicEDKey (저장소에 커밋)
# 여러 번 실행해도 안전하다: 키가 이미 있으면 generate_keys 가 새로 만들지 않고 기존 키를 쓴다.
# 개인 키는 출력하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."

ACCOUNT="${SPARKLE_KEY_ACCOUNT:-AgentBar}"
PLIST="AgentBar/Info.plist"
PLIST_BUDDY=/usr/libexec/PlistBuddy
BIN="$(./scripts/sparkle-tools.sh)"

# 키가 없으면 만들고(키체인 접근 허용 창이 뜰 수 있음), 있으면 그대로 둔다.
"$BIN/generate_keys" --account "$ACCOUNT" >/dev/null

PUBLIC_KEY="$("$BIN/generate_keys" --account "$ACCOUNT" -p | tr -d '[:space:]')"
# Ed25519 공개 키 = 32바이트 -> base64 44자 (마지막이 '=')
if ! printf '%s' "$PUBLIC_KEY" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; then
    echo "error: 공개 키 형식이 올바르지 않습니다 (base64 44자 기대): '$PUBLIC_KEY'" >&2
    echo "       $PLIST 은 변경하지 않았습니다." >&2
    exit 1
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
echo "개인 키를 반드시 백업하세요 (저장소 밖, 비밀번호 관리자 등):"
echo "  $BIN/generate_keys --account $ACCOUNT -x <파일>"
echo "개인 키를 잃으면 기존 사용자에게 업데이트를 배포할 수 없습니다. 개인 키는 절대 커밋하지 마세요."
