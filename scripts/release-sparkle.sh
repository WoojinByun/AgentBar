#!/bin/bash
# Sparkle 업데이트 릴리스 준비: Release 빌드 · 서명 · zip · appcast.xml 생성.
# GitHub 에는 아무것도 올리지 않는다. 마지막에 태그 · 릴리스 생성 명령을 출력한다.
#
# 사용법: scripts/release-sparkle.sh X.Y[.Z]       (예: scripts/release-sparkle.sh 0.6)
#
# 환경 변수:
#   SIGN_IDENTITY       코드 서명 인증서 이름 (기본 "AgentBar Local Signing", scripts/make-cert.sh 로 생성).
#                       모든 릴리스에 같은 인증서를 써야 업데이트 후에도 키체인 "항상 허용" 이 유지된다.
#                       "Developer ID Application" 이면 Hardened Runtime 을 켠 채로 빌드한다 (공증은 별도).
#   SPARKLE_KEY_ACCOUNT 키체인의 EdDSA 키 계정 이름 (기본 "AgentBar", scripts/sparkle-keys.sh 로 생성)
#   ALLOW_NON_MAIN=1    테스트 전용. main 브랜치 · 깨끗한 작업 트리 · HEAD == origin/main 검사를 건너뛴다.
#   SPARKLE_ED_KEY_FILE 테스트 전용. 키체인 대신 이 파일의 EdDSA 개인 키로 서명한다 (ALLOW_NON_MAIN=1 필요).
#                       Info.plist 공개 키와 맞지 않으므로 이렇게 만든 appcast 는 배포하면 안 된다.
#   SPARKLE_TEST_PUBLIC_KEY 테스트 전용. SPARKLE_ED_KEY_FILE 의 공개 키. 빌드된 앱의 SUPublicEDKey 를 이것으로
#                       바꾸고 다시 서명해 generate_appcast 가 서명하도록 한다.
#
# EdDSA 개인 키는 로그인 키체인에 있는 것을 generate_appcast 가 직접 읽는다 (키체인 접근 허용 창이 뜰 수 있다).
# 이 스크립트는 개인 키를 내보내거나 출력하지 않는다.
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

ALLOW_NON_MAIN="${ALLOW_NON_MAIN:-0}"
ED_KEY_FILE="${SPARKLE_ED_KEY_FILE:-}"
if [ -n "$ED_KEY_FILE" ] && [ "$ALLOW_NON_MAIN" != "1" ]; then
    fail "SPARKLE_ED_KEY_FILE 은 테스트 전용이라 ALLOW_NON_MAIN=1 과 함께만 쓸 수 있습니다."
fi
TEST_PUBLIC_KEY="${SPARKLE_TEST_PUBLIC_KEY:-}"
if [ -n "$TEST_PUBLIC_KEY" ] && [ -z "$ED_KEY_FILE" ]; then
    fail "SPARKLE_TEST_PUBLIC_KEY 는 SPARKLE_ED_KEY_FILE 과 함께만 쓸 수 있습니다."
fi

TAG="v$VERSION"
REPO="WoojinByun/AgentBar"
FEED_URL="https://github.com/$REPO/releases/latest/download/appcast.xml"
DOWNLOAD_PREFIX="https://github.com/$REPO/releases/download/$TAG/"
IDENTITY="${SIGN_IDENTITY:-AgentBar Local Signing}"
KEY_ACCOUNT="${SPARKLE_KEY_ACCOUNT:-AgentBar}"
DERIVED_DATA="build/release-dd"
OUT="build/sparkle-release"
ZIP_NAME="AgentBar-$VERSION.zip"
NOTES_SOURCE="docs/release-notes/$TAG.md"
APPCAST_TIMEOUT=120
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
    BRANCH="$(git symbolic-ref --quiet --short HEAD || true)"
    if [ "$BRANCH" != "main" ]; then
        fail "릴리스는 main 브랜치에서만 할 수 있습니다 (현재: '${BRANCH:-detached HEAD}').
       빌드 번호(CFBundleVersion = git rev-list --count HEAD)는 main 에서만 단조 증가합니다."
    fi
    if ! git diff --quiet || ! git diff --cached --quiet; then
        fail "커밋하지 않은 변경이 있습니다. 커밋하거나 되돌린 뒤 다시 실행하세요."
    fi
    echo "==> origin 에서 최신 정보 가져오는 중 (git fetch)"
    git fetch origin --tags --quiet || fail "git fetch origin 이 실패했습니다."
    HEAD_SHA="$(git rev-parse HEAD)"
    ORIGIN_SHA="$(git rev-parse --verify --quiet origin/main || true)"
    if [ "$HEAD_SHA" != "$ORIGIN_SHA" ]; then
        fail "HEAD($HEAD_SHA) 가 origin/main(${ORIGIN_SHA:-없음}) 과 다릅니다. push 또는 pull 이 필요합니다."
    fi
fi

if git rev-parse --verify --quiet "refs/tags/$TAG" >/dev/null; then
    fail "태그 $TAG 가 로컬에 이미 있습니다. 더 높은 버전을 지정하세요."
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
else
    echo "warning: gh 에 로그인되어 있지 않아 기존 릴리스와 appcast 를 확인하지 않습니다." >&2
fi

# 기존 태그 중 가장 높은 버전보다 커야 한다
HIGHEST=""
while IFS= read -r tag; do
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

if [ "$IDENTITY" = "-" ]; then
    fail "릴리스는 ad-hoc 서명(SIGN_IDENTITY=-)으로 할 수 없습니다. 'AgentBar Local Signing' 인증서를 쓰세요."
fi
if ! security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\""; then
    fail "코드 서명 인증서 '$IDENTITY' 가 키체인에 없습니다. 먼저 scripts/make-cert.sh 를 실행하세요.
       이전 릴리스와 같은 인증서를 써야 합니다 (백업이 있으면 복원)."
fi

HARDENED_RUNTIME=NO
if [[ "$IDENTITY" == "Developer ID Application"* ]]; then
    # 공증용. 자체 서명 인증서에서는 Team ID 가 없어 library validation 이 Sparkle 로딩을 막을 수 있어 끈다 (Paster 와 같음).
    HARDENED_RUNTIME=YES
fi

BIN="$(RELEASE_DERIVED_DATA="$DERIVED_DATA" ./scripts/sparkle-tools.sh)"

# 공개 키 확인: 키체인의 키와 Info.plist 의 SUPublicEDKey 가 같아야 한다
PLIST_KEY="$("$PLIST_BUDDY" -c 'Print :SUPublicEDKey' AgentBar/Info.plist)"
if [ -z "$ED_KEY_FILE" ]; then
    KEYCHAIN_KEY="$("$BIN/generate_keys" --account "$KEY_ACCOUNT" -p 2>/dev/null | tr -d '[:space:]' || true)"
    [ -n "$KEYCHAIN_KEY" ] || fail "키체인에 '$KEY_ACCOUNT' EdDSA 키가 없습니다. scripts/sparkle-keys.sh 를 실행하세요 (백업이 있으면 -f 로 가져오기)."
    [ "$KEYCHAIN_KEY" = "$PLIST_KEY" ] ||
        fail "키체인 공개 키($KEYCHAIN_KEY) 가 Info.plist SUPublicEDKey($PLIST_KEY) 와 다릅니다."
fi

# 2. Release 빌드 (빌드 번호 = main 의 커밋 수, 단조 증가)
BUILD_NUMBER="$(git rev-list --count HEAD)"
echo "==> Release 빌드: $VERSION (빌드 $BUILD_NUMBER, 서명 '$IDENTITY', Hardened Runtime $HARDENED_RUNTIME)"
xcodebuild build \
    -project AgentBar.xcodeproj \
    -scheme AgentBar \
    -configuration Release \
    -derivedDataPath "$DERIVED_DATA" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$IDENTITY" \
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
if [ -n "$TEST_PUBLIC_KEY" ]; then
    echo "warning: 테스트 공개 키로 SUPublicEDKey 를 바꾸고 다시 서명합니다 (게시 금지)." >&2
    "$PLIST_BUDDY" -c "Set :SUPublicEDKey $TEST_PUBLIC_KEY" "$INFO"
    codesign --force --sign "$IDENTITY" --preserve-metadata=entitlements,requirements,flags "$APP"
fi
codesign --verify --deep --strict "$APP" || fail "빌드된 앱의 서명이 유효하지 않습니다."

# 3. zip
rm -rf "$OUT"
mkdir -p "$OUT"
ZIP="$OUT/$ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
VERIFY_DIR="$(mktemp -d)"
trap 'rm -rf "$VERIFY_DIR"' EXIT
ditto -x -k "$ZIP" "$VERIFY_DIR"
codesign --verify --deep --strict "$VERIFY_DIR/AgentBar.app" || fail "zip 에서 푼 AgentBar.app 의 서명이 유효하지 않습니다."

# 4. 릴리스 노트: docs/release-notes/vX.Y.md 가 있으면 그것, 없으면 직전 태그 이후 커밋 제목.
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

# 5. 직전 릴리스의 appcast.xml 을 이어 붙인다 (이력 유지). 이전 항목의 URL 은 각자의 릴리스 zip 을 가리킨다.
if [ "$HAVE_GH" = "1" ] && [ -n "$LATEST_RELEASE" ]; then
    if gh release view "$LATEST_RELEASE" --repo "$REPO" --json assets --jq '.assets[].name' | grep -qx appcast.xml; then
        echo "==> 이전 appcast.xml 내려받는 중 ($LATEST_RELEASE)"
        gh release download "$LATEST_RELEASE" --repo "$REPO" --pattern appcast.xml --dir "$OUT" ||
            fail "$LATEST_RELEASE 의 appcast.xml 을 내려받지 못했습니다."
    else
        echo "note: $LATEST_RELEASE 에 appcast.xml 이 없어 새 appcast 를 만듭니다."
    fi
fi

# 6. appcast 생성 + EdDSA 서명
echo "==> generate_appcast"
KEY_ARGS=(--account "$KEY_ACCOUNT")
if [ -n "$ED_KEY_FILE" ]; then
    KEY_ARGS=(--ed-key-file "$ED_KEY_FILE")
fi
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
       키체인 접근 허용 창이 떠 있다면 로그인 암호를 입력하고 '항상 허용' 을 누른 뒤 다시 실행하세요."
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
grep -q 'sparkle:edSignature="' <<< "$ITEM" || fail "appcast 항목에 sparkle:edSignature 가 없습니다."
grep -qF "<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>" <<< "$ITEM" ||
    fail "appcast 항목의 shortVersionString 이 $VERSION 이 아닙니다."

# 7. 요약과 게시 명령 (실행하지 않는다)
ZIP_SIZE="$(stat -f %z "$ZIP")"
ZIP_SHA="$(shasum -a 256 "$ZIP" | awk '{ print $1 }')"
ITEM_COUNT="$(grep -c '<item>' "$APPCAST" || true)"
cat <<SUMMARY

================ 릴리스 준비 완료 ================
버전          $VERSION ($TAG)
빌드 번호     $BUILD_NUMBER
커밋          $(git rev-parse HEAD)
zip           $ZIP ($ZIP_SIZE bytes)
SHA-256       $ZIP_SHA
appcast       $APPCAST (항목 $ITEM_COUNT 개, 이전 릴리스: ${LATEST_RELEASE:-없음})
---------------- 새 appcast 항목 ----------------
$ITEM
---------------- 릴리스 노트 ($NOTES) ----------------
$(cat "$NOTES")
==================================================

게시하려면 (공개 저장소에 바로 올라갑니다):

  gh release create $TAG \\
    "$ZIP" "$APPCAST" \\
    --repo $REPO \\
    --target $(git rev-parse HEAD) \\
    --title "AgentBar $VERSION" \\
    --notes-file "$NOTES" \\
    --latest

게시 후 2~3분 기다린 뒤 설치된 앱에서 "Check for Updates…" 를 누르세요
(GitHub 가 releases/latest/download 리디렉션을 잠시 캐시합니다).
SUMMARY
if [ -n "$ED_KEY_FILE" ]; then
    echo "warning: 테스트 키(SPARKLE_ED_KEY_FILE)로 서명했습니다. 이 결과물은 게시하면 안 됩니다." >&2
fi
