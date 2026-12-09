#!/bin/bash
# Sparkle 업데이트 릴리스: Release 빌드 · 서명 · zip · appcast.xml 생성 (+ 선택적으로 GitHub 릴리스 게시).
#
# 기본 릴리스 경로는 GitHub Actions(.github/workflows/release.yml) 다: 태그 vX.Y 를 push 하면 CI 가 이 스크립트를
# RELEASE_FROM_TAG=1 PUBLISH=1 로 실행한다. 로컬 실행은 CI 를 쓸 수 없을 때의 대체 경로이며, CI 와 같은 인증서
# · 같은 EdDSA 키 파일을 쓴다 (키체인에 신뢰 설정을 추가하거나 개인 키를 내보낼 필요가 없다).
#
# 사용법: scripts/release-sparkle.sh X.Y[.Z]       (예: scripts/release-sparkle.sh 0.6)
#
# 환경 변수:
#   SIGN_P12            코드 서명 인증서 .p12 (기본 ~/.agentbar-release/agentbar-release-signing.p12,
#                       "AgentBar Release Signing", scripts/make-cert.sh 로 생성). 임시 키체인에 가져와 서명하고 지운다.
#                       모든 릴리스에 같은 인증서를 써야 업데이트 후에도 키체인 "항상 허용" 이 유지된다.
#   SIGN_P12_PASSWORD_FILE  .p12 암호 파일 (기본 ~/.agentbar-release/p12-password.txt)
#   SIGN_IDENTITY       SIGN_P12 가 없을 때만: 로그인 키체인의 인증서 이름 (예: "Developer ID Application: ...").
#                       "Developer ID Application" 이면 Hardened Runtime 을 켠다 (공증은 별도).
#   SPARKLE_ED_KEY_FILE EdDSA 개인 키 파일 (기본 ~/.agentbar-release/sparkle-ed25519-private.key,
#                       scripts/sparkle-keys.sh 로 생성). 공개 키가 Info.plist SUPublicEDKey 와 같아야 한다.
#                       파일이 없으면 로그인 키체인 계정 SPARKLE_KEY_ACCOUNT(기본 "AgentBar")의 키를 쓴다.
#   RELEASE_FROM_TAG=1  CI 용. 브랜치 대신 태그 vX.Y 가 HEAD 를 가리키고 origin/main 에 포함되는지 확인한다.
#   PUBLISH=1           마지막에 gh release create 로 게시한다 (공개 저장소에 바로 올라간다).
#   ALLOW_NON_MAIN=1    테스트 전용. main 브랜치 · 깨끗한 작업 트리 · HEAD == origin/main 검사를 건너뛴다. PUBLISH 불가.
#   SPARKLE_TEST_PUBLIC_KEY 테스트 전용. SPARKLE_ED_KEY_FILE 의 공개 키가 Info.plist 와 다를 때 빌드된 앱의
#                       SUPublicEDKey 를 이것으로 바꾼다 (ALLOW_NON_MAIN=1 필요, 게시 금지).
#
# 개인 키와 암호는 출력하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
    echo "error: $*" >&2
    exit 1
}

# 0. 인자 · 버전 형식
[ $# -eq 1 ] || fail "사용법: $0 X.Y[.Z] (예: $0 0.6)"
VERSION="$1"
VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    fail "버전은 x.y 또는 x.y.z 형식이어야 합니다. 받은 값: '$1'"
fi

RELEASE_KEYS_DIR="${AGENTBAR_RELEASE_DIR:-$HOME/.agentbar-release}"
ALLOW_NON_MAIN="${ALLOW_NON_MAIN:-0}"
RELEASE_FROM_TAG="${RELEASE_FROM_TAG:-0}"
PUBLISH="${PUBLISH:-0}"
SIGN_P12="${SIGN_P12:-$RELEASE_KEYS_DIR/agentbar-release-signing.p12}"
SIGN_P12_PASSWORD_FILE="${SIGN_P12_PASSWORD_FILE:-$RELEASE_KEYS_DIR/p12-password.txt}"
ED_KEY_FILE="${SPARKLE_ED_KEY_FILE:-$RELEASE_KEYS_DIR/sparkle-ed25519-private.key}"
[ -f "$ED_KEY_FILE" ] || ED_KEY_FILE=""
TEST_PUBLIC_KEY="${SPARKLE_TEST_PUBLIC_KEY:-}"
if [ -n "$TEST_PUBLIC_KEY" ] && { [ "$ALLOW_NON_MAIN" != "1" ] || [ -z "$ED_KEY_FILE" ]; }; then
    fail "SPARKLE_TEST_PUBLIC_KEY 는 ALLOW_NON_MAIN=1 · SPARKLE_ED_KEY_FILE 과 함께만 쓸 수 있습니다."
fi
if [ "$PUBLISH" = "1" ] && { [ "$ALLOW_NON_MAIN" = "1" ] || [ -n "$TEST_PUBLIC_KEY" ]; }; then
    fail "PUBLISH=1 은 ALLOW_NON_MAIN · SPARKLE_TEST_PUBLIC_KEY 와 함께 쓸 수 없습니다."
fi

TAG="v$VERSION"
REPO="WoojinByun/AgentBar"
FEED_URL="https://github.com/$REPO/releases/latest/download/appcast.xml"
DOWNLOAD_PREFIX="https://github.com/$REPO/releases/download/$TAG/"
KEY_ACCOUNT="${SPARKLE_KEY_ACCOUNT:-AgentBar}"
DERIVED_DATA="build/release-dd"
OUT="build/sparkle-release"
ZIP_NAME="AgentBar-$VERSION.zip"
NOTES_SOURCE="docs/release-notes/$TAG.md"
APPCAST_TIMEOUT=300
PLIST_BUDDY=/usr/libexec/PlistBuddy

# x.y[.z] 두 개를 숫자로 비교: $1 > $2 이면 참 (빠진 자리는 0)
version_gt() {
    local a b i x y
    IFS=. read -r -a a <<< "$1"
    IFS=. read -r -a b <<< "$2"
    for i in 0 1 2; do
        x="${a[i]:-0}"
        y="${b[i]:-0}"
        if ((10#$x > 10#$y)); then return 0; fi
        if ((10#$x < 10#$y)); then return 1; fi
    done
    return 1
}

# 1. 안전장치 (빌드 전에 전부 확인)
if [ "$ALLOW_NON_MAIN" = "1" ]; then
    echo "warning: ALLOW_NON_MAIN=1 (테스트 전용): 브랜치 · 작업 트리 · origin/main 검사를 건너뜁니다." >&2
else
    if ! git diff --quiet || ! git diff --cached --quiet; then
        fail "커밋하지 않은 변경이 있습니다. 커밋하거나 되돌린 뒤 다시 실행하세요."
    fi
    echo "==> origin 에서 최신 정보 가져오는 중 (git fetch)"
    git fetch origin --tags --quiet || fail "git fetch origin 이 실패했습니다."
    git fetch origin main --quiet || fail "git fetch origin main 이 실패했습니다."
    HEAD_SHA="$(git rev-parse HEAD)"
    if [ "$RELEASE_FROM_TAG" = "1" ]; then
        TAG_SHA="$(git rev-parse --verify --quiet "refs/tags/$TAG^{commit}" || true)"
        [ "$TAG_SHA" = "$HEAD_SHA" ] || fail "태그 $TAG(${TAG_SHA:-없음}) 가 HEAD($HEAD_SHA) 를 가리키지 않습니다."
        git merge-base --is-ancestor "$HEAD_SHA" origin/main ||
            fail "$TAG 커밋이 origin/main 에 없습니다. main 에 push 한 커밋에만 태그를 다세요.
       빌드 번호(CFBundleVersion = git rev-list --count HEAD)는 main 에서만 단조 증가합니다."
    else
        BRANCH="$(git symbolic-ref --quiet --short HEAD || true)"
        if [ "$BRANCH" != "main" ]; then
            fail "릴리스는 main 브랜치에서만 할 수 있습니다 (현재: '${BRANCH:-detached HEAD}').
       빌드 번호(CFBundleVersion = git rev-list --count HEAD)는 main 에서만 단조 증가합니다."
        fi
        ORIGIN_SHA="$(git rev-parse --verify --quiet origin/main || true)"
        if [ "$HEAD_SHA" != "$ORIGIN_SHA" ]; then
            fail "HEAD($HEAD_SHA) 가 origin/main(${ORIGIN_SHA:-없음}) 과 다릅니다. push 또는 pull 이 필요합니다."
        fi
        if git rev-parse --verify --quiet "refs/tags/$TAG" >/dev/null; then
            fail "태그 $TAG 가 이미 있습니다. 태그를 push 해 CI 로 릴리스하거나 더 높은 버전을 지정하세요."
        fi
    fi
fi

HAVE_GH=0
LATEST_RELEASE=""
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    HAVE_GH=1
    if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
        fail "GitHub 에 $TAG 릴리스가 이미 있습니다."
    fi
    LATEST_RELEASE="$(gh release list --repo "$REPO" --limit 1 --exclude-drafts --exclude-pre-releases \
        --json tagName --jq '.[0].tagName // ""')" || fail "GitHub 릴리스 목록을 가져오지 못했습니다."
elif [ "$PUBLISH" = "1" ]; then
    fail "PUBLISH=1 에는 gh 로그인(GH_TOKEN)이 필요합니다."
else
    echo "warning: gh 에 로그인되어 있지 않아 기존 릴리스와 appcast 를 확인하지 않습니다." >&2
fi

# 기존 태그(이번 태그 제외) 중 가장 높은 버전보다 커야 한다
HIGHEST=""
while IFS= read -r tag; do
    [ "$tag" = "$TAG" ] && continue
    [[ "$tag" =~ ^v([0-9]+\.[0-9]+(\.[0-9]+)?)$ ]] || continue
    candidate="${BASH_REMATCH[1]}"
    if [ -z "$HIGHEST" ] || version_gt "$candidate" "$HIGHEST"; then
        HIGHEST="$candidate"
    fi
done < <(
    git tag -l 'v*'
    echo "$LATEST_RELEASE"
)
if [ -n "$HIGHEST" ] && ! version_gt "$VERSION" "$HIGHEST"; then
    fail "새 버전 $VERSION 이 기존 최신 태그 v$HIGHEST 보다 높아야 합니다."
fi

# 서명 인증서: p12 를 임시 키체인에 가져온다 (로그인 키체인은 건드리지 않는다)
WORK="$(mktemp -d)"
SIGN_KEYCHAIN=""
ORIGINAL_SEARCH_LIST=()
cleanup() {
    if [ ${#ORIGINAL_SEARCH_LIST[@]} -gt 0 ]; then
        security list-keychains -d user -s "${ORIGINAL_SEARCH_LIST[@]}" >/dev/null 2>&1 || true
    fi
    if [ -n "$SIGN_KEYCHAIN" ]; then
        security delete-keychain "$SIGN_KEYCHAIN" >/dev/null 2>&1 || true
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

if [ -f "$SIGN_P12" ]; then
    [ -f "$SIGN_P12_PASSWORD_FILE" ] || fail ".p12 암호 파일이 없습니다: $SIGN_P12_PASSWORD_FILE"
    SIGN_KEYCHAIN="$WORK/release-signing.keychain-db"
    KEYCHAIN_PASSWORD="$(uuidgen)"
    security create-keychain -p "$KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
    security set-keychain-settings -lut 3600 "$SIGN_KEYCHAIN"
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
    security import "$SIGN_P12" -k "$SIGN_KEYCHAIN" -P "$(tr -d '\r\n' < "$SIGN_P12_PASSWORD_FILE")" \
        -T /usr/bin/codesign >/dev/null || fail "$SIGN_P12 를 가져오지 못했습니다 (암호 확인)."
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" \
        "$SIGN_KEYCHAIN" >/dev/null
    # 자체 서명이라 "valid" 목록에는 없다 (CSSMERR_TP_NOT_TRUSTED). codesign 은 SHA-1 로 지정하면 서명한다.
    IDENTITY="$(security find-identity -p codesigning "$SIGN_KEYCHAIN" |
        awk '/^ *1\) / { print $2; exit }')"
    [ -n "$IDENTITY" ] || fail "$SIGN_P12 에 코드 서명 인증서가 없습니다."
    IDENTITY_LABEL="$(security find-identity -p codesigning "$SIGN_KEYCHAIN" | awk -F'"' '/^ *1\) / { print $2; exit }')"
    security find-identity -p codesigning "$SIGN_KEYCHAIN" | sed -n '1,4p'

    # 실제로 서명되는지 미리 확인한다. 로컬에서는 --keychain 만으로 되지만, CI(GitHub macOS 러너)에서는
    # 임시 키체인이 검색 목록에 없으면 codesign 이 "no identity found" 를 낸다.
    can_sign() {
        cp /usr/bin/true "$WORK/probe"
        codesign --force --sign "$IDENTITY" --keychain "$SIGN_KEYCHAIN" "$WORK/probe" >"$WORK/probe.log" 2>&1
    }
    if ! can_sign; then
        echo "note: codesign 이 임시 키체인의 인증서를 찾지 못했습니다 ($(tail -1 "$WORK/probe.log")). 검색 목록에 추가합니다."
        while IFS= read -r line; do
            line="${line#"${line%%[![:space:]]*}"}"
            line="${line#\"}"
            ORIGINAL_SEARCH_LIST+=("${line%\"}")
        done < <(security list-keychains -d user)
        security list-keychains -d user -s "$SIGN_KEYCHAIN" "${ORIGINAL_SEARCH_LIST[@]}"
        if ! can_sign && [ "${GITHUB_ACTIONS:-}" = "true" ]; then
            echo "note: 여전히 서명하지 못했습니다 ($(tail -1 "$WORK/probe.log")). CI 에서만 인증서를 코드 서명용으로 신뢰 설정합니다."
            security find-certificate -c "$IDENTITY_LABEL" -p "$SIGN_KEYCHAIN" > "$WORK/cert.pem"
            sudo security add-trusted-cert -d -r trustRoot -p codeSign -k "$SIGN_KEYCHAIN" "$WORK/cert.pem"
        fi
        can_sign || fail "codesign 이 인증서 $IDENTITY 로 서명하지 못했습니다: $(cat "$WORK/probe.log")"
    fi
else
    IDENTITY="${SIGN_IDENTITY:-}"
    [ -n "$IDENTITY" ] || fail "서명 인증서가 없습니다: $SIGN_P12 (scripts/make-cert.sh) 또는 SIGN_IDENTITY 를 지정하세요.
       이전 릴리스와 같은 인증서를 써야 합니다 (백업에서 복원)."
    [ "$IDENTITY" != "-" ] || fail "릴리스는 ad-hoc 서명(SIGN_IDENTITY=-)으로 할 수 없습니다."
    security find-identity -v -p codesigning | grep -qF "\"$IDENTITY" ||
        fail "코드 서명 인증서 '$IDENTITY' 가 로그인 키체인에 없습니다."
    IDENTITY_LABEL="$IDENTITY"
fi

HARDENED_RUNTIME=NO
if [[ "$IDENTITY_LABEL" == "Developer ID Application"* ]]; then
    # 공증용. 자체 서명 인증서에서는 Team ID 가 없어 library validation 이 Sparkle 로딩을 막을 수 있어 끈다 (Paster 와 같음).
    HARDENED_RUNTIME=YES
fi

BIN="$(RELEASE_DERIVED_DATA="$DERIVED_DATA" ./scripts/sparkle-tools.sh)"

# 공개 키 확인: 서명 키의 공개 키와 Info.plist 의 SUPublicEDKey 가 같아야 한다
PLIST_KEY="$("$PLIST_BUDDY" -c 'Print :SUPublicEDKey' AgentBar/Info.plist)"
if [ -n "$ED_KEY_FILE" ]; then
    SIGNING_PUBLIC_KEY="$(swift scripts/sparkle-ed.swift public-key "$ED_KEY_FILE")" ||
        fail "$ED_KEY_FILE 에서 공개 키를 만들지 못했습니다."
    KEY_ARGS=(--ed-key-file "$ED_KEY_FILE")
else
    SIGNING_PUBLIC_KEY="$("$BIN/generate_keys" --account "$KEY_ACCOUNT" -p 2>/dev/null | tr -d '[:space:]' || true)"
    [ -n "$SIGNING_PUBLIC_KEY" ] || fail "EdDSA 키가 없습니다: $RELEASE_KEYS_DIR/sparkle-ed25519-private.key 를 복원하거나 SPARKLE_ED_KEY_FILE 을 지정하세요."
    KEY_ARGS=(--account "$KEY_ACCOUNT")
fi
if [ "$SIGNING_PUBLIC_KEY" != "$PLIST_KEY" ]; then
    [ -n "$TEST_PUBLIC_KEY" ] && [ "$TEST_PUBLIC_KEY" = "$SIGNING_PUBLIC_KEY" ] ||
        fail "서명 키의 공개 키($SIGNING_PUBLIC_KEY) 가 Info.plist SUPublicEDKey($PLIST_KEY) 와 다릅니다."
fi

# 2. Release 빌드 (빌드 번호 = main 의 커밋 수, 단조 증가). xcodebuild 는 ad-hoc 으로 서명하고 3단계에서 다시 서명한다.
BUILD_NUMBER="$(git rev-list --count HEAD)"
echo "==> Release 빌드: $VERSION (빌드 $BUILD_NUMBER, 서명 '$IDENTITY_LABEL', Hardened Runtime $HARDENED_RUNTIME)"
xcodebuild build \
    -project AgentBar.xcodeproj \
    -scheme AgentBar \
    -configuration Release \
    -derivedDataPath "$DERIVED_DATA" \
    -destination 'generic/platform=macOS' \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY=- \
    DEVELOPMENT_TEAM= \
    ENABLE_HARDENED_RUNTIME="$HARDENED_RUNTIME" \
    -quiet

APP="$DERIVED_DATA/Build/Products/Release/AgentBar.app"
[ -d "$APP" ] || fail "빌드된 앱을 찾을 수 없습니다: $APP"
INFO="$APP/Contents/Info.plist"
[ "$("$PLIST_BUDDY" -c 'Print :CFBundleShortVersionString' "$INFO")" = "$VERSION" ] || fail "빌드된 앱의 버전이 $VERSION 이 아닙니다."
[ "$("$PLIST_BUDDY" -c 'Print :CFBundleVersion' "$INFO")" = "$BUILD_NUMBER" ] || fail "빌드된 앱의 빌드 번호가 $BUILD_NUMBER 가 아닙니다."
[ "$("$PLIST_BUDDY" -c 'Print :SUFeedURL' "$INFO")" = "$FEED_URL" ] || fail "빌드된 앱의 SUFeedURL 이 $FEED_URL 이 아닙니다."
[ -d "$APP/Contents/Frameworks/Sparkle.framework" ] || fail "Sparkle.framework 가 앱에 포함되지 않았습니다."
ARCHS="$(lipo -archs "$APP/Contents/MacOS/AgentBar")"
[[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || fail "유니버설 바이너리가 아닙니다 (아키텍처: $ARCHS)."
if [ -n "$TEST_PUBLIC_KEY" ]; then
    echo "warning: 테스트 공개 키로 SUPublicEDKey 를 바꿉니다 (게시 금지)." >&2
    "$PLIST_BUDDY" -c "Set :SUPublicEDKey $TEST_PUBLIC_KEY" "$INFO"
fi

# 3. 서명 (안쪽부터) + 확인
echo "==> 서명: $IDENTITY_LABEL"
HARDENED_RUNTIME="$HARDENED_RUNTIME" ./scripts/codesign-app.sh "$APP" "$IDENTITY" "$SIGN_KEYCHAIN" ||
    fail "앱 서명이 실패했습니다."
REQUIREMENT="$(codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => //p')"
[[ "$REQUIREMENT" == *"certificate leaf"* || "$REQUIREMENT" == *"anchor apple generic"* ]] ||
    fail "지정 요구사항(designated requirement)이 인증서 기반이 아닙니다: $REQUIREMENT"
echo "designated requirement: $REQUIREMENT"

# 4. zip
rm -rf "$OUT"
mkdir -p "$OUT"
ZIP="$OUT/$ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
VERIFY_DIR="$WORK/unzipped"
mkdir -p "$VERIFY_DIR"
ditto -x -k "$ZIP" "$VERIFY_DIR"
codesign --verify --deep --strict "$VERIFY_DIR/AgentBar.app" || fail "zip 에서 푼 AgentBar.app 의 서명이 유효하지 않습니다."

# 5. 릴리스 노트: docs/release-notes/vX.Y.md 가 있으면 그것, 없으면 직전 태그 이후 커밋 제목.
# zip 과 같은 이름의 .md 를 generate_appcast 가 읽어 appcast 항목에 넣는다.
NOTES="$OUT/AgentBar-$VERSION.md"
if [ -f "$NOTES_SOURCE" ]; then
    cp "$NOTES_SOURCE" "$NOTES"
else
    {
        echo "# AgentBar $VERSION"
        echo
        if [ -n "$HIGHEST" ] && git rev-parse --verify --quiet "refs/tags/v$HIGHEST" >/dev/null; then
            git log --no-merges --pretty='- %s' "v$HIGHEST..HEAD"
        else
            echo "- 첫 Sparkle 업데이트 릴리스"
        fi
    } > "$NOTES"
fi

# 6. 직전 릴리스의 appcast.xml 을 이어 붙인다 (이력 유지). 이전 항목의 URL 은 각자의 릴리스 zip 을 가리킨다.
if [ "$HAVE_GH" = "1" ] && [ -n "$LATEST_RELEASE" ]; then
    if gh release view "$LATEST_RELEASE" --repo "$REPO" --json assets --jq '.assets[].name' | grep -qx appcast.xml; then
        echo "==> 이전 appcast.xml 내려받는 중 ($LATEST_RELEASE)"
        gh release download "$LATEST_RELEASE" --repo "$REPO" --pattern appcast.xml --dir "$OUT" ||
            fail "$LATEST_RELEASE 의 appcast.xml 을 내려받지 못했습니다."
    else
        echo "note: $LATEST_RELEASE 에 appcast.xml 이 없어 새 appcast 를 만듭니다."
    fi
fi

# 7. appcast 생성 + EdDSA 서명
echo "==> generate_appcast"
APPCAST_STATUS=0
RUN=("$BIN/generate_appcast" "${KEY_ARGS[@]}"
    --download-url-prefix "$DOWNLOAD_PREFIX"
    --embed-release-notes
    --maximum-versions 0
    "$OUT")
if command -v timeout >/dev/null 2>&1; then
    timeout "$APPCAST_TIMEOUT" "${RUN[@]}" || APPCAST_STATUS=$?
else
    "${RUN[@]}" || APPCAST_STATUS=$?
fi
if [ "$APPCAST_STATUS" -eq 124 ]; then
    fail "generate_appcast 가 ${APPCAST_TIMEOUT}초 안에 끝나지 않았습니다.
       키체인 계정 키를 쓰는 경우 키체인 접근 허용 창이 떠 있는지 확인하세요."
elif [ "$APPCAST_STATUS" -ne 0 ]; then
    fail "generate_appcast 가 실패했습니다 (종료 코드 $APPCAST_STATUS)."
fi
APPCAST="$OUT/appcast.xml"
[ -f "$APPCAST" ] || fail "$APPCAST 가 만들어지지 않았습니다."

# 새 항목 검사
ITEM="$(awk -v build="$BUILD_NUMBER" '
    /<item>/ { buf = ""; inside = 1 }
    inside { buf = buf $0 "\n" }
    /<\/item>/ { inside = 0; if (buf ~ "<sparkle:version>" build "</sparkle:version>") printf "%s", buf }
' "$APPCAST")"
[ -n "$ITEM" ] || fail "appcast 에 빌드 $BUILD_NUMBER 항목이 없습니다."
grep -qF "url=\"$DOWNLOAD_PREFIX$ZIP_NAME\"" <<< "$ITEM" || fail "appcast 항목의 다운로드 URL 이 $DOWNLOAD_PREFIX$ZIP_NAME 이 아닙니다."
grep -qF "<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>" <<< "$ITEM" ||
    fail "appcast 항목의 shortVersionString 이 $VERSION 이 아닙니다."
ZIP_SIZE="$(stat -f %z "$ZIP")"
grep -qF "length=\"$ZIP_SIZE\"" <<< "$ITEM" || fail "appcast 항목의 length 가 zip 크기($ZIP_SIZE) 와 다릅니다."
ED_SIGNATURE="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<< "$ITEM" | head -1)"
[ -n "$ED_SIGNATURE" ] || fail "appcast 항목에 sparkle:edSignature 가 없습니다."
# 빌드된 앱이 실제로 쓸 공개 키로 zip 서명을 검증한다
swift scripts/sparkle-ed.swift verify "$ZIP" "$ED_SIGNATURE" "$("$PLIST_BUDDY" -c 'Print :SUPublicEDKey' "$INFO")" ||
    fail "appcast 의 edSignature 가 앱의 SUPublicEDKey 로 검증되지 않습니다."

# 8. 요약
ZIP_SHA="$(shasum -a 256 "$ZIP" | awk '{ print $1 }')"
ITEM_COUNT="$(grep -c '<item>' "$APPCAST" || true)"
cat <<SUMMARY

================ 릴리스 준비 완료 ================
버전          $VERSION ($TAG)
빌드 번호     $BUILD_NUMBER
커밋          $(git rev-parse HEAD)
서명          $IDENTITY_LABEL ($IDENTITY)
zip           $ZIP ($ZIP_SIZE bytes)
SHA-256       $ZIP_SHA
appcast       $APPCAST (항목 $ITEM_COUNT 개, 이전 릴리스: ${LATEST_RELEASE:-없음})
---------------- 새 appcast 항목 ----------------
$ITEM
---------------- 릴리스 노트 ($NOTES) ----------------
$(cat "$NOTES")
==================================================
SUMMARY

# 버전 없는 이름의 사본: 설치 안내가 releases/latest/download/AgentBar.zip 하나로 고정된다.
# appcast 생성 뒤에 OUT 밖에 만든다 (OUT 안에 두면 generate_appcast 가 항목을 하나 더 만든다).
STABLE_DIR="build/sparkle-release-stable"
rm -rf "$STABLE_DIR"
mkdir -p "$STABLE_DIR"
STABLE_ZIP="$STABLE_DIR/AgentBar.zip"
cp "$ZIP" "$STABLE_ZIP"

RELEASE_ARGS=("$TAG" "$ZIP" "$STABLE_ZIP" "$APPCAST"
    --repo "$REPO"
    --title "AgentBar $VERSION"
    --notes-file "$NOTES"
    --latest)
if [ "$RELEASE_FROM_TAG" = "1" ]; then
    RELEASE_ARGS+=(--verify-tag)
else
    RELEASE_ARGS+=(--target "$(git rev-parse HEAD)")
fi

if [ "$PUBLISH" = "1" ]; then
    echo "==> GitHub 릴리스 게시: $TAG"
    gh release create "${RELEASE_ARGS[@]}"
    echo "게시 완료: https://github.com/$REPO/releases/tag/$TAG"
else
    echo "게시하려면 (공개 저장소에 바로 올라갑니다):"
    echo
    printf '  gh release create'
    printf ' %q' "${RELEASE_ARGS[@]}"
    echo
fi
if [ -n "$TEST_PUBLIC_KEY" ]; then
    echo "warning: 테스트 공개 키로 만든 결과물입니다. 게시하면 안 됩니다." >&2
fi
