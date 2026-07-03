# Tapirs PRD

## 1. 개요

**Tapirs**는 macOS 메뉴바에서 Claude Code 1개 계정과 Codex 2개 계정의 quota 상태를 간단히 확인하는 네이티브 앱이다.

앱의 핵심 목적은 토큰 사용량 분석이나 비용 리포트가 아니라, 각 계정의 **5시간(5h) quota**와 **1주(1w) quota** 중 가장 위험한 상태를 즉시 보여주는 것이다.

## 2. 문제 정의

Claude Code와 Codex를 여러 계정으로 사용할 때 현재 남은 quota를 확인하려면 각 도구나 계정 상태를 따로 확인해야 한다.

특히 Codex 계정이 2개인 경우 어떤 계정의 5h 또는 1w limit이 먼저 위험해지는지 빠르게 알기 어렵다. 사용자는 복잡한 대시보드보다 macOS 메뉴바에서 가장 중요한 신호 하나를 보고 싶다.

## 3. 목표

- macOS 메뉴바에서 전체 계정 중 **가장 낮은 남은 quota percentage**를 표시한다.
- 메뉴바 항목 클릭 시 Claude 1개 계정과 Codex 2개 계정의 5h / 1w 상세 정보를 보여준다.
- quota가 warning / critical / exhausted 상태가 되면 메뉴바 색상과 macOS 알림으로 알려준다.
- 가능한 한 작고 조용한 네이티브 macOS 앱으로 만든다.

## 4. 비목표

- 비용 분석, 토큰 리포트, 프로젝트별 사용량 분석은 MVP 범위가 아니다.
- 웹 대시보드, 리더보드, 히스토리 차트는 MVP 범위가 아니다.
- Windows, Linux 지원은 MVP 범위가 아니다.
- Claude Desktop 또는 ChatGPT 웹 사용 내역의 세부 토큰 분석은 목표가 아니다.

## 5. 대상 사용자

- macOS에서 Claude Code와 Codex를 함께 사용하는 개인 사용자
- Claude Code 계정 1개와 Codex 계정 2개를 번갈아 쓰는 사용자
- 메뉴바에서 quota 위험 상태만 빠르게 보고 싶은 사용자

## 6. 핵심 사용자 시나리오

1. 사용자는 macOS를 켠다.
2. Tapirs가 자동 실행되어 메뉴바에 표시된다.
3. 메뉴바에는 전체 quota window 중 가장 낮은 남은 비율만 표시된다.
4. 예: `T 09`
5. 사용자는 `09`를 보고 현재 가장 위험한 quota가 9% 남았음을 안다.
6. 메뉴바 항목을 클릭한다.
7. 팝오버에서 어떤 계정과 어떤 window가 9%인지 확인한다.
8. 필요하면 수동 새로고침을 누른다.

## 7. 메뉴바 표시 정책

### 7.1 기본 표시

메뉴바에는 하나의 compact 값만 표시한다.

```text
T 09
```

- `T`: Tapirs 앱 식별자
- `09`: 전체 추적 대상 중 가장 낮은 remaining percentage

### 7.2 표시 값 계산

표시 값은 아래 6개 값의 최솟값이다.

```text
min(
  Claude 5h,
  Claude 1w,
  Codex A 5h,
  Codex A 1w,
  Codex B 5h,
  Codex B 1w
)
```

예:

```text
Claude   5h 82%   1w 41%
Codex A  5h 55%   1w 77%
Codex B  5h 09%   1w 31%
```

메뉴바 표시:

```text
T 09
```

### 7.3 색상 상태

| 상태 | 조건 | 메뉴바 표시 |
| --- | --- | --- |
| Normal | 31% 이상 | 기본 색상 |
| Warning | 11% 이상 30% 이하 | 주황 계열 |
| Critical | 1% 이상 10% 이하 | 빨강 계열 |
| Exhausted | 0% | 빨강 계열 + 알림 |
| Unknown | 값을 읽을 수 없음 | `T --` |

## 8. 팝오버 상세 화면

메뉴바 항목 클릭 시 작은 팝오버를 연다.

```text
Tapirs

Most constrained
Codex B 5h    09% left    resets 20:05

Claude
5h 82% left   resets 14:20
1w 41% left   resets Jul 08

Codex A
5h 55% left   resets 18:12
1w 77% left   resets Jul 09

Codex B
5h 09% left   resets 20:05
1w 31% left   resets Jul 10

Last refresh 2m ago
Refresh
Quit
```

### 8.1 상세 화면 요구사항

- 각 계정별로 5h / 1w remaining percentage를 표시한다.
- reset 시간이 있으면 표시한다.
- 데이터가 오래되었으면 마지막 갱신 시각 또는 마지막 관측 시각을 표시한다.
- 가장 낮은 quota window를 상단에 따로 강조한다.
- `Refresh` 버튼으로 즉시 새로고침할 수 있다.
- `Quit` 버튼으로 앱을 종료할 수 있다.

## 9. 알림 요구사항

### 9.1 메뉴바 시각 알림

- Warning 이하 상태에서는 메뉴바 표시 색상을 바꾼다.
- Critical 이하 상태에서는 더 강한 색상을 사용한다.
- Unknown 상태에서는 `T --`를 표시한다.

### 9.2 macOS 알림

아래 이벤트에서 macOS notification을 보낸다.

- 특정 quota window가 Warning threshold 이하로 처음 내려감
- 특정 quota window가 Critical threshold 이하로 처음 내려감
- 특정 quota window가 0%에 도달함
- 특정 quota window가 reset되어 다시 사용 가능해짐

### 9.3 알림 중복 방지

- 같은 계정, 같은 window, 같은 threshold에 대해서는 반복 알림을 보내지 않는다.
- reset 이후 threshold 상태가 새로 시작되면 다시 알림을 보낼 수 있다.

## 10. 데이터 소스

### 10.1 Claude Code

목표:

- Claude Code 1개 계정의 5h / 1w remaining quota를 읽는다.

선호 방식:

- Claude Code가 macOS Keychain에 저장한 OAuth 정보를 사용한다.
- Anthropic usage endpoint에서 server-side quota 상태를 가져온다.

주의:

- OAuth token과 refresh token은 UI에 표시하지 않는다.
- token은 로그에 남기지 않는다.
- endpoint rate limit을 고려해 과도하게 polling하지 않는다.

### 10.2 Codex

목표:

- Codex 2개 계정의 5h / 1w remaining quota를 읽는다.

후보 방식:

1. CodexBar 계열 방식처럼 계정별 OAuth와 quota snapshot을 관리한다.
2. 기존 CodexBar가 생성한 로컬 snapshot 파일을 읽는다.
3. Codex 로컬 로그의 `rate_limits` 또는 response header snapshot을 보조 정보로 읽는다.

MVP 결정:

- Codex 다중 계정은 로컬 로그만으로 충분하지 않을 수 있으므로, 계정별 auth snapshot 또는 CodexBar 호환 snapshot을 우선 고려한다.
- 구현 초기에는 수동 구성 파일로 Codex A / Codex B의 snapshot 경로를 지정할 수 있게 한다.

## 11. 설정

MVP 설정 항목:

- Claude 계정 활성화 여부
- Codex A 활성화 여부
- Codex B 활성화 여부
- Codex A 표시 이름
- Codex B 표시 이름
- Warning threshold 기본값: 30%
- Critical threshold 기본값: 10%
- 새로고침 주기 기본값: 10분
- 로그인 시 자동 실행 여부

초기 버전에서는 설정 UI를 최소화하고, 필요하면 JSON 또는 plist 기반 설정으로 시작할 수 있다.

## 12. 기술 선택

### 12.1 플랫폼

- Swift
- AppKit 또는 SwiftUI + AppKit bridge
- macOS menu bar app

### 12.2 주요 macOS API

- `NSStatusItem`: 메뉴바 항목
- `NSPopover`: 상세 팝오버
- Keychain Services: Claude OAuth 정보 접근
- `URLSession`: usage endpoint 호출
- `UserNotifications`: macOS 알림
- `Launch Services` 또는 `ServiceManagement`: 로그인 시 자동 실행

### 12.3 패키징

- 초기 개발은 Swift Package 또는 Xcode project 중 하나로 시작한다.
- MVP는 ad-hoc signed `.app`으로 로컬 설치 가능하게 한다.
- 이후 필요하면 Sparkle 업데이트를 검토한다.

## 13. 개인정보 및 보안

- OAuth token, refresh token, cookie, API key를 UI에 표시하지 않는다.
- 민감한 값은 로그에 남기지 않는다.
- 계정 이메일을 표시해야 하면 마스킹한다.
- 외부 서버로 사용량 데이터를 업로드하지 않는다.
- 모든 quota 계산은 로컬 또는 각 provider의 공식/내부 usage response에서만 수행한다.
- Codex 계정 전환 기능은 MVP 범위에서 제외한다. 필요 시 별도 검토한다.

## 14. 새로고침 정책

- 백그라운드 자동 새로고침 기본값: 10분
- 팝오버 열기 시 데이터가 5분보다 오래되었으면 새로고침 시도
- `Refresh` 버튼은 즉시 새로고침
- API rate limit 또는 네트워크 실패 시 기존 값을 유지하고 stale 상태를 표시
- Codex 로그 기반 값은 passive snapshot일 수 있으므로 마지막 관측 시각을 표시

## 15. MVP 범위

MVP에 포함:

- macOS 메뉴바 앱
- 메뉴바에 최저 remaining percentage 표시
- Claude 1개 계정 표시
- Codex 2개 계정 표시
- 5h / 1w 상세 팝오버
- Warning / Critical / Exhausted 상태 표시
- macOS 알림
- 수동 새로고침
- 기본 설정

MVP에서 제외:

- 비용 계산
- 토큰 사용량 리포트
- 프로젝트별 분석
- 계정 전환
- 클라우드 동기화
- 차트
- 팀 기능

## 16. 성공 기준

- 메뉴바에서 현재 가장 위험한 quota 상태를 1초 안에 이해할 수 있다.
- 팝오버에서 3개 계정의 5h / 1w 상태를 한 화면에서 확인할 수 있다.
- 앱이 하루 종일 켜져 있어도 CPU와 메모리 사용량이 낮다.
- token 또는 민감한 auth 정보가 UI와 로그에 노출되지 않는다.
- 네트워크 실패나 stale data 상황에서 사용자가 상태를 오해하지 않는다.

## 17. 리스크

- Claude 또는 Codex의 usage endpoint 형식이 바뀔 수 있다.
- Codex 다중 계정 quota는 공식 API가 없으면 구현이 불안정할 수 있다.
- Keychain 접근 권한과 code signing 설정이 개발/배포에서 번거로울 수 있다.
- 메뉴바 색상만으로 상태를 표현하면 접근성 문제가 생길 수 있다.

## 18. 열린 질문

- Codex 2개 계정의 quota source를 직접 관리할지, CodexBar snapshot 호환 방식으로 시작할지 결정해야 한다.
- Claude usage endpoint 접근 방식과 token refresh 흐름을 실제 환경에서 검증해야 한다.
- 메뉴바 표시를 `T 09`로 고정할지, icon-only 모드를 설정으로 제공할지 결정해야 한다.
- 이메일 또는 계정 별칭을 어디까지 UI에 표시할지 결정해야 한다.

## 19. 1차 구현 순서

1. Swift menu bar skeleton 생성
2. `NSStatusItem`에 `T --` 표시
3. mock quota provider 구현
4. 팝오버 UI 구현
5. 최저 remaining percentage 계산 로직 구현
6. threshold 색상과 notification 구현
7. Claude provider 연결
8. Codex provider 연결
9. Launch at login 추가
10. 로컬 패키징 스크립트 작성
