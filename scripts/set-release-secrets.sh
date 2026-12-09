#!/bin/bash
# 릴리스 워크플로(.github/workflows/release.yml)가 쓰는 GitHub 시크릿 3개를 파일에서 올린다.
# 값은 표준 입력으로만 넘기며 출력하지 않는다.
#   AGENTBAR_SIGNING_P12_BASE64      agentbar-release-signing.p12 (base64)
#   AGENTBAR_SIGNING_P12_PASSWORD    .p12 암호
#   AGENTBAR_SPARKLE_ED_PRIVATE_KEY  Sparkle EdDSA 개인 키 (base64 seed)
# 사용법: scripts/set-release-secrets.sh [키 디렉터리 (기본 ~/.agentbar-release)]
set -euo pipefail

DIR="${1:-$HOME/.agentbar-release}"
REPO="${REPO:-WoojinByun/AgentBar}"
P12="$DIR/agentbar-release-signing.p12"
PASSWORD_FILE="$DIR/p12-password.txt"
KEY_FILE="$DIR/sparkle-ed25519-private.key"

for f in "$P12" "$PASSWORD_FILE" "$KEY_FILE"; do
    [ -f "$f" ] || { echo "error: $f 가 없습니다." >&2; exit 1; }
done

base64 -i "$P12" | tr -d '\n' | gh secret set AGENTBAR_SIGNING_P12_BASE64 --repo "$REPO"
tr -d '\r\n' < "$PASSWORD_FILE" | gh secret set AGENTBAR_SIGNING_P12_PASSWORD --repo "$REPO"
tr -d '\r\n' < "$KEY_FILE" | gh secret set AGENTBAR_SPARKLE_ED_PRIVATE_KEY --repo "$REPO"
gh secret list --repo "$REPO"
