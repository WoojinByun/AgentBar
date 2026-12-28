# AgentBar 개발 기록

> 개발 기록 1–69는 [DEVLOG-archive.md](DEVLOG-archive.md)에 보관되어 있습니다.

## 개발 기록 117: 같은 서비스의 계정 행을 사용량이 아닌 이름순으로 고정

- **증상**: Claude 계정 `C1`·`C2`의 순서가 계속 뒤바뀌었습니다. 팝업에서 C2(71%)가 C1(30%) 위에 올라왔습니다.
- **원인**: `DetailPopoverView.sortedForDisplay`와 `StatusBarDisplayPlanner.rankedServices`가 모든 행을 사용률 → 서비스 순서 → `accountSortIndex`로 정렬해, 더 많이 쓴 계정이 위로 올라갔습니다.
- **수정**: 두 화면이 함께 쓰는 `UsageData.displayOrdered(_:)`를 추가했습니다. 서비스끼리는 기존처럼 가장 많이 쓴 행이 있는 서비스가 먼저(같으면 고정 서비스 순서)이고, 같은 서비스의 행은 항상 붙어 있으며 `accountLabel` 자연 정렬(대소문자 무시, `C2` < `C10`), 같으면 `accountSortIndex` 순서입니다. 이름이 없는 행은 `accountSortIndex` 위치를 유지합니다.
- **달라지는 점**: 메뉴 막대도 같은 서비스의 막대가 붙어 있으므로, 다른 서비스가 두 계정 사이의 사용률이어도 그 사이에 끼지 않습니다.
- **다른 변경사항**: README의 메뉴 막대 정렬 설명 갱신. `MARKETING_VERSION` 0.13.
- 추가한 테스트: `testSortedForDisplayOrdersAccountsByLabelRegardlessOfUsage`, `testSortedForDisplayComparesAccountLabelsNaturallyIgnoringCase`, `testSortedForDisplayKeepsServiceGroupTogether`, `testSortedForDisplayKeepsUnlabelledAccountAtItsPosition`, `testRanksAccountsByLabelAndKeepsServiceTogether`
- 화면 확인: 실행 중인 앱은 재실행하지 않았고 팝업과 메뉴 막대를 화면에서 확인하지 않았습니다. 빌드·테스트는 별도 derived data에서 했습니다.
- 기본 플랜 테스트 416개 중 415개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 116: Claude 전체 초기화와 Fable 초기화를 따로 표시

- **증상**: 12/22부터 Claude 계정에 12월 "전체 초기화" 1개가 새로 생겼는데, Claude 앱(설정 → 사용량 → 한도 초기화, "2개 사용 가능")은 `전체 초기화`(만료 12/25 16:59)와 `Fable 초기화`(만료 2027/03/09 16:59)를 따로 보여 주는 반면 AgentBar는 둘 다 `Fable 초기화`로 보여 줬습니다.
- **원인(실제 응답으로 확인)**: 두 계정의 `/api/oauth/usage?cedar_ember=1` 응답에 새 grant `full-reset-2612`("One full limit reset (December 2026)")가 있습니다. `clears`가 `five_hour`, `seven_day`, `seven_day_overage_included`, `seven_day_oauth_apps`, `seven_day_cowork`이고 `gives_back_weekly`는 false입니다. Fable 출시 grant들은 `clears`가 `five_hour`, `seven_day_overage_included`, `gives_back_weekly`가 true입니다. `type`은 모두 "full", `arm`은 모두 null이라 종류를 가르는 값은 `clears`뿐입니다. 개발 기록 113의 `ClaudeLimitResetKind`는 모델 한도(`seven_day_overage_included`)를 `seven_day`보다 먼저 보고 제목을 정해서 전체 초기화도 `Fable 초기화`가 됐고, 같은 제목(같은 행 id)의 두 줄이 생겼습니다.
- **수정**: `ClaudeLimitResetKind.Category`(`full`/`model`/`fiveHour`/`other`)를 두고 `seven_day`를 채우는 grant를 먼저 `전체 초기화`로 분류합니다(`five_hour` 없이 `seven_day`만 채우면 `주간 한도 초기화`). Claude Code 2.1.354의 `/limit-reset`은 이 종류를 "Weekly limits reset"이라 부르고, Claude 앱은 "전체 초기화"라 부릅니다. 행은 Claude 앱처럼 전체 초기화 → 모델 초기화 → 5시간 → 기타 순서이고, 같은 분류 안에서는 응답 순서를 따릅니다. 종류가 다른 grant는 합치지 않으며, 같은 종류(Fable 출시 grant 3개)만 개수를 합칩니다. "없음"은 그 종류의 grant가 있을 때만, grant가 하나도 없으면 기존처럼 `한도 초기화 없음` 한 줄입니다.
- **툴팁**: Claude 앱의 ⓘ 문구는 앱이 설치되어 있지 않아 읽지 못했습니다. 전체 초기화는 `clears`로 "5시간 한도와 주간 한도(Fable 포함)를 모두 다시 채웁니다."를 만듭니다(`ClaudeUsageProvider.fullResetDescription`). Fable 초기화는 기존 Claude 앱 문구를 그대로 씁니다.
- **다른 변경사항**: `LimitResetCredit.id`를 저장 속성으로 바꿔, 제목이 같은 서로 다른 종류(예: 한도 도달이 필요한 5시간 초기화)도 행 id가 겹치지 않게 했습니다(`5시간 초기화#2`). README 초기화권 설명 갱신. `MARKETING_VERSION` 0.12.
- **실제 표시**: C1 `전체 초기화 ×1 · ~12/25(금) 16:59`, `Fable 초기화 ×1 · ~03/09(화) 16:59` / C2 `전체 초기화 ×1 · ~12/25(금) 16:59`, `Fable 초기화 없음`. 12/25 이후 전체 초기화 행은 사라집니다.
- 추가한 테스트: `testLiveFullResetAndFableResetGetSeparateRows`(12/22 실제 응답, id 익명화), `testKindsSharingATitleKeepUniqueRowIDs`. 기존 테스트의 `주간 한도 초기화` 기대값을 `전체 초기화`로, 순서를 전체 초기화 먼저로 고쳤습니다.
- 화면 확인: 실행 중인 앱은 재실행하지 않았습니다. 빌드·테스트는 별도 derived data에서 했습니다.
- **릴리스 러너 변경**: v0.12 태그의 Release 워크플로가 `macos-latest`(arm64) 러너를 15분 동안 받지 못해 세 번 연속 취소됐습니다("not acquired by Runner … capacity constraints … macOS arm64"). Release와 Signing Guards를 Intel 러너 `macos-15-intel`로 옮기고, 설치된 Xcode 중 가장 새 버전(베타 제외)을 `xcode-select`로 고르는 단계를 넣었습니다. 유니버설 빌드라 호스트 아키텍처와 무관합니다. v0.12 태그는 그대로 두고 `workflow_dispatch`(publish=true)로 게시했습니다.
- 기본 플랜 테스트 411개 중 410개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 115: 업데이트 버튼을 작은 캡슐 버튼으로 바꿔 버전 옆(왼쪽)으로 이동

- **핵심 변경사항**: v0.10 하단에서 `Check for Updates`가 `Quit`과 같은 크기의 plain 텍스트라 버튼이 아니라 흩어진 글자처럼 보였습니다. 업데이트 버튼을 `Last updated` 아래 버전 줄 오른쪽(`v0.11 (N)  [↻ Check for Updates]`)으로 옮기고, 하나의 작은 캡슐 버튼으로 보이게 했습니다. `Quit`은 오른쪽에 혼자 남습니다.
- **모양**: `FooterUpdateButtonStyle`(`ButtonStyle`)이 caption2 글자 + SF Symbol 아이콘에 옅은 채움과 0.5pt 테두리를 가진 `Capsule`을 그립니다. 평소에는 secondary 색, 업데이트가 있거나 받아 둔 상태(`isPending`)에서는 강조색 채움이 더 진합니다. 비활성(확인 중·Debug 빌드)은 불투명도 0.45, 눌림은 채움이 진해집니다. 캡슐은 음수 세로 패딩으로 글자 줄 위아래 2pt만 넘치게 그려 하단 높이가 늘지 않습니다(처음 세로 패딩으로 만들었더니 팝업이 480pt 상한을 0.5pt 넘겨 기존 테스트가 잡아냈습니다).
- **상태별 표시**: `Check for Updates`(`arrow.triangle.2.circlepath`, secondary) / `Update to <버전>`·`Update Available`(`arrow.down.circle.fill`, 강조색) / `Install & Relaunch`(`arrow.down.circle.fill`, 강조색). 제목·툴팁·누르면 팝업을 닫고 Sparkle 확인을 실행하는 동작은 그대로입니다. 버튼은 `fixedSize`·`lineLimit(1)`이고 왼쪽 열은 낮은 우선순위라 오류 문구가 길어도 잘리거나 줄바꿈되지 않습니다.
- **다른 변경사항**: `UpdateAvailability.footerButtonSymbolName` 추가. `MARKETING_VERSION` 0.11(Sparkle은 `CFBundleVersion`=main 커밋 수로 비교하므로 216보다 커집니다).
- 추가한 테스트: `testFooterButtonSymbols`, `testFooterUpdateButtonStaysInLeftColumnWithoutChangingPopoverSize`(모든 업데이트 상태·긴 오류에서 팝업 너비·높이가 변하지 않음).
- 화면 확인: 실행 중인 앱은 재실행하지 않았습니다(설치본 v0.10이 새 버튼으로 v0.11을 받아 보는 것이 실사용 확인). 빌드·테스트는 별도 derived data에서 했습니다.
- 기본 플랜 테스트 409개 중 408개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 114: 팝업 하단에 업데이트 버튼 추가, 조용히 받아 둔 업데이트가 드러나지 않던 문제 수정

- **증상**: v0.9(빌드 215)가 12/16 06:43 UTC에 나왔는데 12/21까지 설치본이 v0.8(214)에 머물렀고, 메뉴 막대 점이나 `Update Available` 버튼도 보이지 않았습니다. `SULastCheckTime`은 12/17 03:34 UTC 이후 갱신되지 않았습니다.
- **원인(통합 로그·프로세스로 확인)**: 사용자가 Sparkle 창에서 자동 다운로드·설치를 켜 둬서 `SUAutomaticallyUpdate = 1`이었습니다. 12/17 12:34:16 KST(앱 실행 24시간 뒤)의 예약 확인은 `SPUAutomaticUpdateDriver`로 돌아 v0.9를 조용히 받고 설치 도구를 띄웠습니다. 로그에 `Autoupdate`(pid 70261)가 `~/Library/Caches/com.agentbar.app.sparkle/org.sparkle-project.Sparkle/Installation/bkROGTA3b/…9.zip`을 풀고 `OK: EdDSA signature is correct for update`를 남겼고, 12:34:18에 앱 쪽 연결을 끊었습니다. 이 `Autoupdate` 프로세스는 12/21에도 살아서 앱 종료(설치 시점)를 기다리고 있습니다(캐시 폴더는 `com.agentbar.app`이 아니라 `com.agentbar.app.sparkle`). Sparkle 2.10.0 소스에서 자동 드라이버는 업데이트 대리자의 `updater:willInstallUpdateOnQuit:immediateInstallationBlock:`이 없으면 바로 세션을 끝내고 사용자 드라이버를 전혀 부르지 않습니다. 그래서 gentle reminder 경로(`standardUserDriverWillHandleShowingUpdate`)가 실행되지 않아 점과 버튼이 나오지 않았습니다. 또 `SPUUpdater`는 설치 대기 중인 업데이트가 있으면 다음 확인 간격을 `MAX(1일, SUScheduledImpatientCheckInterval 기본 1주)`로 잡아 다음 확인이 12/24로 밀렸습니다. 메뉴 막대 앱은 거의 종료되지 않으므로 "종료할 때 설치"가 일어나지 않았습니다.
- **수정**: `UpdaterService`가 `SPUUpdaterDelegate`도 맡아 `updater(_:willInstallUpdateOnQuit:immediateInstallationBlock:)`에서 받아 둔 업데이트를 `.readyToInstall(version:)`로 기록합니다(메뉴 막대 점 + 버튼). `false`를 돌려줘 Sparkle 예약 확인은 계속 돌게 둡니다(`true`면 문서대로 이후 확인 주기가 멈춥니다). `Info.plist`에 `SUScheduledImpatientCheckInterval = 86400`을 넣어 받아 둔 업데이트가 있어도 하루마다 다시 확인하고, 그때 Sparkle이 설치 대기 업데이트를 다시 보여 주면(gentle reminder, `state.stage == .installing`) 같은 상태로 표시합니다. 사용자가 고른 `SUAutomaticallyUpdate`는 그대로 따릅니다.
- **팝업 하단 버튼**: `Last updated`/버전 왼쪽 열과 `Quit` 사이에 Quit과 같은 plain 스타일 버튼을 넣었습니다. 상태(`UpdateAvailability`)에 따라 `Check for Updates` → `Update to <버전>` → `Install & Relaunch`로 바뀌고, 업데이트가 있으면 강조색입니다. 누르면 팝업을 닫고 Sparkle의 사용자 확인(`checkForUpdates`)을 실행합니다. 이 확인은 건너뛴 버전도 보여 주고, 설치 대기 중인 업데이트는 설치 도구를 이어받아 `Install and Relaunch` 창을 띄웁니다. Sparkle이 확인 중이거나(`canCheckForUpdates == false`) 피드가 없는 Debug 빌드에서는 비활성화됩니다. 버튼과 Quit은 `fixedSize`, 왼쪽 열은 낮은 우선순위라 오류 문구가 길어도 하단이 잘리지 않습니다.
- **다른 변경사항**: `UpdaterService.availability`(`none`/`available(version:)`/`readyToInstall(version:)`), `isUpdatePending`은 여기서 파생됩니다. `handleScheduledUpdateNotShown(version:readyToInstall:)`, `handleUpdateStagedForInstallOnQuit(version:)`, `UpdateAvailability.footerButtonTitle`/`footerButtonHelp`, `DetailPopoverView.isUpdateButtonEnabled(hasFeed:canCheckForUpdates:)`. 설정의 버튼 문구도 같은 상태를 따릅니다(`SettingsView.updateButtonTitle(for:)`). README 업데이트 절을 갱신했습니다.
- **버전**: `MARKETING_VERSION` 0.10. Sparkle은 `CFBundleVersion`(main 커밋 수)로 비교하므로 빌드 번호가 215보다 커야 합니다.
- 추가한 테스트: `testScheduledUpdateNotShownRecordsVersion`, `testSilentlyStagedUpdateIsSurfacedAsReadyToInstall`, `testResumedStagedUpdateFromSchedulerIsReadyToInstall`, `testStagedStateIsNotDowngradedByLaterAvailableNotice`, `testAttendingClearsStagedUpdate`, `testFooterButtonTitles`, `testFooterButtonEnabledOnlyWithFeedAndIdleSparkle`, `testStagedUpdateCheckGoesThroughUserInitiatedCheck`, `testInfoPlistShortensImpatientCheckIntervalToOneDay`.
- 화면 확인: 실행 중인 앱은 재실행하지 않았습니다(설치본 v0.8에 받아 둔 v0.9가 대기 중이라 종료하면 설치가 진행됨). 빌드·테스트는 별도 derived data에서 했습니다.
- 기본 플랜 테스트 407개 중 406개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 113: Claude 초기화권을 종류별로 나눠 표시하고 Codex 초기화권과 한 형식으로 통일

- **핵심 변경사항**: 개발 기록 112는 모든 grant의 `resets_left`를 합쳐 한 줄로 보여 주고, 제목은 아무 grant에나 들어 있는 모델 이름(없으면 "Fable")을, 툴팁은 Fable 전용 문구를 썼습니다. 그래서 Fable이 아닌 초기화권이 생기면 "Fable 초기화"로 잘못 세고 설명·만료일도 틀렸습니다. 이제 grant마다 무엇을 다시 채우는지(`clears[]`)로 종류를 정하고 종류마다 한 줄(`제목 ×N · ~가장 이른 만료`)을 보여 줍니다. 같은 종류의 grant(예: Fable 출시 기념 3개)는 한 줄로 합칩니다.
- **종류와 제목(Claude Code 2.1.348 바이너리에서 확인)**: `/limit-reset`은 초기화를 "Fable reset", "5-hour reset", "Weekly limits reset", "Limits reset"으로 부릅니다. `clears` 값은 `five_hour`, `seven_day`, 모델별 주간 한도 `seven_day_overage_included`(overage-included 모델 = Fable, 사용량 응답의 `percent_used`와 Fable 행 47%가 일치), `seven_day_opus`, `seven_day_sonnet` 등입니다. 이에 맞춰 모델 한도를 채우면 `<모델> 초기화`(overage-included는 계정의 모델별 한도 이름, 보통 Fable), `seven_day`를 채우면 `주간 한도 초기화`, `five_hour`만 채우면 `5시간 초기화`, 그 밖은 `한도 초기화`로 표시합니다(`ClaudeLimitResetKind`).
- **툴팁**: Claude 앱 설정의 문구 "5시간 한도와 Fable 허용량을 다시 채우고, 주간 한도에서 차감된 Fable 사용분을 되돌려 드립니다. 주간 사용량 전체가 초기화되지는 않습니다."를 틀로 삼아 `clears`·`gives_back_weekly`·`use_requires_limit`에서 만듭니다(예: "5시간 한도와 주간 한도를 다시 채웁니다.", "5시간 한도를 다시 채웁니다. 주간 사용량 전체가 초기화되지는 않습니다."). 조사 '와/과', '을/를'은 받침으로 고릅니다(`KoreanParticle`). Claude 데스크톱 앱은 이 Mac에 설치돼 있지 않아 다른 종류의 한국어 원문은 확인하지 못했습니다.
- **지금 못 쓰는 이유**: 남은 초기화가 있지만 그 종류의 grant 중 `usable_now`가 하나도 참이 아니면 짧은 이유를 제목 뒤와 툴팁에 붙입니다(`paused` → "일시 중지됨", `unavailable_reason`의 `needs_limit` → "한도 도달 시 사용 가능", `blocked_five_hour`/`blocked_seven_day`/`blocked_opus`/`blocked_sonnet`/`blocked_other`/`cannot_clear` → Claude Code 메시지에 맞춘 문구). 값은 기존처럼 최대 20분 주기 응답의 캐시입니다.
- **없음·만료·알 수 없음**: 만료(`ends_at` 경과)된 grant는 빠집니다. 만료되지 않은 grant가 모두 소진된 종류는 흐린 `<제목> 없음`, 만료되지 않은 grant가 하나도 없으면 `한도 초기화 없음` 한 줄, 한 번도 받은 적 없거나 `surface`로 가려진 응답이면 줄을 표시하지 않습니다. API 호출은 그대로입니다(추가 요청 없음).
- **실제 응답 확인(12/16, C1 읽기 전용 GET 1회)**: grant 3개 모두 `type: "full"`, `clears: ["five_hour", "seven_day_overage_included"]`, `gives_back_weekly: true`, `resets_left` 0/0/1, 만료 2027-03-09T07:59Z. 소진된 grant의 `unavailable_reason`은 `"unavailable"`이었습니다. 이 응답을 id만 바꿔 테스트 고정 데이터로 넣었고, C1은 `Fable 초기화 ×1 · ~03/09(화) 16:59`, C2는 `Fable 초기화 없음`으로 이전과 같게 보입니다.
- **Codex 초기화권과 통일(개발 기록 96)**: Codex의 `Resets available: N` + `Full reset … Expires …` 줄을 같은 `LimitResetRow`로 바꿨습니다. `LimitResetCredit.codexRows(from:now:)`가 `status == "available"`이고 만료되지 않은 credit을 `title`(없으면 "전체 초기화")별로 묶어 `전체 초기화 ×2 · ~만료`로 보여 주고, 개수만 있고 상세가 없으면 만료 없이 개수만, 0이면 `전체 초기화 없음`을 표시합니다. 툴팁은 "Codex 사용 한도를 다시 채웁니다. AgentBar는 초기화권을 읽기만 하고 사용하지 않습니다."입니다. `UsageData.resetCredits`와 Codex 조회 코드는 그대로입니다.
- **다른 변경사항**: `UsageData.limitReset: LimitResetCredit?` → `limitResets: [LimitResetCredit]?`, `withLimitResets(_:)`, 팝업용 `limitResetRows(now:)`(Claude + Codex). `LimitResetCredit`에 `note`, `id`, `helpText`를 추가했습니다. `ClaudeLimitResetStatus.Grant`가 `clears`, `type`, `gives_back_weekly`, `use_requires_limit`, `usable_now`, `unavailable_reason`, `paused`를 필드별로 따로 디코딩해(한 필드 형태가 바뀌어도 grant를 버리지 않음) 캐시에도 저장합니다. v0.8 캐시(4개 필드)는 id/label의 모델 이름으로 예전처럼 표시합니다. `ClaudeUsageProvider.limitReset(from:modelNames:now:)` → `limitResets(from:modelNames:now:)`, `limitResetDescription(clears:modelName:givesBackWeekly:)`, `unusableNote(for:)`. 서비스 목록은 내용 높이만큼 늘고 넘치면 스크롤되므로 줄이 늘어도 헤더·푸터가 잘리지 않습니다(종류 3개 행으로 테스트).
- **버전**: `MARKETING_VERSION`을 0.9로 올렸습니다.
- 추가·변경한 테스트: `testLiveFableGrantsShareOneRow`, `testFiveHourAndWeeklyGrantsGetTheirOwnTitlesAndDescriptions`, `testMixedKindsKeepFableZeroRowNextToOtherKind`, `testExpiredGrantsDropOut`, `testUnusableGrantGetsShortReason`, `testGrantCachedBeforeClearsWereKeptStillNamesModel`, `testOverageIncludedModelUsesAccountScopedLabel`, `testKoreanParticles`, `testLimitResetRowShowsShortReasonWhenNotUsableNow`, `testCodexCreditsBecomeResetRowsGroupedByTitle`, `testCodexCountWithoutDetailsAndZeroCredits`, 기존 limit-reset 테스트는 배열 형태로 갱신.
- 화면 확인: 실행 중인 앱은 재실행하지 않았습니다(설치본은 Sparkle로 갱신). 빌드·테스트는 별도 derived data에서 했습니다.
- 기본 플랜 테스트 398개 중 397개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 112: Claude 계정별 Fable 초기화권 표시

- **핵심 변경사항**: Claude 앱 설정 → 사용량의 "제한 초기화"(Fable 초기화)를 계정별 블록의 Fable 행 아래에 한 줄로 보여 줍니다. 남은 초기화가 있으면 `Fable 초기화 ×1`과 만료 시각(`~03/09(화) 16:59`, 팝업의 다른 시각과 같은 형식), 없다고 확인되면 흐린 `Fable 초기화 없음`, 아직 한 번도 받지 못했으면(알 수 없음) 줄을 표시하지 않습니다. 줄에 마우스를 올리면 Claude 앱과 같은 설명("5시간 한도와 Fable 허용량을 다시 채우고, 주간 한도에서 차감된 Fable 사용분을 되돌려 드립니다. 주간 사용량 전체가 초기화되지는 않습니다.")이 툴팁으로 뜹니다. API의 grant `label`은 영어 프로모션 문구("New model launch: …")라 설명으로 쓰지 않았습니다.
- **데이터 출처(실제 응답으로 확인)**: 기존 `GET /api/oauth/usage` 응답에는 초기화 정보가 없습니다. Claude Code 2.1.348 바이너리에서 `/limit-reset`이 `GET /api/oauth/usage?cedar_ember=1&skip_spend=1`을 읽는 것을 찾았고, 이 쿼리를 붙이면 최상위 `cedar_ember` 블록(`eligible`, `ineligible_reason`, `grants[]`, `next_grant_id`, `weekly_resets_at`, `cooldown_until` 등)이 옵니다. grant는 `id`, `label`, `resets_total`, `resets_left`, `starts_at`, `ends_at`, `clears`, `usable_now`, `paused`, `type`, `gives_back_weekly` 등을 가집니다. 12/16 확인 결과 C1은 grant 3개 중 `resets_left: 1`인 것이 하나(`ends_at` 2027-03-09T07:59Z = 한국 시각 16:59, 스크린숏의 만료일과 일치), C2는 grant 1개가 `resets_left: 0`이었습니다. 초기화를 사용하는 엔드포인트는 호출하지 않았습니다.
- **User-Agent가 필요한 이유**: 같은 쿼리라도 Claude Code가 아닌 클라이언트로 보내면 `eligible: false, ineligible_reason: "surface"`와 빈 `grants`가 옵니다. 서버가 User-Agent로 클라이언트를 구분하므로 사용량 요청에 Claude Code와 같은 형식의 `User-Agent: claude-cli/2.1.348 (external, cli)`(`ClaudeUsageProvider.usageUserAgent`)를 보냅니다. `ineligible_reason == "surface"`인 응답은 계정 상태를 알려 주지 않으므로 "없음"으로 취급하지 않고 마지막으로 받은 값을 유지합니다(`ClaudeLimitResetStatus.describesAccount`).
- **추가 호출 없음**: 기존 사용량 요청의 URL(`ClaudeUsageProvider.usageURL`)에 쿼리를 붙인 것뿐이라 호출 횟수는 그대로입니다. 성공한 응답의 grant를 계정별 UserDefaults(`claudeUsageCache[.<계정 ID>].limitResetGrants`)에 저장하고, statusline 경로·429 백오프·실패 시 캐시 경로 모두 이 캐시로 표시합니다. statusline 경로에서는 기존 20분 주기의 모델별 한도 갱신 때 함께 갱신됩니다. 표시할 때 `ends_at`이 지난 grant는 세지 않습니다.
- **다른 변경사항**: `UsageData.limitReset: LimitResetCredit?`(`title`, `count`, `expiresAt`, `description`)와 `withLimitReset(_:)`를 추가했습니다. `ClaudeUsageResponse.limitResets`가 `cedar_ember`를 디코딩하고(`ClaudeLimitResetStatus`, grant 하나가 깨져도 나머지는 유지), `ClaudeUsageProvider.limitReset(from:modelNames:now:)`가 남은 횟수 합계와 가장 이른 만료 시각을 계산합니다. 제목의 모델 이름은 grant `id`/`label`에 계정의 모델별 한도 이름(Fable)이 들어 있으면 쓰고, 없으면 "한도 초기화"로 표시합니다. 팝업에는 `LimitResetRow`(`.help` 툴팁)를 추가했습니다. 서비스 목록은 이미 내용 높이에 맞춰 늘어나고 350pt를 넘으면 스크롤되므로 한 줄이 늘어도 헤더·푸터가 잘리지 않습니다(테스트로 확인).
- **버전**: `MARKETING_VERSION`을 0.8로 올렸습니다.
- 추가한 테스트: `testParsesAvailableLimitReset`, `testAccountWithOnlyUsedGrantsConfirmsNoReset`, `testLimitResetUnknownWithoutBlockOrForOtherSurface`, `testLimitResetCacheSurvivesWithheldBlockFailuresAndStatusLinePolls`, `testExpiredGrantNoLongerCounts`, `testLimitResetWithoutModelNameUsesGenericTitle`, `testLimitResetRowShowsCountAndExpiry`, `testLimitResetRowSaysNoneWhenConfirmedEmpty`, `testDetailPopoverWithLimitResetRowsKeepsHeaderAndFooter`. `testSendsCorrectHeaders`에 쿼리와 User-Agent 확인을 추가했습니다.
- 화면 확인: 실행 중인 앱은 재실행하지 않았습니다(설치본은 Sparkle로 갱신). 빌드·테스트는 별도 derived data에서 했습니다.
- 기본 플랜 테스트 389개 중 388개 통과, 1개 건너뜀(`-testPlan AgentBar`). 무작위 순서 실행에서 `CodexUsageProviderTests.testStdioHandshakeWaitsForInitializationAndReadsFragmentedResponse`(2초 타임아웃 프로세스 테스트)가 4번 중 2번 시간 초과로 실패했지만 단독 실행과 이후 연속 2회 전체 실행에서는 통과했습니다. 이번 변경과 무관한 타이밍 의존 테스트입니다.

## 개발 기록 111: Fable 행이 초기화 후 사라지는 문제와 사용량 API 429 연속 발생 수정

- **증상(12/14 11:11)**: C1에는 Fable 행이 없고 두 계정 모두 "Rate limited — showing last known usage"가 떴습니다. C1의 UserDefaults에는 `scopedLabels = (Fable)`만 있고 `claudeUsageCache.fable.*`가 없었으며, 두 계정 모두 `rateLimitStreak = 6`, `rateLimitedUntil` 11:34:59였습니다.
- **원인 1, Fable 행 사라짐**: C1의 Fable 캐시는 초기화 시각이 지나 `validCachedMetric`이 지웠고, 캐시 기반 경로(`cachedScopedMetrics`)는 유효한 캐시가 있는 한도만 행으로 돌려줘 행 자체가 없어졌습니다. 같은 상황에서 5h/7d는 0%(초기화 시각 없음)로 남습니다.
- **원인 2, API 실패가 이어짐(통합 로그)**: 최근 30시간 동안 AgentBar의 사용량 API 호출(타임아웃 10초 요청, 켜진 서비스는 Claude뿐)은 두 계정 모두 401 또는 429만 받았고 200은 한 번도 없었습니다. 12/14 10:30:08, 10:31:59, 10:32:59, 10:33:59에 두 계정이 동시에 401을 받았고, 10:34:59에 두 계정 모두 429(`Retry-After` 3600초 이상, `rateLimitedUntil` = 요청 + 3600초)를 받았습니다. 모델별 한도 갱신이 실패하면 원인과 관계없이 60초 뒤 다시 시도했기 때문에 401이 나는 동안 두 계정이 1분마다 함께 호출했고, 이어서 1시간짜리 429를 받았습니다. 그동안 5h/7d는 statusline으로 갱신되었지만, 스냅숏이 60초를 넘기면 API 경로로 넘어가 백오프 중이라는 이유로 배너가 떴습니다.
- **401의 정체**: 키체인의 두 계정 토큰은 10:50~10:51에 갱신되었고(`mdat`, `expiresAt` 18:50) 백오프가 끝난 11:35:59에 앱이 새 토큰으로 보낸 두 요청은 모두 200이었습니다. C1의 Fable도 0%(12/19 00:00 초기화)로 다시 캐시되었습니다. 즉 401은 API 형식 문제가 아니라 Claude Code가 아직 갱신하지 않은 토큰을 서버가 거절한 것이고, 그 토큰을 1분마다 다시 보낸 것이 429로 이어졌습니다. Claude Code는 자기 요청이 401을 받으면 토큰을 갱신하므로 AgentBar는 같은 토큰을 반복해 보내지 않고 바뀐 토큰을 기다리면 됩니다. API는 직접 호출하지 않았습니다.
- **Fable 행 유지**: 마지막 성공 응답이 알려 준 한도(`scopedLabels`)는 캐시 초기화 시각이 지나도 행을 유지하고, 5h/7d와 같이 0%·초기화 시각 없음으로 표시합니다. 새 기간이 시작되어 사용량은 다음 API 응답 전까지 알 수 없기 때문입니다. 행은 성공한 응답이 그 한도를 더 이상 보내지 않을 때만 사라집니다. `cachedOrThrow`가 예외 대신 캐시를 돌려줄지는 실제로 유효한 캐시가 있는지(`hasLiveScopedCache`)로 판단해, 0% 행만 있을 때 모든 값을 0으로 보여 주지 않게 했습니다.
- **API 호출 줄이기**: 모델별 한도 갱신 간격을 5분에서 20분(`scopedLimitsRefreshInterval`)으로 늘렸습니다. 실패 후 재시도는 60초에서 시작해 실패할 때마다 두 배로 늘리고 갱신 간격에서 멈춥니다(`scopedFailureStreak`, 성공 시 초기화). 여러 계정의 모델별 한도 호출은 90초(`scopedAccountSpacing`) 이상 떨어뜨려 같은 폴링에서 함께 호출하지 않습니다(`claudeUsageShared.lastScopedRequest`). 401을 받은 토큰은 15분(`rejectedTokenRetryDelay`) 동안 다시 보내지 않고, 키체인 토큰 캐시를 비워 Claude Code가 토큰을 새로 받으면 바로 그 토큰으로 시도합니다. 토큰은 저장하지 않고 SHA-256 앞 8바이트만 저장합니다(`rejectedToken`). 429 백오프 중에는 지금처럼 모델별 한도도 호출하지 않습니다.
- **배너 판단**: 마지막으로 저장한 5h/7d가 statusline 스냅숏에서 왔고 10분(`statusLineCacheGrace`) 이내면 API를 부르지 않고 그 값을 배너 없이 보여 줍니다(`recentStatusLineUsage`, `savedFromStatusLine`). 그 값은 Claude Code가 받은 최신 응답이라 실제로 오래된 데이터가 아니기 때문입니다. 10분이 지나 API가 필요한데 실패할 때만 "Rate limited/Update failed" 배너와 마지막 성공 시각을 보여 줍니다. API에서 받은 값은 지금처럼 매 폴링마다 갱신합니다.
- 추가·수정한 테스트: `testExpiredScopedLimitKeepsZeroRowWhileAPIUnavailable`, `testExpiredScopedLimitOnStatusLinePathShowsZeroWhenRefreshFails`, `testRecentStatusLineCacheIsShownWithoutAPIOrNotice`, `testRecentAPIDataDoesNotSkipTheAPI`, `testScopedRefreshDefaultsToTwentyMinutesWithGrowingFailureRetry`, `testScopedRefreshesOfTwoAccountsAreSpacedApart`, `testUnauthorizedTokenIsNotResentUntilItChangesOrTheDelayPasses`. `testStatusLineRefreshesCacheForLaterAPIFallback`는 10분 유예를 넘긴 뒤 배너를 확인하도록 바꿨습니다.
- **버전**: `MARKETING_VERSION`을 0.7로 올렸습니다. 설치된 0.6이 Sparkle로 받는지 확인합니다.
- 화면 확인: 사용자가 작업 중이라 앱 재실행은 하지 않았습니다. 빌드·테스트는 별도 derived data에서 했습니다.
- 기본 플랜 테스트 380개 중 379개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 110: GitHub Actions로 릴리스 빌드·서명·게시

- **핵심 변경사항**: 로컬에서 만든 빌드가 아니라 실제 사용자처럼 GitHub Releases에서 받은 앱을 쓰도록, 태그 `v*`를 push하면 `.github/workflows/release.yml`이 macOS 러너에서 빌드·서명·appcast 생성·`gh release create --latest`까지 합니다(`contents: write`, `fetch-depth: 0`, `workflow_dispatch`의 `publish=false`는 게시 없는 시험 실행). 워크플로는 로직을 복제하지 않고 `scripts/release-sparkle.sh`를 `RELEASE_FROM_TAG=1 PUBLISH=1`로 실행합니다.
- **서명 인증서**: 로그인 키체인을 건드리지 않도록(암호 창 없음) openssl로 자체 서명 코드 서명 인증서 "AgentBar Release Signing"(20년)을 `.p12`로 만들었습니다. 릴리스 스크립트는 `.p12`를 임시 키체인에 가져와 SHA-1로 `codesign`합니다. 신뢰되지 않은 자체 서명 인증서(`CSSMERR_TP_NOT_TRUSTED`)도 `codesign`은 받아 주는 것을 확인했고, xcodebuild는 신뢰된 인증서만 쓰므로 ad-hoc으로 빌드한 뒤 새 `scripts/codesign-app.sh`가 Sparkle 구성요소(Installer.xpc, Downloader.xpc, Autoupdate, Updater.app, 프레임워크)부터 앱까지 다시 서명합니다. 지정 요구사항이 `certificate leaf = H"2aec83b9…"`(cdhash가 아님)인지 스크립트가 확인하므로 업데이트 후에도 Claude Code 키체인 `항상 허용`이 유지됩니다.
- **Sparkle 키 교체**: 키체인의 기존 키를 내보내면 GUI 창이 뜰 수 있어, 아직 Sparkle 빌드를 배포하지 않은 지금 새 Ed25519 키로 바꿨습니다. 새 `scripts/sparkle-ed.swift`(CryptoKit)가 Sparkle 2.10.0 `--ed-key-file` 형식(32바이트 seed의 base64, `common_cli/Secret.swift`에서 확인)으로 키를 만들고 공개 키 계산·서명 검증을 합니다. Sparkle `sign_update`로 서명한 값을 이 스크립트로 검증해 형식이 같음을 확인했습니다. `SUPublicEDKey`를 `+Tgjufs4…`로 바꿨습니다.
- **시크릿·백업**: 저장소 시크릿 `AGENTBAR_SIGNING_P12_BASE64`, `AGENTBAR_SIGNING_P12_PASSWORD`, `AGENTBAR_SPARKLE_ED_PRIVATE_KEY`를 새 `scripts/set-release-secrets.sh`로 올렸습니다. 원본은 `~/.agentbar-release/`(700/600)와 비공개 저장소 `WoojinByun/keys`의 `agentbar/`에 보관합니다.
- **릴리스 스크립트**: `release-sparkle.sh`는 기본으로 `~/.agentbar-release/`의 `.p12`와 키 파일을 쓰고(로컬 대체 경로도 CI와 같은 인증서·키), 서명 키의 공개 키가 Info.plist와 같은지, appcast의 `length`와 `sparkle:edSignature`가 앱의 `SUPublicEDKey`로 검증되는지 확인합니다. `-destination 'generic/platform=macOS'`로 유니버설(arm64+x86_64) 빌드를 만들고, 설치 안내용으로 같은 내용의 `AgentBar.zip`도 올립니다. `make-cert.sh`·`sparkle-keys.sh`는 키체인 대신 파일을 만들도록 바꿨습니다.
- **버전·문서**: `MARKETING_VERSION`을 0.6으로 올렸습니다(CI는 태그 버전을 주입). README에 CI 릴리스 절차, 시크릿 표, 로컬 대체 경로, 릴리스 zip 설치와 Gatekeeper(격리 속성) 안내를 적었습니다.
- 테스트 373개 중 372개 통과, 1개 건너뜀(기존 조건부 테스트), 실패 0

## 개발 기록 109: Sparkle 자동 업데이트 추가 (Paster 방식)

- **핵심 변경사항**: Paster와 같은 방식으로 Sparkle 2.10.0(정확한 버전 고정)을 Swift Package로 추가했습니다. 릴리스 빌드는 `https://github.com/WoojinByun/AgentBar/releases/latest/download/appcast.xml`을 기본 하루 한 번 확인하고, 새 버전이 있으면 Sparkle 표준 창(Install Update / Remind Me Later / Skip This Version)으로 사용자가 고르게 합니다. 처음 선택해야 할 때는 자동 확인을 켜 두어 Sparkle의 허락 요청 창을 생략합니다(Paster와 같음).
- **나중에 업데이트**: 설정 → Usage 탭에 `Updates` 섹션을 추가했습니다(`Automatically check for updates` 토글, `Check for Updates…` 버튼, 현재 버전). 직접 확인은 건너뛴 버전도 다시 보여 줍니다. Sparkle 2.10.0 소스에서 확인했습니다: `SUAppcastDriver.m`은 `background`(예약 확인)일 때만 `SPUSkippedUpdate`를 적용하고, `SPUUserInitiatedUpdateDriver.m`은 `inBackground:NO`로 확인합니다.
- **부드러운 알림(gentle reminders)**: 메뉴 막대 앱이라 앱이 막 실행돼 초점이 있을 때만 Sparkle이 창을 직접 띄웁니다. 그 밖에는 `isUpdatePending`을 켜서 메뉴 막대 막대 오른쪽 위에 점(`StackedBarView.updateAvailable`)을, 상세 팝업 헤더에 `Update Available` 버튼을 보여 주고, 설정 버튼은 `Install Update…`로 바뀝니다. 사용자가 업데이트를 보거나 세션이 끝나면 지웁니다. Paster의 `SPUStandardUserDriverDelegate` 구현을 그대로 옮겼습니다.
- **구조**: `UpdaterService`(@MainActor, `ObservableObject`, `shared`)가 `UpdaterDriving` 프로토콜 뒤의 `SPUStandardUpdaterController`를 감쌉니다. `SUFeedURL`이 비었거나 https가 아니면(`hasFeed(in:)`) Sparkle을 시작하지 않아 Debug 빌드와 테스트 호스트는 업데이트를 확인하지 않습니다. 피드 주소는 빌드 설정 `AGENTBAR_UPDATE_FEED_URL`(Release만 값이 있음)로 Info.plist에 들어갑니다. 빌드 후 스크립트로 빈 키를 지우려 했지만 그 단계가 Info.plist 처리보다 먼저 실행되어 코드 판정으로 대신했습니다.
- **버전·키**: Info.plist의 `CFBundleShortVersionString`/`CFBundleVersion`을 `$(MARKETING_VERSION)`(0.5)/`$(CURRENT_PROJECT_VERSION)`(1)으로 바꿨습니다. 릴리스 스크립트는 빌드 번호로 `git rev-list --count HEAD`를 넣어 Sparkle이 단조 증가하는 값으로 비교하게 합니다(Paster와 같음). EdDSA 키는 Paster와 분리해 로그인 키체인 계정 `AgentBar`로 만들고 공개 키만 `SUPublicEDKey`에 넣었습니다.
- **릴리스 도구**: `scripts/release-sparkle.sh`(Release 빌드, 서명 확인, zip, 이전 appcast 이어 붙이기, `generate_appcast` 서명, `gh release create` 명령 출력만 하고 게시하지 않음), `scripts/sparkle-keys.sh`, `scripts/make-cert.sh`("AgentBar Local Signing" 자체 서명 인증서), `scripts/sparkle-tools.sh`를 추가했습니다. 자체 서명 인증서에서는 Hardened Runtime을 끄고 빌드합니다. 임시 테스트 키와 다른 인증서로 0.6 시험 실행해 zip·appcast·EdDSA 서명까지 통과하는 것을 확인했고 결과물은 지웠습니다. README에 사용자용 업데이트 안내와 메인테이너용 릴리스 절차를 적었습니다.
- 추가한 테스트: `UpdaterServiceTests` 11개(피드 판정, Debug 빌드에서 시작 안 함, 공개 키 존재, 피드 없을 때 무시, 자동 확인 기본값·사용자 선택 유지·토글 반영·Sparkle 창에서 바뀐 값 반영, 직접 확인 전달, `canCheckForUpdates` 추적, 대기 표시 켜고 끄기)
- 화면 확인: 사용자가 작업 중이라 앱 재실행은 하지 않았습니다. 빌드·테스트는 실행 중인 앱의 `build/`를 건드리지 않도록 별도 derived data에서 했습니다. 설정의 Updates 섹션과 팝업은 사용자가 직접 확인해야 합니다.
- 기본 플랜 테스트 373개 중 372개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 108: 두 번째 Claude 계정의 Fable 행 지연 표시 수정과 하단 버전 표시를 앱 버전으로 변경

- **C2에 Fable이 안 보인 원인**: 실제 UserDefaults를 보면 C2(`~/.claude-2`)는 statusline 경로로 5h/7d를 받는 중이었습니다. 앱 시작 직후 모델별 한도의 첫 API 호출이 429를 받았고(`rateLimitStreak`=1), 캐시된 Fable 값이 없었습니다. 실패해도 `scopedFetchedAt`이 기록되어 다음 시도까지 5분 전체를 기다렸습니다. 약 5분 뒤 재시도가 성공해 C2의 Fable(54%, 12/11 12:59 초기화)이 캐시되었고, 이는 앞서 직접 호출한 API 응답과 같습니다. 즉 C2에도 Fable 한도는 있고, 캐시 키(`claudeUsageCache.<계정 ID>.fable`)도 계정별로 올바릅니다.
- **수정**: statusline 경로의 모델별 한도 호출이 실패하면 5분 대신 `scopedRetryDelay`(60초) 뒤에 다시 시도합니다. 429면 기존 백오프(`rateLimitedUntil`)가 먼저 적용됩니다.
- **하단 버전 표시**: "Last updated" 아래에 git 태그나 커밋 해시(`0bedbfa`) 대신 앱 버전을 `v<CFBundleShortVersionString>`로 표시합니다. 빌드 번호(`CFBundleVersion`)는 버전과 다르고 기본값 "1"이 아닐 때만 `v1.2.3 (42)`처럼 덧붙입니다. Info.plist의 버전이 의미 없는 기본값 1.0이었으므로 마지막 릴리스 태그 `v0.5`에 맞춰 0.5로 바꿨습니다. `GitCommitHash`를 넣는 빌드 단계는 남아 있지만 화면에서는 더 이상 쓰지 않습니다.
- 수정·추가한 테스트: `testStatusLineScopedRefreshFailureKeepsStatusLineDataWithoutNotice`(60초 재시도 확인 추가), `testResolvedVersionStringShowsBundleVersionNotCommitHash`, `testResolvedVersionStringAppendsMeaningfulBuildNumber`, `testResolvedVersionStringReturnsUnknownWhenVersionMissing`. 태그·해시를 우선하던 이전 테스트 4개는 대체했습니다.
- 화면 확인은 사용자가 직접 해야 합니다(작업 중 앱 재실행 금지).
- 기본 플랜 테스트 362개 중 361개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 107: Claude Fable 주간 한도 행 복원과 메뉴 막대 재클릭 시 팝업이 다시 열리는 문제 수정

- **Fable 행이 사라진 원인**: 저장소 이력 어디에도 Fable 코드가 없고, UserDefaults에만 예전 로컬 빌드가 남긴 `claudeUsageCache.fable`(9/11 초기화, 2%)이 있습니다. 커밋되지 않은 빌드였던 것으로 보입니다. 지금 사용량 API(`GET /api/oauth/usage`, 2026-12-09 두 계정에서 직접 확인)는 Fable 한도를 최상위 `seven_day_*` 키에 넣지 않습니다(`seven_day_opus`·`seven_day_omelette` 등은 모두 `null`). 대신 `limits` 배열에 `{"kind":"weekly_scoped","percent":17,"resets_at":"…","scope":{"model":{"id":null,"display_name":"Fable"}}}`로 보냅니다. 기존 디코더는 창 객체가 아닌 값을 버렸으므로 이 항목을 읽지 못했습니다. statusline `rate_limits`에도 `five_hour`·`seven_day`만 있습니다.
- **모델별 주간 한도 행**: `ClaudeUsageLimit`·`ClaudeScopedLimit`로 `limits`의 `weekly_scoped` 중 `scope.model.display_name`이 있는 항목을 읽습니다. 잘못된 항목 하나는 건너뜁니다(`LossyLimit`). `UsageData.extraUsage: [NamedUsageMetric]`에 담아 7d 아래에 같은 형식(백분율, 정확한 초기화 시각, 남은 시간)으로 표시합니다. 행 이름은 API의 표시 이름("Fable")이며 `MetricRow` 이름 칸은 최소 30pt에서 내용만큼 넓어집니다. 전체 7d는 정확한 `seven_day` 키를 그대로 써서 모델별 한도가 섞이지 않습니다.
- **캐시와 statusline 경로**: 각 한도는 5h/7d와 같은 규칙(`resolveMetric`, 연속 0 처리, 초기화 시각 만료)으로 `claudeUsageCache[.<계정>].<이름>`에 저장하고, 이름 목록은 `scopedLabels`에 둡니다. 응답에서 잠시 빠지거나 429·오류일 때도 유효한 캐시로 행을 유지합니다. statusline 스냅숏으로 5h/7d를 쓰는 동안에는 API를 부르지 않아 Fable이 갱신되지 않으므로, 마지막 API 시도(`scopedFetchedAt`) 후 5분(`scopedLimitsRefreshInterval`)이 지났고 백오프 중이 아닐 때만 API를 한 번 불러 모델별 한도만 갱신합니다. 이 호출이 실패해도 statusline 값은 경고 없이 그대로 표시합니다. 요청 처리는 `requestUsage(token:)`로 묶었습니다.
- **팝업 재클릭 문제 원인**: 실행 중인 앱의 로그로 확인한 결과, 이 macOS에서는 상태 항목 버튼 창이 앱 밖에 있습니다. 팝업이 열린 상태에서 아이콘을 누르면 mouse-down 때 AgentBar가 비활성화되고(`didResignActive`) 전역 마우스 모니터도 이벤트를 받아 팝업이 닫힙니다. 이어 mouse-up 때 버튼 동작이 실행되면 닫힌 상태로 보고 다시 열었습니다(커밋 103d238 이후). 그래서 닫혔다가 다시 열리는 애니메이션이 나왔습니다.
- **수정**: 바깥 클릭·포커스 상실·transient 닫힘은 `autoDismiss()`로 닫으면서 시각을 기록합니다. 그 뒤 0.75초(`reopenSuppressionWindow`) 안에 들어온 `toggle`은 같은 클릭으로 보고 다시 열지 않습니다. 기록은 한 번 쓰면 지워서 다음 클릭은 정상적으로 엽니다. 상태 항목이 앱 안에 있는 환경에서는 버튼 위 mouse-down으로 transient가 닫히지 않도록 `popoverShouldClose`에서 막고, 버튼 동작이 토글로 닫게 했습니다.
- 추가한 테스트: `testParsesModelScopedWeeklyLimitAsExtraRow`, `testResponseWithoutLimitsHasNoExtraRows`, `testScopedLimitSurvivesRateLimitAndMissingEntry`, `testStatusLinePathRefreshesScopedLimitFromAPIAtMostEveryInterval`, `testStatusLineScopedRefreshFailureKeepsStatusLineDataWithoutNotice`, `testMouseDownOnAnchorButtonDoesNotCloseTransientPopover`, `testStatusItemClickThatAutoDismissedDoesNotReopen`
- 화면 확인: 작업 중 사용자가 컴퓨터를 쓰고 있어 앱 재실행과 팝업 화면 확인은 하지 않았습니다. Fable 행 표시와 재클릭 시 닫힘은 사용자가 직접 확인해야 합니다. `AgentBarFull` 테스트 플랜은 스킴에 연결되어 있지 않아 기본 플랜으로 실행했습니다.
- 기본 플랜 테스트 363개 중 362개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 106: statusline 설치가 settings.json의 statusLine 값만 고치도록 변경

- **문제**: 설치·제거가 `settings.json` 전체를 정렬된 키와 들여쓰기로 다시 써서 키 순서와 서식이 바뀌었습니다.
- **최소 수정**: `JSONTopLevelEditor`가 바이트 단위로 최상위 객체를 훑어(문자열·이스케이프·중첩 객체·배열 처리) `"statusLine"` 값의 범위만 찾아 바꿉니다. 설치는 기존 `statusLine` 객체 안의 `command` 문자열만 래퍼 명령으로 바꾸고(`padding` 등 다른 필드와 서식 유지), 원래 값의 원문을 `originals/<키>.json`의 `raw`에 저장해 제거 때 그대로 되돌립니다. `statusLine`이 없던 파일에는 마지막 항목의 앞 공백과 `키: 값` 구분자를 따라 새 항목을 추가하고, 제거 때 쉼표와 함께 지워 원래 바이트로 돌아갑니다. 빈 `{}`도 처리합니다.
- **검증과 대체 경로**: 각 수정 결과를 다시 파싱해 "원래 내용에서 `statusLine`만 바뀐 객체"와 같은지 확인합니다. 스캐너가 처리할 수 없거나(예: 중복 키) 검증에 실패하면 기존처럼 파일 전체를 정렬된 JSON으로 다시 씁니다. 두 경우 모두 먼저 백업하며, 심볼릭 링크 처리와 파일 권한은 유지합니다. JSON으로 읽을 수 없는 파일은 건드리지 않고 오류를 냅니다.
- **실제 파일 점검(사본, 읽기 전용)**: 현재 `~/.claude/settings.json` 사본에서 `statusLine`을 Orca 명령으로 되돌리는 수정이 검증을 통과했고 그 밖의 바이트는 모두 같았습니다. `raw`가 없는 이전 설치 기록은 파일 서식에 맞춘 값으로 되돌립니다.
- **빈 statusline 출력 확인**: Claude Code 2.1.306은 `statusLine` 설정이 있을 때만 statusline 구성 요소를 그리고, 출력이 비면 전체 화면(`tui: fullscreen`)에서는 공백 한 칸짜리 줄을, 인라인 모드에서는 아무것도 그리지 않습니다. 기존 `statusLine`이 없던 전체 화면 사용자는 설치 후 빈 줄이 하나 생길 수 있어 README에 적었습니다.
- 추가한 테스트: 일반 사용자 시나리오(기본 계정 일반 파일 왕복, `statusLine` 없음에서 무출력 래퍼와 키 제거, 다른 statusline 출력 통과, 서식 변형 5종, 들여쓰기에 맞춘 추가와 빈 객체, 중복 키 대체 경로, 잘못된 JSON 미변경), `StatusBarDisplayPlannerTests.testClaudePlusCodexUsesTwoFullHeightRows`
- 기본 플랜 테스트 356개 중 355개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 105: statusline 스냅숏을 그 계정의 로그인과 최신 API 응답으로만 인정

- **증상**: 피드 설치 직후 기본 계정의 7d가 API의 17% 대신 79%로 표시되었습니다. `statusLine.command`가 바뀌면 Claude Code가 모든 세션의 statusline을 다시 그리는데, 15:10 이후 유휴였던 세션(PID 15696, `42891c0d`)이 메모리에 있던 사용량 초기화 이전 값을 새 수신 시각으로 보냈습니다. 그 세션 기록의 `credential_org`는 현재 기본 로그인과 같은 org(`af947993`)였으므로 다른 로그인이 아니라 오래된 데이터였습니다. 기존 유휴 판별(`session_id`+`total_api_duration_ms`)은 처음 본 세션을 걸러내지 못했습니다.
- **세션 신원**: statusline payload에는 계정 정보가 없지만 `transcript_path`의 대화 기록(JSONL)에 Claude Code가 세션 시작과 org 변경 때 `{"type":"attachment","attachment":{"type":"credential_org","organizationUuid":…}}`를 남깁니다(실제 기록에서 시작 org와 중간 전환 모두 확인). `ClaudeTranscriptInspector`가 마지막 `credential_org`를 세션 org로 읽고, `ClaudeAccount.organizationUUID()`가 설정 디렉터리 `.claude.json`의 `oauthAccount.organizationUuid`를 읽습니다. 둘이 같을 때만 스냅숏을 씁니다. 어느 한쪽을 알 수 없으면 쓰지 않습니다. 이 직접 신호가 있어 프로세스 시작 시각 비교나 API 교차 검증은 넣지 않았습니다.
- **최신성**: 세션의 마지막 `"type":"assistant"` 메시지 시각을 마지막 API 응답으로 보고, `min(마지막 API 응답, 수신 시각)`이 60초 이내일 때만 씁니다. 하위 에이전트가 일하는 동안의 API 응답은 `<기록>/subagents/agent-*.jsonl`에 쌓이므로 함께 봅니다(`sessionEvidence`). 기록은 이어 쓴 완전한 줄만 증분으로 읽고, 파일이 작아지거나 바뀌면 처음부터 다시 읽습니다. 이전의 `statusLineMarkers` 방식은 제거했습니다.
- **빠진 기간**: 스냅숏에 없는 기간의 캐시가 아직 유효하면(예: API가 보고한 5h 100%) 한 화면에 두 출처가 섞이므로 스냅숏을 쓰지 않고 API 경로로 갑니다. 유효한 캐시가 없으면 그 기간은 0%(초기화 시각 없음)로 표시합니다.
- 계정별 상태(캐시, `savedAt`, 백오프, 연속 0)는 계정 키로 분리된 그대로이며, 다른 org의 세션 값은 그 계정에 들어가지 않습니다. 래퍼 스크립트는 바뀌지 않아 앱만 다시 설치하면 됩니다.
- 실제 환경 점검(읽기 전용): PID 15696 스냅숏은 기본 계정에서 거부(마지막 API 응답 15:10), 활성 `~/.claude-2` 세션은 수락(12초 전), 두 스냅숏 모두 다른 계정에서는 org 불일치로 거부.
- 추가한 테스트: `ClaudeTranscriptInspectorTests`(하위 에이전트 기록 포함 5개), 스냅숏 저장소의 신원 보강과 계정 org 읽기, 제공자의 이전 로그인 세션 거부·현재 로그인 수락·신원 불명 거부·빠진 기간 처리 2개·두 계정 독립
- 기본 플랜 테스트 348개 중 347개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 104: 메뉴 막대 막대 행이 서비스 수에 맞춰 높이를 채우도록 수정

- **원인**: 상태 아이템 행 높이가 3행 기준(6pt, 간격 1pt)으로 고정되어 1~2개일 때 아래가 비었습니다.
- **행 높이 분할**: 보이는 행 수에 따라 20pt 뷰포트를 균등 분할(1행 20pt, 2행 9.5pt씩, 3행 기존 6pt)하고 라벨 폰트(11/8/6)·라벨 폭(20/16/14)·모서리 반경(3/2/1.5)도 함께 키웁니다.
- `StatusBarDisplayPlanner`에 `RowLayout`, `rowLayout(forVisibleRowCount:)`, `rowFrames(forVisibleRowCount:width:)`를 추가하고 고정 `rowHeight`를 제거했습니다.
- 기본 플랜 테스트 335개 중 334개 통과, 1개 건너뜀(`-testPlan AgentBar`, 개발 기록 103과 합친 트리 기준)

## 개발 기록 103: Claude Code statusline의 rate_limits를 사용량 1순위 출처로 사용

- **배경**: `/api/oauth/usage`가 같은 토큰으로 폴링하는 Orca 때문에 `retry-after: 0`인 429를 자주 반환해, 캐시 값에 머물고 사용량 초기화도 놓쳤습니다. Claude Code는 statusline 명령에 API 응답 헤더에서 얻은 `rate_limits`를 넘깁니다(2.1.306 바이너리 내장 문서: `five_hour`/`seven_day`의 `used_percentage` 0–100, `resets_at` Unix epoch 초. `used_percentage = min(round(utilization*1000)/10, 100)`). 추가 API 호출 없이 얻을 수 있습니다.
- **스냅숏 우선 조회**: `ClaudeUsageProvider.fetchUsage()`가 먼저 `statusLineSnapshot`(계정별 최신 `ClaudeStatusLineSnapshot`)을 확인하고, 관측 시각이 60초(`statusLineMaxAge`) 이내면 API를 호출하지 않습니다. statusline 값은 그대로 받아들이므로 0으로 떨어져도 즉시 반영하고(두 번 연속 0 규칙은 API 데이터에만 적용), 같은 캐시 키(`fiveHour`/`sevenDay`, `savedAt`)를 갱신해 이후 API 실패 시 오래된 값 안내가 일관됩니다. 오래됐거나 없으면 기존 API 경로(캐시·429 백오프·두 번 연속 0)로 돌아갑니다. 429 백오프 중에도 스냅숏은 사용합니다.
- **유휴 세션 재렌더링 대응**: Claude Code는 권한 모드 변경, 프롬프트 캐시 만료 타이머 등으로 API 호출 없이 statusline을 다시 실행합니다. `session_id`와 `cost.total_api_duration_ms`가 이전과 같으면 처음 본 시각을 관측 시각으로 써서(`<cacheKey>.statusLineMarkers`, 24시간 보존) 오래된 값을 최신으로 오인하지 않습니다.
- **전송 방식**: 래퍼가 payload를 `~/Library/Application Support/AgentBar/claude-statusline/snapshots/<키>.json`에 `{"version":1,"received_at":…,"config_dir":…,"payload":…}` 형태로 원자적으로(tmp + mv) 씁니다. AgentBar가 꺼져 있어도 동작하고 조회 시점 규칙과 맞아 소켓(`NotifySocketListener`) 대신 파일을 택했습니다. `ClaudeStatusLineSnapshotStore`는 파일 이름이 아니라 내용의 `config_dir`로 계정을 찾습니다. 빈 값은 기본 로그인, 나머지는 `ClaudeAccount.resolvedConfigDir`와 같은 정규화(물결표 확장, 표준화, 끝 슬래시 무시)로 비교합니다.
- **래퍼와 설치**: `ClaudeStatusLineInstaller`가 POSIX sh 래퍼(`statusline-wrapper.sh`, jq 없음)를 쓰고 `statusLine.command`를 `/bin/sh '<래퍼>' '<originals/<키>.cmd>'`로 바꿉니다. 래퍼는 stdin을 그대로 원래 명령에 넘기고 stdout과 종료 코드를 유지합니다. 쓰기 전 `~/.agentbar/backups/<UTC 시각>/`에 백업하고, 원래 `statusLine` 객체는 `originals/<키>.json`에 저장해 `uninstall`이 복원합니다. 설정 Notifications 탭 `Agent Sources`에 `Claude statusline usage feed` 상태 행과 `Install statusline feed`/`Remove` 버튼을 추가했습니다(직접 눌러야 설치되는 opt-in).
- **Orca 덮어쓰기**: Orca(`hook-service`)는 명령에 `agent-hooks/claude-statusline.sh`가 들어 있으면 자기 것(`managed`)으로 보고 다시 쓰고, 다른 명령(`user`)은 건드리지 않습니다. 래퍼 명령에는 그 문자열이 없어 Orca가 유지하며, 그래도 바뀌면 `AgentHookConfigurationChecker`가 `replaced`로 표시합니다.
- 추가한 테스트: `ClaudeStatusLineSnapshotTests`, `ClaudeStatusLineWrapperScriptTests`, `ClaudeStatusLineInstallerTests`, `ClaudeUsageProviderTests`의 statusline 테스트 7개
- **공유 settings.json**: `~/.claude-2/settings.json`이 `~/.claude/settings.json`을 가리키는 심볼릭 링크인 환경이 있습니다. 설치기는 링크를 따라간 실제 파일을 읽고 쓰며(링크 유지), 원래 명령 기록도 실제 파일 기준으로 저장해 같은 파일을 한 번만 감쌉니다(래퍼가 자기 자신을 감싸지 않음).
- 기본 플랜 테스트 330개 중 329개 통과, 1개 건너뜀(`-testPlan AgentBar`). 관련 5개 클래스 65개 모두 통과. 실행 중인 앱을 바꾸지 않기 위해 화면 동작 확인(빌드 후 재실행)은 하지 않았습니다.

## 개발 기록 102: 상세 팝업 높이를 내용에 맞춤

- **원인**: `DetailPopoverView`가 `.frame(width:height: 480)`으로 높이를 고정하고, 서비스 목록 `ScrollView`와 `Spacer(minLength: 0)`가 남는 세로 공간을 채웠습니다. 그래서 서비스가 2개뿐이어도 마지막 행과 하단 영역 사이에 큰 빈 공간이 생겼습니다.
- **내용 높이 측정**: 서비스 목록 높이를 `GeometryReader`와 `ServiceListHeightKey` PreferenceKey로 측정해 `ScrollView`에 `.frame(height: min(측정값, maxServiceListHeight))`를 적용합니다. `maxServiceListHeight`는 350이며, 넘치는 서비스는 기존처럼 스크롤합니다. 고정 높이와 `Spacer`를 없애고 `.fixedSize(horizontal: false, vertical: true)`로 루트 뷰가 내용 높이를 따르게 했습니다. 너비(350)와 행 디자인은 그대로입니다.
- **팝업 크기 연동**: `PopoverController`가 `NSHostingController.sizingOptions = .preferredContentSize`를 설정해 계정 추가·삭제나 제공자 상태 변화로 행 수가 바뀌면 팝업 크기도 따라갑니다. 실제 크기와 맞지 않던 `popover.contentSize = 320×350`은 제거했습니다.
- **추가한 테스트**: `testDetailPopoverFitsHeightToFewUsageRows`, `testDetailPopoverCapsHeightWhenUsageRowsOverflow`. `PopoverControllerTests`는 고정 크기 대신 `sizingOptions`를 확인합니다.
- 기본 플랜 테스트 308개 중 307개 통과, 1개 건너뜀(`-testPlan AgentBar`)

## 개발 기록 101: Claude 사용량 초기화 반영 지연과 429 처리 수정

- **오래된 캐시 표시**: 조회가 실패해 캐시를 반환할 때 `lastUpdated`에 현재 시각 대신 마지막 성공 시각(`claudeUsageCache[.<id>].savedAt`)을 넣고, `statusMessage`로 `Rate limited — showing last known usage` 또는 `Update failed — showing last known usage`를 표시합니다. 팝업은 기존 Codex 경로대로 `Last success:` 시각을 함께 보여줍니다. 메뉴 막대에서 사라지지 않도록 `isAvailable`은 true로 유지합니다.
- **429 백오프**: HTTP 429를 받으면 양수 `Retry-After`(초, 최대 1시간)를 따르고, 없거나 0이면 60초부터 두 배씩 최대 15분까지 요청을 건너뜁니다. 실제 API는 `retry-after: 0`을 보내 30초 주기 조회가 계속 제한에 걸렸습니다. 상태(`rateLimitedUntil`, `rateLimitStreak`)는 계정별 UserDefaults 키에 저장해 제공자를 다시 만들어도 유지하고, 성공하면 초기화합니다.
- **사용량 초기화 감지**: 사용량 초기화는 `resets_at`을 그대로 둔 채 사용률만 낮춥니다. 같은 초기화 시각의 0%를 일시적 API 공백으로만 보던 휴리스틱 때문에 실제 초기화가 무시되었습니다. 이제 같은 초기화 시각의 0%가 두 번 연속 관측되면(`<cacheKey>.pendingZero`) 받아들이고, 한 번만 나온 0%는 기존처럼 캐시를 유지합니다.
- `ClaudeUsageProvider`에 테스트용 `now` 시계 주입을 추가했습니다.
- 테스트 323개 모두 통과(기본 플랜 305개 + 기본 플랜에서 제외된 소켓·훅 테스트 3개 클래스 18개를 `-only-testing`으로 별도 실행. 자동 생성 스킴에 `AgentBarFull` 플랜이 연결되어 있지 않아 `-testPlan AgentBarFull`은 실행되지 않음)

## 개발 기록 100: 팝업 바깥 클릭 닫기, 서비스별 색 지정, Claude 다중 계정, 막대 테두리

- **팝업 닫기**: 메뉴 막대 앱(accessory)은 아이콘을 눌러도 활성화되지 않아 `.transient` 팝업이 바깥 클릭을 감지하지 못했습니다. `PopoverController`가 팝업을 열 때 앱을 활성화하고, 다른 앱 클릭을 받는 전역 마우스 모니터와 `NSApplication.didResignActiveNotification` 관찰자로 팝업을 닫습니다. 교체된 팝업의 닫힘 알림은 무시합니다.
- **서비스별 색**: `ServiceColorSettings`가 `serviceColor.<keychainAccount>` 키에 `#RRGGBB`를 저장합니다. `ServiceType.darkColor`/`lightColor`는 지정한 색을 우선하고, 7d 막대 색은 지정한 색을 흰색과 55% 섞어 만듭니다. 기본 색은 `defaultDarkColor`/`defaultLightColor`로 유지합니다. 설정 Usage 탭에 `Agent Colors` 영역(ColorPicker, Reset)을 추가했고, 변경 시 `.serviceColorsChanged` 알림으로 메뉴 막대를 다시 그립니다.
- **Claude 다중 계정**: `ClaudeAccount`(id, label, configDir)와 `ClaudeAccountStore`(`claudeAccounts` 키)를 추가했습니다. 계정마다 `ClaudeUsageProvider`를 만들고, 토큰은 Claude Code 2.1.303 바이너리에서 확인한 규칙대로 `Claude Code-credentials-<sha256(configDir)[:8]>` 키체인 항목에서 읽습니다. 없으면 `<configDir>/.credentials.json`을 읽습니다. 토큰 캐시는 서비스 이름 목록별로, 사용량 캐시는 계정 ID별로 분리했습니다(기본 로그인은 기존 키 유지). `UsageData`에 `accountLabel`/`accountIndex`를, `UsageProviderProtocol`에 기본값이 nil인 같은 속성을 추가해 다른 서비스도 같은 구조로 확장할 수 있게 했습니다. 메뉴 막대 표시는 `CC`, `CC2` 순서이며, 사용 기록에는 첫 번째 계정만 저장합니다.
- **막대 테두리**: 메뉴 막대 `SingleBarView`와 팝업 `MiniBarView`에 화면 배율 기준 1px 흰색 테두리를 추가했습니다.
- 테스트 299개 중 298개 통과, 1개 건너뜀

## 개발 기록 99: 전체 Markdown 한국어화 및 최신 스크린샷 반영

- **문서 한국어화**: README, 개발 지침, 개발 기록과 보관 기록, 알림 로드맵, 사용량 기록 설계, 빌드 명령 안내를 한국어로 옮겼습니다. 과거 기록의 번호와 사실, 코드 예제, 실행 명령, 링크는 유지했습니다.
- **최신 실행 화면**: 사용자가 제공한 Claude 초기화 시각과 Codex 실제 사용량·초기화권 화면으로 README 이미지를 교체했습니다. 이미지는 편집하지 않았으며, 주요 영문 UI 표시의 뜻을 한국어로 설명했습니다.
- **변경 범위 검증**: 소스 코드, 테스트 코드, 프로젝트 설정, 빌드 스크립트에는 변경이 없습니다. 설치 명령의 셸 문법과 원본 이미지 일치 여부를 확인했습니다.
- **테스트 결과**: 실행 로그에서 286개 중 285개 통과, 1개 건너뜀, 실패 0개를 확인했습니다. 별도로 Xcode 결과 묶음 저장 과정에서 `mkstemp: No such file or directory` 오류가 발생했으며, 이 문서 변경에서는 관련 코드를 수정하지 않았습니다.

## 개발 기록 98: 포크 변경 사항을 main에 공개

- **기본 브랜치**: 기존 기록을 보존하면서 개인 저장소의 `main`에 빨리 감기 방식으로 통합할 수 있도록 기존 포크 변경 사항을 준비했습니다.
- **설치 안내**: 저장소 링크, 복제 및 업데이트 명령, 문제 해결 안내가 `main`을 사용하도록 수정했습니다. 이전 브랜치 사용자가 로컬 변경을 버리지 않고 최신 main을 새로 복제하는 방법도 문서화했습니다.
- 전체 285개 테스트 통과(1개 건너뜀)

## 개발 기록 97: 개인 포크의 독립 설치 방법 문서화

- **포크 전용 설정**: 원본 저장소의 DMG 설치 안내를 개인 브랜치의 정확한 복제 방법, Xcode 사전 요구 사항, 임시 서명 방식의 Debug 빌드, 사용자별 Applications 설치, 백업 및 업데이트 명령으로 교체했습니다.
- **계정 설정 및 문제 해결**: Codex CLI 설치와 ChatGPT 로그인, Claude 키체인 접근, 서버 할당량 및 초기화권 동작, 오래된 데이터, CLI 탐색, 이전 앱 복사본에 관해 문서화했습니다.
- **명확한 출처 표기**: 포크 변경 사항 요약을 추가하고 원본 저장소의 스크린샷과 지원 링크를 명시했으며, 이 로컬 빌드를 설명하지 않는 배지를 제거했습니다.
- **검증**: Xcode 16.3 및 macOS 15.7.4에서 문서에 적힌 서명 덮어쓰기를 적용해 새 복제본을 빌드하고, 앱을 임시 설치 디렉터리로 복사한 뒤 임시 서명을 검증했으며 README 셸 블록의 문법을 검사했습니다. 데스크톱 입력 자동화는 사용하지 않았습니다.
- 전체 285개 테스트 통과(1개 건너뜀)

## 개발 기록 96: 실시간 Codex 사용량과 초기화권 조회

- **실시간 할당량**: 세션 로그 탐색과 예상 토큰 합계를 인증된 Codex App Server의 `account/rateLimits/read` 메서드로 교체했습니다. 각 새로고침은 모델 턴을 시작하지 않고 서버 비율, 기간 길이, 초기화 시각, 계정 요금제를 읽습니다.
- **초기화권**: 사용 가능한 초기화 횟수와 반환된 만료일을 표시합니다. 이 연동은 초기화권을 읽기만 하며 절대 사용하지 않습니다.
- **실패 처리**: 마지막으로 성공한 관측값을 오래된 데이터 경고 및 시각과 함께 보존하고, 오래된 결과는 사용 기록에서 제외하며, 첫 요청이 실패하면 사용량을 확인할 수 없다고 표시합니다.
- **프로세스 수명 주기**: 제한 시간이 있는 표준 입출력 초기화와 응답 읽기, 파일 끝 및 오류 처리, 프로세스 정리, nvm 설치를 포함한 그래픽 사용자 환경의 CLI 탐색을 추가했습니다.
- **검증**: 전송 계층 고정 데이터로 초기화, 조각난 응답, 알림, 시간 초과, 서버 오류를 다룹니다. 운영 Swift 클라이언트를 사용한 읽기 전용 확인에서 최소 PATH 환경을 포함해 주간 사용량 50%와 초기화권 2개가 반환되었습니다.
- 전체 285개 테스트 통과(1개 건너뜀)

## 개발 기록 95: 상세 팝업 너비 조정

- **상세 팝업 너비**: 더 간결한 메뉴 막대 상세 팝업을 위해 초기화 시각 레이아웃을 416pt에서 350pt로 줄였습니다.
- 전체 287개 테스트 통과

## 개발 기록 94: Codex 기간 매핑 수정 및 상세 팝업 단순화

- **Codex 사용량 기간 매핑**: 로컬 Codex `rate_limits`를 `window_minutes`에 따라 분류합니다. 이제 10,080분짜리 기본 기간은 잘못된 5시간 행과 오래된 캐시 데이터로 표시되지 않고, 단일 7일 행으로 표시됩니다.
- **상세 팝업 레이아웃**: 초기화 시각이 한 줄에 유지되도록 상세 팝업 너비를 320pt에서 416pt로 늘리고, Buy Me a Coffee 버튼과 해당 설정 스위치를 제거했습니다.
- **회귀 테스트**: Codex의 기본 7일 기간만 있는 경우, 제거된 후원 버튼 상태, 상세 팝업 너비를 검증하는 범위를 추가했습니다.
- 전체 287개 테스트 통과

## 개발 기록 93: 정확한 5시간 초기화 시각 표시

- **5시간 초기화 시각**: 이제 `MetricRow`가 남은 시간 바로 앞에 현지 초기화 시각을 `MM/dd HH:mm` 형식으로 표시하므로, 남은 시간을 계산하지 않고도 Claude 5시간 세션을 확인할 수 있습니다.
- **선별 표시**: 시각은 `5h`로 표시된 행에서만 활성화되며, 주간 및 다른 서비스 기간은 기존 레이아웃을 유지합니다.
- **회귀 테스트**: 명시적인 시간대를 사용한 시각 형식 검증을 추가했습니다.
- 전체 287개 테스트 통과

## 개발 기록 92: 알림 전달과 사용자 지정 소리 재생 시점 맞춤

- **알림 순서 재구성**: 이제 `AgentNotifyNotificationService`가 `UNNotificationRequest`를 먼저 게시한 뒤 사용자 지정 소리를 재생합니다. 알림 센터 카드 생성과 소리 알림 사이의 시각 차이를 줄입니다.
- **사용자 지정 소리 사전 확인**: `NotifySoundManager.canPlay(for:service:)`를 추가해 알림 내용을 게시하기 전에 사용자 지정 경로(`sound=nil`)와 시스템 기본값(`.default`) 중 하나를 선택할 수 있게 했습니다.
- **재생 실패 처리 강화**: 이제 `NotifySoundManager.play()` 및 `playTest()`는 재생이 시작되었다고 가정하지 않고 `AVAudioPlayer.play()`의 성공 여부를 확인합니다. 시작에 실패하면 더 이상 성공으로 보고하지 않습니다.
- **대체 동작**: 사용자 지정 소리를 선택했지만 알림 전달 후 재생에 실패하면, 소리 없는 알림을 피하기 위해 서비스가 대체 알림음을 재생합니다.
- **추가한 테스트**:
  - `AgentNotifyNotificationServiceBehaviorTests.testPostPlaysCustomSoundAfterNotificationRequestAdded`
  - `AgentNotifyNotificationServiceBehaviorTests.testPostTriggersFallbackSoundWhenCustomPlaybackFails`
  - `NotifySoundManagerTests.testCanPlayReturnsTrueWhenCategoryHasExistingFile`
  - `NotifySoundManagerTests.testCanPlayReturnsFalseWhenCategoryFilesAreMissing`
  - `NotifySoundManagerTests.testPlayReturnsFalseWhenAudioFileCannotBeDecoded`
- `./scripts/test.sh` 통과

## 개발 기록 91: 이전 개발 기록 보관

- **DEVLOG 분리**: 개발 기록 1–69와 대체된 개발 기록 70–76을 `DEVLOG-archive.md`로 옮겼습니다. 현재 코드베이스 상태를 반영하는 개발 기록 70–91만 남겨 DEVLOG.md를 811줄에서 약 190줄로 줄였습니다.
- 전체 279개 테스트 통과

## 개발 기록 90: Cursor, Copilot, Gemini 사용량 지표 캐시

- **Cursor/Copilot (`cachedOrThrow`)**: API 실패(네트워크 오류, 401 등) 시 초기화 시각이 지나지 않았다면 UserDefaults에서 마지막으로 캐시한 UsageMetric을 반환합니다. 이전에는 모든 API 오류가 즉시 예외를 발생시켜 ViewModel이 0을 표시했습니다.
- **Gemini (`resolveMetric`)**: 현재 일일 기간에 로그 이벤트가 없으면 일일 초기화 시각까지 캐시된 0이 아닌 값을 우선합니다. Codex와 같은 방식입니다(개발 기록 89).
- **테스트 격리**: 이제 세 테스트 모음 모두 테스트별 `UserDefaults(suiteName:)`를 사용해 테스트 간 캐시 오염을 방지합니다.
- 전체 279개 테스트 통과

## 개발 기록 89: 유휴 세션에서도 Codex 사용량 캐시 유지

- **유휴 세션 캐시**: 이제 `CodexUsageProvider`는 마지막 0이 아닌 사용량 지표를 UserDefaults(`codexUsageCache.fiveHour`, `codexUsageCache.weekly`)에 캐시합니다. rate_limits 기간이 오래된 상태가 되면(활성 세션 없음), 초기화 시각이 지날 때까지 캐시 값을 보존합니다. 이는 Claude 제공자의 기존 방식과 같습니다(개발 기록 35–36).
- **resolveMetric()**: 기간 해석을 캐시 로직으로 감싸는 새 메서드입니다. 0이 아닌 결과를 저장하고, 캐시 초기화 시각이 아직 미래라면 0보다 캐시 값을 우선합니다.
- **테스트 격리**: 이제 `CodexUsageProviderTests`는 테스트별 `UserDefaults(suiteName:)`를 사용해 테스트 간 캐시 오염을 방지합니다.
- **새 테스트**: `testPrefersCachedUsageWhenWindowBecomesStale`, `testCacheExpiredWhenResetTimePasses`
- 전체 279개 테스트 통과

## 개발 기록 88: 앱 여러 개 실행 방지

- **단일 인스턴스 보호**: `AppDelegate.terminateIfAlreadyRunning()`이 같은 번들 식별자를 가진 다른 프로세스를 `NSRunningApplication`에서 확인하고, 발견하면 `NSApp.terminate(nil)`을 호출합니다.
- **안전한 테스트 동작**: `XCTestConfigurationFilePath` 환경 변수가 있으면 검사를 건너뜁니다. 테스트 호스트가 번들 식별자를 공유하기 때문입니다.
- 전체 277개 테스트 통과

## 개발 기록 87: DMG 배경에 실행 안내 추가

- **두 단계 안내**: DMG 배경의 단일 "Drag to Applications" 문구를 번호가 있는 "1. Drag AgentBar to Applications"와 "2. Open AgentBar to get started" 두 단계로 바꿨습니다.
- **스크립트 재구성**: `load_font()`와 `draw_centered_text()` 도우미를 분리했습니다. 시각적 위계를 위해 2단계는 약간 더 작은 글꼴과 더 흐린 알파 값을 사용합니다.
- 전체 277개 테스트 통과

## 개발 기록 86: create-dmg를 사용한 꾸며진 DMG 설치 프로그램

- **`scripts/generate-dmg-background.py`**: 청회색 그라데이션, 갈매기표 화살표, "Drag to Applications" 안내 문구가 있는 1200x800 레티나 배경을 생성하는 Python3 및 Pillow 스크립트입니다.
- **`docs/assets/dmg-background@2x.png`**: 여러 릴리스에서 재사용할 수 있도록 미리 생성해 커밋한 배경 이미지입니다.
- **`scripts/create-styled-dmg.sh`**: `create-dmg` 래퍼로 600x400 창, (150,200)의 앱 아이콘, (450,200)의 Applications 끌어놓기 링크, 볼륨 아이콘, 숨겨진 `.app` 확장자를 구성합니다.
- **`scripts/release.sh`**: 단순한 `hdiutil create` 호출을 `create-styled-dmg.sh` 호출로 교체하고 `create-dmg` 사전 요구 사항 검사를 추가했습니다.
- 전체 277개 테스트 통과

## 개발 기록 85: v0.5 이후 안정성 재구성(기록 및 키체인)

- **UsageHistoryStore**: 스냅숏과 추가 전용 로그(`usage-history.events.jsonl`) 구조로 전환
  - 기록할 때 전체 스냅숏을 다시 쓰는 대신 로그 추가
  - 불러올 때 로그 재생
  - 이벤트 수 및 파일 크기 임곗값을 기준으로 압축(정렬, 스냅숏 저장, 로그 제거)
  - 날짜 및 보조 자료 갱신 또는 삽입을 인덱스 맵 기반으로 최적화
- **UsageHistoryDayRecord**: `secondarySampleCount` 필드 추가
  - 보조 자료 평균 계산의 분모를 `sampleCount`에서 분리해 희석 오류 방지
  - 이전 버전 데이터 디코딩과의 호환성 유지
- **UsageHistoryViewModel**: `refreshGeneration`과 취소 가능한 단일 `refreshTask` 도입
  - 겹치는 새로고침 요청에서 오래된 결과 반영 차단
  - 보조 자료 히트맵의 표본 수에 `secondarySampleCount` 사용
- **KeychainManager**: 불러오기 결과를 `LoadOutcome(value, shouldCache)`로 분리
  - 일시적인 키체인 오류(`errSecInteractionNotAllowed` 등)는 캐시하지 않음
  - 안정된 상태(`errSecItemNotFound` 등)만 캐시
- **추가한 테스트**
  - `UsageHistoryStoreTests`: 보조 자료 평균의 분모 분리 검증
  - `UsageHistoryViewModelTests`: 새로고침이 겹칠 때 최신 세대 결과를 우선하는지 검증
  - `UsageViewModelTests`: 키체인 프로세스 내부 캐시의 안정 상태 및 일시 오류 캐시 정책 검증
- `./scripts/test.sh` 통과

## 개발 기록 84: 사용량이 0인 대체 표시에도 요금제 이름 표시

- **UsageViewModel.storedPlanName(for:)**: fetchUsage()가 실패해도 서비스 이름 옆에 요금제 표시가 계속 나타나도록 Claude, Codex, Cursor의 요금제 이름을 UserDefaults에서 읽습니다.
- 전체 273개 테스트 통과

## 개발 기록 83: Codex 색상을 에메랄드에서 회색으로 변경

- **ServiceType darkColor/lightColor**: Codex 색상을 emerald-500/300에서 gray-500/300(`0.42, 0.45, 0.49` / `0.71, 0.73, 0.76`)으로 변경했습니다.
- 수정한 테스트: `testCodexDarkColorIsGray500`
- 전체 273개 테스트 통과

## 개발 기록 82: 기록 탭의 보조 자료 보기에서 5h/7d 구조가 아닌 서비스 숨김

- **ServiceType.hasFiveHourSevenDayStructure**: `fiveHourLabel == "5h" && weeklyLabel == "7d"`인지 확인하는 계산 속성입니다. Claude와 Codex만 해당하며, MCP 월간 기간은 7일 주기와 비교할 수 없으므로 Z.ai(MCP)는 제외됩니다.
- **UsageHistoryViewModel**: `hasFiveHourSevenDayStructure`에 따라 서비스를 걸러내며, `selectedWindow == .secondary`일 때 적용합니다.
- **수정한 테스트**: `testNon5h7dServiceIsExcludedFromSecondaryWindow`에서 보조 자료 보기에 Z.ai 패널이 없는지 검증합니다.
- 전체 273개 테스트 통과

## 개발 기록 81: 영구 불러오기 캐시로 키체인 권한 대화 상자 제거

- **KeychainManager 불러오기 캐시**: 프로세스 내부 `[String: CachedValue]` 캐시를 `load(account:)`에 추가했습니다. 첫 호출만 Security 프레임워크를 사용하며 이후 모든 호출은 SecItemCopyMatching 호출 없이 캐시 결과를 반환합니다. `save()` 또는 `delete()`를 호출할 때만 무효화됩니다.
- **KeychainManager dataProtection 건너뛰기**: 임시 서명에서 `errSecMissingEntitlement`가 감지되면 이후 호출은 dataProtection 저장소 질의를 완전히 건너뜁니다.
- 전체 273개 테스트 통과

## 개발 기록 80: 기록 가독성 개선 및 일일 추세선 추가

- 저장된 일일 최고 사용량 값을 이용하는 서비스별 `Daily Usage Trend` 꺾은선 차트를 히트맵 오른쪽에 추가했습니다.
- 날짜별 기록 저장을 확장해 최고 및 평균 `used` 값과 관련 단위 메타데이터를 보존합니다.
- 기록 탭 상단에 타일의 의미를 설명하는 안내 문구를 추가했습니다.
  - Daily Heatmap: `1 tile = 1 day`(왼쪽에 요일 눈금 표시)
  - 7d Cycle Consistency: `1 tile = 1 reset cycle`
- 주기 영역 제목에 타일의 의미를 명시했습니다.
- 계획 문서에 안내 문구 요구 사항을 추가했습니다.
- 빌드 및 테스트 통과

## 개발 기록 79: 기록 탭 개선 - 모든 서비스 보기 및 정렬

- 설정에서 `History` 탭을 가장 오른쪽으로 옮겼습니다(`Usage` -> `Notifications` -> `History`).
- `UsageHistoryViewModel`을 단일 서비스 상태에서 모든 서비스 패널을 관리하는 구조로 재구성했습니다.
  - `UsageHistoryServicePanel` 추가
  - 한 번의 새로고침으로 이용 가능한 모든 서비스의 패널 데이터 계산
  - 사용 빈도(활성 날짜)를 기준으로 패널 내림차순 정렬
  - 동률이면 일일 평균 최고 사용량, 안정적인 서비스 순서 차례로 비교
- `UsageHistoryTabView` 수정
  - 서비스 드롭다운 제거
  - 모든 서비스를 한 화면에 표시(서비스 영역을 세로로 쌓음)
  - 전체 기간 및 범위 조작 요소 유지
  - 서비스별 일일 히트맵 요약과 조건부 7일 주기 일관성 블록 유지
- `UsageHistoryViewModelTests`를 새 다중 패널 API에 맞게 수정하고 빈도 정렬 테스트를 추가했습니다.
- `docs/USAGE_HISTORY_IMPLEMENTATION_PLAN.md`를 사용자 화면 동작에 맞게 수정했습니다(모든 서비스, 빈도순, 가장 오른쪽의 History 탭).
- 빌드 및 테스트 통과

## 개발 기록 78: xctestplan을 사용한 테스트 실행 최적화

- **AgentBar.xctestplan(Fast)**: 느린 통합 테스트 클래스 3개(NotifySocketListenerLifecycleTests, HookScriptFallbackTests, AgentNotifyMonitorSocketReceiveTests)를 제외합니다. 병렬 실행을 활성화했습니다. 테스트 249개, 약 15초입니다.
- **AgentBarFull.xctestplan(Full)**: 전체 267개 테스트를 병렬로 실행합니다. 약 22초이며 커밋 전 검증용입니다.
- **공유 xcscheme**: Fast 계획을 기본값으로, Full 계획을 대안으로 연결하는 AgentBar.xcscheme을 만들었습니다.
- **CLAUDE.md 수정**: Build & Run 영역에 빠른, 전체, 단일 클래스 테스트 명령을 추가했습니다.
- **TEST_HOST 유지**: 테스트가 `@testable import AgentBar`를 사용하므로 TEST_HOST/BUNDLE_LOADER를 제거하면 링커 오류가 발생했습니다. 앱이 호스트하는 테스트 방식을 유지했으며, 속도 개선은 병렬화와 느린 테스트 제외에서 얻었습니다.
- 전체 267개 테스트 통과

## 개발 기록 77: 사용 기록 6단계 - 빌드 및 실행 인계

- `xcodebuild build -project AgentBar.xcodeproj -scheme AgentBar -configuration Debug -derivedDataPath build -quiet` 명령으로 디버그 앱을 다시 빌드했습니다.
- 실행 인계를 시도했습니다.
  - 기존 AgentBar 프로세스 종료(`pkill -x AgentBar`)
  - 앱 번들 다시 실행 시도(`open build/Build/Products/Debug/AgentBar.app`)
- 이 실행 환경에서는 `open`이 LaunchServices 오류 `-600`을 반환하고 바이너리 직접 실행도 즉시 종료되었으므로, 에이전트 쪽에서 사용자 화면의 지속 실행을 검증할 수 없었습니다.
- 로컬 검증용 빌드 결과물 경로를 전달했습니다: `build/Build/Products/Debug/AgentBar.app`

## 개발 기록 76: 사용 기록 5단계 - 테스트 범위

- `UsageHistoryStoreTests` 추가:
  - 날짜 기록의 최고 및 평균 집계
  - 보조 자료의 5분 구간 갱신 또는 삽입 동작
  - 보존 기간에 따른 정리(날짜 및 표본 기간)
  - 저장 후 불러오기 왕복
  - 손상된 저장소 백업 및 초기화
- `UsageHistoryViewModelTests` 추가:
  - 히트맵 셀 수와 단계 매핑
  - 일일 요약 계산
  - 7일 주기 묶기 및 요약 지표
  - 7일 주기가 아닌 패널의 비활성화 동작
- `UsageViewModelTests` 수정:
  - 성공한 제공자 결과만 기록에 저장하는지 검증
  - 모든 제공자가 실패했을 때 기록을 쓰지 않는지 검증
- `SettingsViewBehaviorTests`에 `SettingsTab.history` 검증 범위를 추가했습니다.
- `./scripts/test.sh`를 통해 테스트 모음 통과

## 개발 기록 75: 사용 기록 4단계 - 설정의 History 탭과 사용자 화면

- `UsageHistoryTabView`를 `AgentBar/Views/Settings/UsageHistoryTabView.swift`에 추가했습니다.
- `History` 탭을 `SettingsView`에 추가하고 서비스, 기간, 범위 조작 요소를 배치했습니다.
- 도구 설명, 범례, 요약 카드가 있는 기여도 형태의 `Daily Heatmap` 격자를 구현했습니다.
- 주기 막대와 요약 지표가 있는 조건부 `7d Cycle Consistency` 영역을 구현했습니다.
- 기록이 없거나 7일 주기 데이터가 충분하지 않을 때의 빈 상태를 추가했습니다.
- 빌드 통과

## 개발 기록 74: 사용 기록 3단계 - 기록 뷰 모델과 주기 분석

- `UsageHistoryViewModel`을 `AgentBar/ViewModels/UsageHistoryViewModel.swift`에 추가했습니다.
- 일일 히트맵 데이터 생성(`7 x weeks`)과 일일 요약 지표를 구현했습니다.
- 7일 일관성 분석을 위해 보조 표본 주기를 `resetAt` 기준으로 묶도록 구현했습니다.
- 주기 지표를 추가했습니다.
  - 완료율
  - 80% 및 100%에 도달하는 데 걸린 날짜 수
  - 높은 사용률 구간 시간(`>=80%`, 구간 상한 적용)
  - 현재 연속 완료 횟수
- 기록 새로고침을 `Notification.Name.usageHistoryChanged`에 연결했습니다.
- 빌드 통과

## 개발 기록 73: 사용 기록 2단계 - 조회 흐름 연동

- 이제 `UsageViewModel`이 의존성 주입을 위한 `historyStore: UsageHistoryStoreProtocol`을 받습니다.
- 이제 `fetchAllUsage()`가 제공자의 성공 및 실패 결과를 별도로 추적합니다.
- 성공한 조회 결과만 `historyStore.record(samples:recordedAt:)`를 통해 기록에 저장합니다.
- 실패 시 대신 표시하는 행(`zeroUsageData`)은 사용자 화면에 계속 보이지만 기록에는 저장하지 않습니다.
- 기록을 성공적으로 쓴 뒤 `Notification.Name.usageHistoryChanged` 알림을 보내도록 추가했습니다.
- 새로 추가한 기록 소스 파일을 빌드에 포함하도록 `xcodegen generate`로 Xcode 프로젝트를 다시 생성했습니다.
- 빌드 통과

## 개발 기록 72: 사용 기록 1단계 - 모델과 영구 저장소

- `UsageHistory` 모델을 `AgentBar/Models/UsageHistory.swift`에 추가:
  - `UsageHistoryDayRecord`
  - `UsageHistorySecondarySample`
  - `UsageHistoryStoreFile`(schema v2)
  - `UsageHistoryWindow`
- `UsageHistoryStore` 액터를 `AgentBar/Infrastructure/UsageHistoryStore.swift`에 추가하고 `UsageHistoryStoreProtocol`을 따르게 했습니다.
- `~/Library/Application Support/AgentBar/usage-history.json`에 영구 기록 저장소를 구현했습니다.
- 날짜 단위 집계, 보조 표본 수집, 보존 기간에 따른 정리, 원자적 JSON 쓰기를 구현했습니다.
- 손상된 파일 복구와 이전 schema v1에서 옮기는 경로를 추가했습니다.
- 빌드 통과

## 개발 기록 71: 유효한 캐시가 있어도 API 실패 시 Claude 7d 행이 사라지는 문제 수정

- **원인**: `fetchUsage()`가 예외를 발생시키면(예: 밤사이 OAuth 토큰 만료) `UsageViewModel.zeroUsageData()`가 `weeklyUsage: nil`을 반환했습니다. 이 때문에 캐시된 7일 데이터가 아직 유효해도(초기화 시각이 지나지 않음) 7d 행 전체가 숨겨졌습니다.
- **API 실패 시 캐시로 대체**: `cachedOrThrow(_:)`를 `ClaudeUsageProvider`에 추가했습니다. 모든 API 오류(401, 네트워크 등)에서 예외를 발생시키기 전에 UserDefaults 캐시를 확인합니다. 캐시된 기간 중 하나 이상(5h 또는 7d)의 유효한 초기화 시각이 아직 미래라면 예외 대신 캐시 값을 반환합니다.
- **동작**: 잠자기 이후 5h가 초기화되면 0%를 표시합니다. 7d가 여전히 유효하면 캐시된 비율을 표시합니다. 두 기간이 모두 만료되고 API도 실패하면 이전처럼 예외를 발생시킵니다.
- **추가한 테스트**: `testFallsBackToCacheOnAPIFailureWhenSevenDayCacheValid`(유효한 7d 캐시가 있는 401), `testFallsBackToCacheOnMissingCredentials`(유효한 7d 캐시가 있는 nil 토큰)
- 전체 227개 테스트 통과

## 개발 기록 70: 자산 카탈로그에 앱 아이콘 추가 및 README 수정

- **AppIcon 자산 카탈로그**: 모든 macOS 아이콘 크기(16–512@2x)가 있는 `Assets.xcassets/AppIcon.appiconset`을 만들고, 앱 번들에 아이콘이 포함되도록 Xcode 프로젝트에 PBXResourcesBuildPhase를 추가했습니다.
- **README.md**: 더 깔끔한 서비스 표, 기능 목록, 설치 및 빌드 영역으로 v0.4 기능 구성에 맞게 단순화했습니다.
- 전체 225개 테스트 통과
