# AgentBar

<p align="center">
  <img src="docs/assets/agentbar-icon.svg" alt="AgentBar 아이콘" width="220" height="220" />
</p>

여러 AI 코딩 도구의 사용량을 한곳에서 확인하는 macOS 메뉴 막대 앱입니다.

이 저장소는 [scari/AgentBar](https://github.com/scari/AgentBar)를 수정한 [WoojinByun의 포크](https://github.com/WoojinByun/AgentBar)입니다. 아래 변경사항은 기본 브랜치인 **`main`**에 포함되어 있습니다. 이 버전과 설치 안내를 공유하려면 저장소 첫 화면의 링크를 전달하면 됩니다.

## 이 포크에서 달라진 점

- 로컬 세션 기록으로 사용량을 추정하지 않고, 새로고침할 때마다 인증된 Codex App Server에서 실제 한도 사용량을 조회합니다.
- 서버가 제공하는 한도 기간을 그대로 표시합니다. 주간 한도만 있는 계정은 불필요한 `5h` 행 없이 `7d`만 표시합니다.
- 사용 가능한 Codex 한도 초기화권(리셋권) 개수와 서버가 반환한 만료 시각을 보여줍니다. 조회만 수행하며, 초기화권을 사용하거나 모델 작업을 시작하지 않습니다.
- 조회에 실패하면 마지막으로 확인한 Codex 사용량이 오래된 값임을 명확히 표시합니다.
- `5h` 행에는 남은 시간 옆에 초기화 시각을 현지 시간대 기준 `MM/dd HH:mm` 형식으로 표시합니다.
- 상세 팝업 너비를 350pt로 조정하고, 앱 안의 Buy Me a Coffee 버튼을 제거했습니다.
- 상세 팝업은 바깥을 클릭하거나 다른 앱으로 포커스가 옮겨 가면 닫힙니다.
- 설정의 `Agent Colors`에서 서비스별 색을 직접 지정할 수 있습니다. `Reset`을 누르면 기본 색으로 돌아갑니다.
- Claude 계정을 여러 개 등록해 계정별로 따로 표시합니다(아래 [Claude 계정 여러 개 사용](#claude-multi-account) 참고).
- 사용량 막대에 흰색 1px 테두리를 그려 전체 대비 사용 비율이 바로 보입니다.

<p align="center">
  <img src="docs/assets/screenshot.png" alt="Claude 초기화 시각과 Codex 실제 사용량·초기화권을 표시하는 AgentBar 화면" />
</p>

이 포크의 실행 화면입니다. 사용량, 초기화권 개수, 만료 시각은 계정과 조회 시점에 따라 달라집니다.

초기화권은 서비스와 상관없이 종류마다 한 줄로 `<종류> ×<남은 개수> · ~<가장 이른 만료 시각>` 형식으로 표시합니다(예: Codex `전체 초기화 ×2 · ~03/09(화) 16:59`, Claude `전체 초기화 ×1`, `Fable 초기화 ×1`, `5시간 초기화 ×1`). Claude는 Claude 앱의 사용량 설정처럼 종류가 다른 초기화권을 합치지 않고 `전체 초기화`(주간 한도까지 모두 채움)를 먼저, 모델별 초기화를 그다음에 보여 줍니다. 남은 것이 없다고 확인되면 흐리게 `<종류> 없음`으로, 지금 쓸 수 없으면 짧은 이유(`· 일시 중지됨` 등)를 붙입니다. 줄에 마우스를 올리면 그 초기화가 무엇을 다시 채우는지 툴팁으로 보여 줍니다. (스크린숏은 이전 형식입니다.)

## 지원 서비스

| 서비스 | 데이터 출처 |
|---------|-----------|
| Claude Code | Claude Code statusline의 `rate_limits`(설치한 경우, 60초 이내) 또는 Anthropic OAuth API(키체인에 저장된 인증 정보) |
| OpenAI Codex | Codex App Server의 실제 사용량 및 사용 가능한 초기화권(ChatGPT 계정으로 로그인한 Codex CLI 필요) |
| Google Gemini | 로컬 로그(`~/.gemini/tmp/`) |
| GitHub Copilot | GitHub Copilot API(키체인에 저장된 PAT) |
| Cursor | Cursor API 및 로컬 SQLite 데이터베이스 |
| Z.ai | Z.ai 한도 API(키체인에 저장된 API 키) |

## 주요 기능

- 메뉴 막대에 서비스를 사용량순으로 정렬한 막대 표시(같은 서비스의 계정은 붙여서 이름순)
- 상세 팝업에서 서비스별 사용량 확인
- 에이전트 이벤트에 대한 데스크톱 알림(Claude 훅, Codex 감시 기능)
- 새로고침 주기 설정 및 서비스별 켜기·끄기
- 요금제·한도 설정 및 API 키 관리
- CESP 레지스트리를 통한 사운드 팩 지원
- 알림 전달 후 사용자 지정 알림음 재생, 재생 실패 시 기본 알림음 사용
- Sparkle 자동 업데이트(릴리스 빌드)

### 업데이트

GitHub Releases에서 받은 릴리스 빌드는 Sparkle이 주기적으로(기본 하루 한 번) 새 버전을 확인합니다. 새 버전이 있으면 Sparkle 창에서 `Install Update`(설치), `Remind Me Later`(나중에), `Skip This Version`(이 버전 건너뛰기) 중 하나를 고를 수 있습니다. 앱이 막 실행돼 초점이 있을 때가 아니면 창을 바로 띄우지 않고, 메뉴 막대 사용량 막대 오른쪽 위에 작은 점을 표시하고 상세 팝업 헤더에 `Update Available` 버튼을 보여 줍니다.

- 바로 업데이트하기: 상세 팝업 하단의 `Last updated` 오른쪽, `Quit` 옆 버튼으로 언제든 확인할 수 있습니다. 평소에는 `Check for Updates`, 새 버전이 확인되면 `Update to <버전>`, 이미 받아 둔 업데이트가 있으면 `Install & Relaunch`로 바뀌고, 누르면 Sparkle 창이 열립니다. Sparkle이 확인 중이거나 피드가 없는 개발 빌드에서는 비활성화됩니다.
- 자동 다운로드·설치: Sparkle 창에서 "자동으로 다운로드하고 설치"를 켜면(`SUAutomaticallyUpdate`) Sparkle이 업데이트를 조용히 받아 두고 앱이 종료될 때 설치합니다. 메뉴 막대 앱은 거의 종료되지 않으므로 받아 둔 업데이트도 메뉴 막대 점과 `Install & Relaunch` 버튼으로 알려 줍니다. 받아 둔 업데이트가 있으면 Sparkle은 다음 확인 간격을 1일로 둡니다(`SUScheduledImpatientCheckInterval`, 기본값은 1주).
- 나중에 업데이트하기: 설정 → Usage 탭 → `Updates`의 `Check for Updates…`(업데이트가 대기 중이면 `Install Update…`, 받아 둔 업데이트가 있으면 `Install & Relaunch…`)를 누르면 언제든 다시 확인할 수 있습니다. 직접 확인할 때는 Sparkle이 `Skip This Version`으로 건너뛴 버전도 다시 보여 줍니다(건너뛰기는 자동 확인에만 적용).
- `Automatically check for updates`로 자동 확인을 끄거나 켤 수 있습니다. 처음 실행할 때는 켜져 있습니다.
- 소스에서 직접 빌드한 Debug 빌드에는 업데이트 피드가 없어 업데이트를 확인하지 않습니다. 설정의 업데이트 항목이 비활성화되고 "Development build: no update feed."가 표시되는 것이 정상입니다.

자동 업데이트를 받으려면 [GitHub Releases 최신 버전](https://github.com/WoojinByun/AgentBar/releases/latest)의 `AgentBar.zip`(`AgentBar-<버전>.zip`과 같은 파일)을 한 번 직접 설치해야 합니다. 아래 "설치"의 소스 빌드나 Sparkle이 들어가기 전 버전에서는 자동으로 넘어오지 않습니다. 이후 버전은 Sparkle이 받아 설치합니다.

1. 실행 중인 AgentBar를 종료합니다.
2. zip을 받아 압축을 풀고 `AgentBar.app`을 `~/Applications`(또는 `/Applications`)에 넣습니다. 터미널로 하려면:

   ```sh
   curl -fL -o /tmp/AgentBar.zip https://github.com/WoojinByun/AgentBar/releases/latest/download/AgentBar.zip
   mkdir -p ~/Applications && rm -rf ~/Applications/AgentBar.app
   ditto -x -k /tmp/AgentBar.zip ~/Applications
   open ~/Applications/AgentBar.app
   ```

3. **Gatekeeper:** 앱은 자체 서명 인증서로 서명되어 있고 Apple 공증(notarize)을 받지 않았습니다. 브라우저로 받은 zip에는 격리(quarantine) 속성이 붙어 첫 실행이 "확인되지 않은 개발자"로 차단됩니다. 시스템 설정 → 개인정보 보호 및 보안 아래쪽의 "그래도 열기"를 누르거나(macOS 14 이하는 Finder에서 앱을 우클릭 → 열기도 가능), 터미널에서 `xattr -dr com.apple.quarantine ~/Applications/AgentBar.app`을 실행하세요. 한 번만 필요합니다. `curl`로 받은 파일에는 격리 속성이 붙지 않아 이 단계가 필요 없습니다. Sparkle로 받은 업데이트도 다시 묻지 않습니다.
4. 서명이 바뀌었으므로 Claude Code 키체인 항목(`Claude Code-credentials`) 접근을 물으면 로그인 암호를 입력하고 `항상 허용`을 누르세요. 이후 업데이트는 같은 인증서로 서명되므로 다시 묻지 않습니다.
5. 소스 빌드에서 `Launch at login`을 켜 두었다면 설치한 앱의 설정에서 한 번 껐다 켜서 로그인 항목이 설치한 앱을 가리키게 하세요.

<a id="claude-multi-account"></a>

## Claude 계정 여러 개 사용

Claude Code는 `CLAUDE_CONFIG_DIR`마다 로그인 정보를 따로 보관합니다. 기본 로그인은 키체인 항목 `Claude Code-credentials`에, 다른 설정 디렉터리의 로그인은 `Claude Code-credentials-<디렉터리 경로 SHA-256 앞 8자리>`에 저장됩니다. AgentBar는 등록한 계정마다 이 항목을 읽어 별도 행으로 표시합니다.

1. 터미널에서 새 설정 디렉터리로 Claude Code를 실행하고 두 번째 계정으로 로그인합니다.

   ```sh
   CLAUDE_CONFIG_DIR=~/.claude-2 claude
   # Claude Code 안에서 /login 으로 두 번째 계정에 로그인한 뒤 종료
   ```

2. AgentBar 설정의 Usage 탭 `Claude Code` 영역에서 `Add account`를 누르고, 디렉터리에 `~/.claude-2`를 입력합니다. `Label`에는 계정 별칭을 적습니다. 비워 두면 로그인한 이메일을 표시합니다.
3. 팝업에는 계정별 행이, 메뉴 막대에는 `CC`, `CC2` 막대가 나타납니다. 로그인 전이면 행에 `Not signed in` 안내가 표시됩니다.

디렉터리를 비워 둔 계정은 기존 기본 로그인(`~/.claude`)입니다. 사용 기록(History) 탭에는 첫 번째 계정만 기록합니다.

<a id="claude-statusline-feed"></a>

## Claude 사용량을 statusline에서 받기

Claude 사용량 API(`/api/oauth/usage`)는 요청 제한(HTTP 429)이 잦습니다. Claude Code는 statusline 명령에 API 응답 헤더로 받은 `rate_limits`(`five_hour`·`seven_day`의 `used_percentage`, 초 단위 `resets_at`)를 넘겨주므로, AgentBar는 이 값을 우선 사용합니다.

- 설정 → Notifications 탭 `Agent Sources`의 `Install statusline feed`를 누르면 등록된 Claude 계정마다 `settings.json`의 `statusLine.command`를 AgentBar 래퍼(`~/Library/Application Support/AgentBar/claude-statusline/statusline-wrapper.sh`)로 바꿉니다. 바꾸기 전 파일은 `~/.agentbar/backups/<시각>/`에 백업하고, 원래 명령은 `originals/`에 저장해 같은 입력으로 계속 실행합니다(Orca 등 기존 statusline 유지). `settings.json`은 최상위 `statusLine` 값만 고치고 나머지(키 순서, 들여쓰기, 끝 줄바꿈)는 그대로 둡니다. `statusLine`이 없던 파일에는 마지막 항목 뒤에 같은 들여쓰기로 추가하며, `Remove`는 설치 전 내용을 바이트 단위로 되돌립니다. 파일을 이렇게 고칠 수 없으면(예: 중복 키) 전체를 정렬된 JSON으로 다시 씁니다.
- Claude Code 전체 화면(`tui: fullscreen`)에서는 출력이 없는 statusline 명령도 빈 줄 하나를 차지합니다. 기존 `statusLine`이 없던 경우 설치 후 입력란 아래에 빈 줄이 생길 수 있습니다(인라인 모드는 차이 없음).
- 래퍼는 payload를 `snapshots/<키>.json`에 저장합니다. 매 조회에서 해당 계정(`CLAUDE_CONFIG_DIR` 기준)의 스냅숏이 아래 조건을 모두 만족할 때만 API를 호출하지 않고, 아니면 기존 API 조회(캐시·백오프 포함)로 돌아갑니다.
  - 그 세션이 이 계정의 현재 로그인으로 실행 중: 세션 대화 기록(`transcript_path`)의 마지막 `credential_org`가 설정 디렉터리 `.claude.json`의 `oauthAccount.organizationUuid`와 같아야 합니다. 어느 쪽이든 알 수 없으면 쓰지 않습니다.
  - 값이 최신: 세션(하위 에이전트 기록 포함)의 마지막 API 응답이 60초 이내여야 합니다. 유휴 세션도 statusline을 다시 그리므로 수신 시각만으로는 판단하지 않습니다.
  - 스냅숏에 없는 기간(예: `five_hour`)의 캐시가 아직 유효하면 출처가 섞이지 않도록 API 경로를 씁니다.
- 다른 도구가 `statusLine`을 다시 덮어쓰면 같은 화면의 상태 행에 `replaced`로 표시됩니다. `Remove`를 누르면 원래 `statusLine`을 복원합니다.

<a id="install"></a>

## 설치

아래 절차에 따라 이 포크의 소스를 직접 빌드합니다. **원본 저장소의 DMG에는 이 포크의 변경사항이 포함되어 있지 않습니다.** 이 안내로 만드는 앱은 로컬 임시 서명(ad-hoc)이 적용된 앱이며, Apple 공증을 받은 배포본은 아닙니다. 유료 Apple Developer 계정은 필요하지 않습니다.

### 1. 준비사항

- AgentBar 실행에는 macOS 13 이상이 필요합니다. 사용하는 Xcode 버전에 따라 더 최신 macOS가 필요할 수 있습니다.
- Swift 6을 지원하는 정식 Xcode를 Mac App Store 또는 [Apple 개발자 다운로드](https://developer.apple.com/download/all/)에서 설치합니다. 이 안내는 macOS 15.7.4와 Xcode 16.3에서 검증했습니다. Command Line Tools만 설치한 환경에서는 빌드할 수 없습니다.
- Codex 사용량을 보려면 ChatGPT 계정으로 로그인한 Codex CLI가 필요합니다(4단계 참고).

Xcode를 한 번 실행해 이용 약관 동의와 추가 구성요소 설치를 마친 뒤, 터미널에서 선택된 개발 도구 경로를 확인합니다.

```sh
xcode-select -p
xcodebuild -version
```

경로가 Xcode가 아닌 `/Library/Developer/CommandLineTools`로 나온다면 정식 Xcode 설치 경로를 선택합니다. 다른 위치에 설치했다면 경로를 바꿔 주세요.

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
```

Xcode 프로젝트 파일은 저장소에 포함되어 있으므로 설치를 위해 XcodeGen을 추가로 설치할 필요는 없습니다.

### 2. main 브랜치 복제 및 빌드

소스를 보관할 디렉터리에서 터미널을 열고 아래 명령을 실행합니다. 오류가 발생하면 다음 단계로 넘어가지 말고 먼저 해결해 주세요.

```sh
git clone --single-branch --branch main https://github.com/WoojinByun/AgentBar.git
cd AgentBar
xcodebuild build -project AgentBar.xcodeproj -scheme AgentBar -configuration Debug -derivedDataPath build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= -quiet
```

빌드된 앱은 `build/Build/Products/Debug/AgentBar.app`에 생성됩니다. 이후 명령도 복제한 저장소 디렉터리에서 실행합니다.

### 3. 설치 및 실행

관리자 권한이 필요 없는 사용자별 응용 프로그램 폴더(`~/Applications`)에 설치합니다. 기존 AgentBar가 실행 중이라면 먼저 종료해 주세요. 아래 명령은 이전 실행 인스턴스를 종료하고, 설치 위치에 기존 앱이 있으면 백업한 뒤 새 앱을 복사합니다.

```sh
(
set -e
test -x build/Build/Products/Debug/AgentBar.app/Contents/MacOS/AgentBar
pkill -x AgentBar || true
mkdir -p "$HOME/Applications"
if [ -e "$HOME/Applications/AgentBar.app" ]; then
    agentbar_backup_dir="$(mktemp -d "$HOME/Applications/AgentBar-backup.XXXXXX")"
    mv "$HOME/Applications/AgentBar.app" "$agentbar_backup_dir/AgentBar.app"
fi
ditto build/Build/Products/Debug/AgentBar.app "$HOME/Applications/AgentBar.app"
open -g "$HOME/Applications/AgentBar.app"
)
```

AgentBar는 메뉴 막대 앱이므로 일반 앱 창이 열리지 않습니다. 화면 상단의 사용량 막대를 누르면 상세 팝업이 열리고, 톱니바퀴 아이콘을 누르면 설정으로 이동합니다. 설정에서 사용하는 서비스만 켜고 나머지는 꺼 주세요.

`/Applications`에 원본 AgentBar가 별도로 설치되어 있다면 그 앱을 실행하지 않도록 주의하세요. 위의 정확한 경로로 실행하고, 기존 로그인 항목이 이전 설치본을 자동으로 실행하지 않는지도 확인해 주세요.

### 4. 계정 연결

**Codex**

이미 정상 동작하는 Codex CLI가 있다면 기존 설치를 그대로 사용하고 설치 명령은 건너뛰세요. 없다면 [공식 Codex CLI 설치 안내](https://developers.openai.com/codex/cli/)의 독립 실행형 설치 프로그램을 사용할 수 있습니다. Homebrew나 Node.js는 필요하지 않습니다.

```sh
curl -fsSL https://chatgpt.com/codex/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
```

API 키가 아닌, 사용량을 확인하려는 ChatGPT 계정으로 로그인합니다.

```sh
codex --version
codex login
codex login status
```

브라우저 로그인이 요청되면 완료해 주세요. `codex login status`에 원하는 ChatGPT 계정의 로그인 상태가 이미 표시된다면 다시 로그인할 필요는 없습니다. 연동은 Codex CLI `0.153.4`에서 검증했으며, App Server의 `account/rateLimits/read` 기능이 필요합니다. CLI는 최신 상태로 유지해 주세요.

AgentBar 설정에서 OpenAI Codex를 켜고 다음 새로고침을 기다립니다. 기존 CLI 로그인을 그대로 사용하므로 AgentBar에 토큰을 붙여 넣을 필요가 없습니다. 과거 로컬 Codex 세션 기록도 필요하지 않습니다. 화면의 백분율은 **이미 사용한 비율**입니다. 예를 들어 공식 대시보드에 66% 남음으로 표시되면 여기서는 34% 사용으로 표시됩니다. 초기화권 상세 정보는 서버가 해당 정보를 반환할 때만 나타납니다.

**Claude Code**

이 Mac에서 Claude Code에 한 번 로그인한 뒤, AgentBar 설정에서 Claude Code를 켭니다. AgentBar는 macOS 키체인에 저장된 기존 OAuth 인증 정보를 읽습니다. macOS가 키체인 접근 허용 여부를 물으면, AgentBar가 해당 인증 정보를 읽도록 허용하려는 경우 승인해 주세요.

다른 서비스는 설정에서 개별적으로 연결할 수 있습니다. Claude 또는 Codex 사용량만 확인한다면 다른 서비스 설정은 필요하지 않습니다.

### 기존 설치 업데이트

2단계에서 복제한 저장소 안에서 실행합니다.

```sh
git pull --ff-only origin main
xcodebuild build -project AgentBar.xcodeproj -scheme AgentBar -configuration Debug -derivedDataPath build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= -quiet
```

두 명령이 모두 성공하면 3단계를 다시 실행해 설치된 앱을 교체하고 재실행합니다. **빌드만 해서는 Applications에 설치된 앱이 업데이트되지 않습니다.** Git이 로컬 변경사항이나 브랜치 분기를 알리면 먼저 해결하세요. 업데이트를 위해 작업 내용을 무작정 버리지 마세요.

### 문제 해결

- **계속 이전 화면이 보일 때:** `git branch --show-current` 결과가 `main`인지 확인하고, 빌드·설치를 다시 한 뒤 `~/Applications/AgentBar.app`을 정확히 지정해 실행하세요. 팝업 하단의 빌드 커밋 해시를 `git rev-parse --short HEAD` 결과와 비교할 수 있습니다. 이전 `WoojinByun/AgentBar` 브랜치를 복제했다면 다른 상위 디렉터리에서 2단계에 따라 새로 복제하세요. 기존 복제본의 로컬 변경사항은 보관합니다.
- **`xcodebuild`가 Xcode를 요구하거나 Swift 컴파일 오류가 날 때:** 1단계를 확인하고 Swift 6을 지원하는 정식 Xcode를 사용하세요.
- **서명 과정에서 개발 팀을 요구할 때:** 서명 설정 3개가 포함된 위의 Debug 빌드 명령을 그대로 사용하세요. 릴리스 스크립트는 서명·공증 배포용이며 이 설치에는 필요하지 않습니다.
- **Codex 사용량을 조회할 수 없을 때:** `command -v codex`, `codex --version`, `codex login status`를 실행해 ChatGPT 로그인, 네트워크 연결, App Server 한도 조회를 지원하는 CLI 버전을 확인하세요. CLI를 설치하거나 업데이트한 뒤에는 AgentBar를 재실행하세요.
- **터미널에서는 Codex가 되는데 AgentBar에서는 안 될 때:** GUI 앱의 `PATH`는 터미널과 다를 수 있습니다. AgentBar는 `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, 표준 `~/.nvm/versions/node/*/bin` 설치 경로도 확인합니다. 별도 경로에 설치했다면 지원되는 설치 위치를 사용하세요.
- **Codex에 오래된 값이라는 경고가 표시될 때:** 최근 조회가 실패해 마지막 성공 시점의 값을 보여주는 것입니다. 현재 한도가 여전히 소진됐다는 뜻은 아닙니다. 로그인과 네트워크 연결을 확인한 뒤 다음 조회가 성공하는지 확인하세요.

<a id="build"></a>

## 개발용 빌드 및 테스트

개발 중에는 2단계와 같이 빌드한 뒤, 실행 중인 AgentBar를 종료하고 빌드 디렉터리의 앱을 직접 실행할 수 있습니다.

```sh
open -g build/Build/Products/Debug/AgentBar.app
```

저장소 루트에서 테스트를 실행합니다.

```sh
# Test (recommended: serial workers, no system keychain integration tests)
./scripts/test.sh

# Optional: run with system keychain integration test enabled
AGENTBAR_RUN_SYSTEM_KEYCHAIN_TESTS=1 ./scripts/test.sh
```

참고:

- `scripts/test.sh`는 macOS 보안 확인창이 반복해서 뜨는 것을 줄이기 위해 기본적으로 `-parallel-testing-enabled NO`와 작업자 수 `1`을 사용합니다.
- 시스템 키체인 통합 테스트는 기본적으로 제외되며, `AGENTBAR_RUN_SYSTEM_KEYCHAIN_TESTS=1`로 명시적으로 켤 수 있습니다.

## 릴리스 (메인테이너용)

앱은 `https://github.com/WoojinByun/AgentBar/releases/latest/download/appcast.xml`을 확인하고, `appcast.xml`의 EdDSA 서명을 `AgentBar/Info.plist`의 `SUPublicEDKey`로 검증합니다. 피드 주소는 Release 구성의 빌드 설정 `AGENTBAR_UPDATE_FEED_URL`에만 있고 Debug 구성은 비어 있습니다.

### 기본 경로: GitHub Actions

main에 push한 커밋에 태그를 달아 push하면 `.github/workflows/release.yml`이 빌드·서명·게시까지 합니다.

```sh
git tag v0.7 && git push origin v0.7
```

워크플로는 `scripts/release-sparkle.sh`를 `RELEASE_FROM_TAG=1 PUBLISH=1`로 실행합니다. 태그가 origin/main에 포함된 커밋인지 확인하고, 유니버설 Release 빌드(`MARKETING_VERSION`=태그 버전, `CURRENT_PROJECT_VERSION`=`git rev-list --count HEAD`), 인증서 서명, `AgentBar-<버전>.zip` 생성, 직전 릴리스의 `appcast.xml`에 새 항목 추가·EdDSA 서명, 서명 검증 뒤 `gh release create --latest`로 `AgentBar-<버전>.zip`, 같은 내용의 `AgentBar.zip`(설치 안내용 고정 이름), `appcast.xml`을 올립니다. Actions 탭에서 `Release` 워크플로를 `publish`를 끈 채 수동 실행하면 게시하지 않고 결과물만 워크플로 아티팩트로 받는 시험 실행이 됩니다. 릴리스 노트는 `docs/release-notes/v<버전>.md`가 있으면 그것을, 없으면 직전 태그 이후 커밋 제목을 씁니다.

워크플로가 쓰는 저장소 시크릿(`scripts/set-release-secrets.sh`로 올림):

| 시크릿 | 내용 |
|--------|------|
| `AGENTBAR_SIGNING_P12_BASE64` | 코드 서명 인증서 "AgentBar Release Signing"(자체 서명) `.p12`의 base64 |
| `AGENTBAR_SIGNING_P12_PASSWORD` | `.p12` 암호 |
| `AGENTBAR_SPARKLE_ED_PRIVATE_KEY` | Sparkle EdDSA 개인 키(32바이트 seed의 base64, `sign_update --ed-key-file` 형식) |

- 인증서는 임시 키체인에만 가져와 `codesign`으로 서명합니다. 자체 서명 인증서는 신뢰 설정 없이도 `codesign`이 받아 주므로(SHA-1로 지정) 키체인 신뢰 설정·암호 창이 필요 없습니다. xcodebuild는 ad-hoc으로 빌드하고 `scripts/codesign-app.sh`가 Sparkle 구성요소부터 안쪽→바깥쪽 순서로 다시 서명합니다.
- 서명의 지정 요구사항(designated requirement)은 `certificate leaf = H"<인증서 SHA-1>"`입니다. 모든 릴리스를 같은 인증서로 서명해야 업데이트 후에도 Claude Code 키체인 항목의 `항상 허용`이 유지됩니다.
- Sparkle은 `CFBundleVersion`(빌드 번호)으로 새 버전인지 판단합니다. 빌드 번호가 main의 커밋 수이므로 **main에는 squash merge 하지 말고** fast-forward나 merge commit으로만 합치세요. 커밋 수가 줄면 이미 설치된 앱이 새 릴리스를 업데이트로 인식하지 못합니다.
- 자체 서명 인증서로는 Hardened Runtime을 끄고 빌드합니다(Team ID가 없어 library validation이 Sparkle 로딩을 막을 수 있음). `SIGN_IDENTITY="Developer ID Application: …"`이면 켭니다. 공증 배포는 기존 `scripts/release.sh`를 참고하세요.
- 게시 후 2~3분 기다린 뒤 업데이트를 확인하세요. GitHub가 `releases/latest/download/appcast.xml` 리디렉션을 잠시 캐시합니다.

### 대체 경로: 로컬에서 릴리스

CI를 쓸 수 없을 때만 씁니다. CI와 **같은 인증서·같은 EdDSA 키 파일**을 `~/.agentbar-release/`에서 읽습니다(키체인 신뢰 설정이나 개인 키 내보내기 불필요).

```sh
./scripts/make-cert.sh     # 최초 1회: ~/.agentbar-release/agentbar-release-signing.p12 + p12-password.txt (이미 있으면 그대로)
./scripts/sparkle-keys.sh  # 최초 1회: ~/.agentbar-release/sparkle-ed25519-private.key, 공개 키를 Info.plist와 대조
./scripts/release-sparkle.sh 0.7            # main, 깨끗한 작업 트리, HEAD == origin/main, 태그가 아직 없을 때
PUBLISH=1 ./scripts/release-sparkle.sh 0.7  # 바로 게시까지
```

`PUBLISH=1`이 없으면 GitHub에 아무것도 올리지 않고 마지막에 `gh release create …` 명령을 출력합니다. 키 파일이 없으면 로그인 키체인 계정 `AgentBar`의 Sparkle 키를 씁니다. 키체인의 `AgentBar` 항목은 예전 키(`SUPublicEDKey`와 다름)이므로 쓰려면 먼저 새 키로 바꿔야 합니다(키체인 창이 뜰 수 있음).

```sh
security delete-generic-password -a AgentBar -s https://sparkle-project.org
build/release-dd/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account AgentBar -f ~/.agentbar-release/sparkle-ed25519-private.key
```

로그인 키체인의 "AgentBar Local Signing" 인증서(이전 `make-cert.sh`가 만든 것)는 릴리스에 쓰지 않습니다. 릴리스는 항상 "AgentBar Release Signing"으로 서명합니다.

> **백업:** 인증서 `.p12`·암호·Sparkle 개인 키는 비공개 저장소 `WoojinByun/keys`의 `agentbar/`에 있습니다(복원 방법은 그 저장소 README). 개인 키를 잃으면 기존 설치본에 업데이트를 배포할 수 없고, 인증서가 바뀌면 업데이트 후 키체인 접근 허용을 다시 묻습니다. 개인 키와 암호는 절대 이 저장소에 커밋하지 마세요.

## 원본 프로젝트 후원

AgentBar의 원작자는 [scari](https://github.com/scari)입니다. 아래 링크는 이 포크가 아닌 원본 프로젝트 제작자를 후원하는 링크입니다.

[![GitHub 후원](https://img.shields.io/badge/Sponsor-%E2%9D%A4-pink?style=for-the-badge&logo=github-sponsors)](https://github.com/sponsors/scari)
[![커피 후원](https://img.shields.io/badge/Buy%20Me%20A%20Coffee-%E2%98%95-orange?style=for-the-badge&logo=buy-me-a-coffee)](https://buymeacoffee.com/_scari)

## 라이선스

MIT 라이선스를 따릅니다. 자세한 내용은 [LICENSE](LICENSE)를 확인하세요.
