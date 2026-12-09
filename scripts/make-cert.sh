#!/bin/bash
# 최초 1회: 릴리스 코드 서명용 자체 서명 인증서 "AgentBar Release Signing" 을 .p12 파일로 만든다.
#   ~/.agentbar-release/agentbar-release-signing.p12   인증서 + 개인 키
#   ~/.agentbar-release/p12-password.txt               .p12 암호
# 키체인에는 아무것도 가져오지 않고 신뢰 설정도 하지 않는다 (암호 창 없음). release-sparkle.sh 와 CI 가
# 임시 키체인에 가져와 서명한다. 이미 있으면 새로 만들지 않는다: 인증서가 바뀌면 지정 요구사항(DR)이 바뀌어
# 업데이트 후 키체인 "항상 허용" 을 다시 묻는다. 백업(WoojinByun/keys 의 agentbar/)에서 복원하세요.
# 만든 뒤 scripts/set-release-secrets.sh 로 GitHub 시크릿에 올린다.
set -euo pipefail

NAME="AgentBar Release Signing"
DIR="${AGENTBAR_RELEASE_DIR:-$HOME/.agentbar-release}"
P12="$DIR/agentbar-release-signing.p12"
PASSWORD_FILE="$DIR/p12-password.txt"
OPENSSL=/usr/bin/openssl # LibreSSL: security import 가 읽는 legacy p12 형식으로 만든다

if [ -f "$P12" ]; then
    echo "이미 있습니다: $P12 (새로 만들지 않습니다)"
    exit 0
fi

umask 077
mkdir -p "$DIR"
chmod 700 "$DIR"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<CNF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $NAME
[ ext ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 7300 \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null
uuidgen | tr -d '\n' > "$PASSWORD_FILE"
"$OPENSSL" pkcs12 -export -name "$NAME" \
    -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$P12" -passout "file:$PASSWORD_FILE"
cp "$WORK/cert.pem" "$DIR/cert.pem"
chmod 600 "$P12" "$PASSWORD_FILE" "$DIR/cert.pem"

echo "만들었습니다: $P12"
"$OPENSSL" x509 -in "$DIR/cert.pem" -noout -subject -enddate -fingerprint -sha1
echo "백업하고(WoojinByun/keys 의 agentbar/) scripts/set-release-secrets.sh 로 GitHub 시크릿에 올리세요."
