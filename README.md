# BB Moonlight (Backbone Edition)

> [moonlight-stream/moonlight-ios](https://github.com/moonlight-stream/moonlight-ios)를 기반으로 **Backbone Pro 및 다양한 물리 컨트롤러**에 최적화해 재설계한 가로 모드 전용 콘솔 스트리밍 런처입니다.

[![CI](https://github.com/dltkdgns00/moonlight-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkdgns00/moonlight-ios/actions/workflows/ci.yml)

---

## 주요 특징

- **백본 스타일 가로 전용 콘솔 대시보드**
  - 선택된 게임의 커버 또는 와이드 히어로 아트를 기반으로 한 풀스크린 동적 배경 + 앰비언트 컬러 추출(`ConsoleTheme`)
  - 중앙 게임 스포트라이트, 하단 가로 캐러셀 / **5열 그리드 뷰 전환**, 미니멀 상단 HUD, 필터 탭(`전체` / `최근 플레이` / `즐겨찾기` / `숨김`) 및 **라이브러리 검색**
  - 상단 컨트롤러 HUD에 **브랜드별 엠블럼**(Backbone · Xbox · PlayStation · 8BitDo · Nintendo), **직결(USB-C) vs 블루투스 아이콘**, **실시간 배터리 잔량/충전 상태** 표시
- **인스트림 콘솔 퀵 메뉴 & 홈 버튼 원형 게이지**
  - 스트리밍 중 컨트롤러 **Home 버튼**(Backbone 버튼 길게 누르기 포함) 또는 **`L1 + R1 + Menu`**를 꾹 누르면 화면 중앙에 연결된 컨트롤러 브랜드 아이콘과 **원형 진행 게이지**가 차오릅니다.
  - 게이지가 꽉 차면 게임 입력을 안전하게 차단하고 우측 **Quick Menu**를 엽니다 (`D-Pad` + `A`/`B` Zero-Touch 지원):
    - 성능 통계 오버레이 실시간 켜기/끄기
    - 소프트 키보드 토글 및 저장된 **Windows PIN 바로 입력**
    - 온스크린 터치 컨트롤 단계 전환 / 호스트 Guide 버튼 전송
    - 스트리밍 연결 해제 / 실행 중인 앱 종료 후 복귀 / 호스트 PC 원격 종료(HTTP)
  - 한글/IME 조합 보호(`markedTextRange`) 및 직렬 키보드 이벤트 큐로 안정적인 소프트 키보드 타이핑 지원
- **Zero-Touch 100% 컨트롤러 내비게이션**
  - `ConsoleRootViewController` + `LauncherGamepadManager` + `ConsoleInputRouter`로 UIKit 포커스 엔진 간섭 없이 패드만으로 앱 진입부터 게임 실행·설정·호스트 전환·종료까지 조작
  - 게임 스트리밍 시작 시 런처 패드 점유 및 UI 효과음을 즉시 중단(`suspendForStreaming`)해 인게임 컨트롤러 입력과 충돌 없음
- **Quick Resume · 안전한 WOL · 자동 잠금 해제**
  - 마지막 연결 호스트(또는 단일 온라인 호스트)의 라이브러리로 즉시 진입
  - 오프라인 PC 카드/버튼 조작 시 **항상 확인 모달**을 띄워 실수로 PC가 켜지는 것을 방지
  - **"PC 깨우고 게임 자동 실행"** 선택 시 상단/배너에 **깨우는 중 경과 시간(`Xs`)**이 표시되며, PC가 온라인이 되면 저장된 PIN으로 자동 잠금 해제 후 선택한 게임을 바로 실행
  - 잠금 해제 매크로 시 사용자 설정 해상도/FPS/코덱을 그대로 유지하고 충분한 세션 정리 시간을 확보해 800×400 해상도 폴백 방지
- **고해상도 아트워크 & 기기 자동 감지 프리셋**
  - `파일 앱 > Moonlight > BoxArt` / `HeroArt` 로컬 고해상도 커버/와이드 배너 지원 및 선택형 **SteamGridDB API 키**(Keychain 저장) 자동 다운로드 지원
  - 연결된 iPhone/iPad의 디스플레이 해상도, 최대 주사율(120Hz/60Hz), HDR10 및 디코더(AV1/HEVC) 지원 여부를 자동 감지해 최적 스트리밍 프리셋 원클릭 적용
  - 내장 테마 3종 + `파일 앱 > Documents/Themes/*.json` Playnite 방식 외부 테마 핫 리로드 + 직렬 PCM UI 효과음(`ConsoleSoundEngine`)
- **Moonlight 스트리밍 코어 100% 유지**
  - `moonlight-common-c`, 하드웨어 비디오 디코더(HEVC/AV1/HDR10), 오디오/암호화/페어링/네트워크 파이프라인은 원본 Moonlight 그대로 유지 (`Moonlight TV` tvOS 타깃은 제거)

---

## 컨트롤러 조작 가이드

| 입력 | 메인 대시보드 | 호스트 전환 (`B`) | 설정 (`≡`) | 인스트림 퀵 메뉴 |
|---|---|---|---|---|
| **D-Pad ← / →** 또는 **좌측 스틱** | 게임 탐색 (길게 누르면 가속) | 호스트/유틸 카드 이동 | 좌/우 값 조절 | — |
| **D-Pad ↑ / ↓** | 그리드 뷰 행 이동 / PC 원격 종료(`↑`) | 이전/다음 카드 이동 | 위/아래 항목 이동 | 메뉴 항목 이동 |
| **L1 / R1** | 필터 탭 전환 (`전체`/`최근`/`즐겨찾기`) | — | 설정 카테고리 전환 | — |
| **L2 / R2** | 5칸씩 빠른 점프 스크롤 | — | — | — |
| **A (하단)** | 게임 실행 / 오프라인 PC 깨우기 확인 | 호스트 선택 / 유틸 실행 | 항목 적용 / 토글 | 메뉴 항목 실행 |
| **B (우측)** | 호스트 전환 오버레이 열기 | 대시보드로 복귀 | 저장 후 닫기 | 퀵 메뉴 닫기 |
| **X (좌측)** | 게임 옵션 (`잠금 해제 후 실행`, 즐겨찾기, 숨김, 종료) / 오프라인 WOL | 전원·URL·PIN·삭제 관리 | — | — |
| **Y (상단)** | 앱 목록·서버 상태 새로고침 | 네트워크 재스캔 | 내 기기 최적 프리셋 | — |
| **Menu (`≡`)** | 설정 열기 | 설정 열기 | 저장 후 닫기 | 퀵 메뉴 닫기 |
| **Home 길게 누르기** (`L1+R1+Menu`) | — | — | — | 원형 게이지 → 퀵 메뉴 열기 |

> **스트리밍 중 키보드:** 화면을 세 손가락으로 탭하거나 **인스트림 퀵 메뉴 → 소프트 키보드**를 선택하면 iOS Liquid Glass 스타일 키보드 툴바(`Win`, `Esc`, `Tab`, `Shift`, `Ctrl`, `Alt`, `Del`)가 열립니다.

---

## 개인 설정 및 고해상도 아트 등록 (기기에만 로컬 저장)

보안을 위해 외부 서버 URL, 토큰, Windows PIN, API 키는 코드에 포함하지 않고 앱 내부에만 저장합니다.

- **HTTP WOL URL / HTTP 종료 URL:** `설정 → 테마 & 콘솔` 또는 `호스트 선택(B) → 관리(X)`에서 등록 (기기 `UserDefaults` 저장, 예: `https://example.com/wol?token=...`)
- **Windows PIN:** `설정 → 테마 & 콘솔 → Windows PIN 설정` 또는 `호스트 선택(B) → 관리(X)`에서 등록 (iPhone **Keychain** 암호화 저장)
- **고해상도 커버/히어로 아트:**
  - 수동: `파일 앱 > 나의 iPhone > BB Moonlight > BoxArt` (커버) 또는 `HeroArt` (배경 배너) 폴더에 `<앱 이름>.png` 또는 `<AppID>.png` 배치
  - 자동 (선택): `설정 → 테마 & 콘솔 → 고해상도 아트 (SteamGridDB)`에 API 키 등록 (Keychain 저장)

---

## 빌드 및 iPhone 설치 방법

### 1. 저장소 클론 및 의존성 준비
```bash
git clone --recursive https://github.com/dltkdgns00/moonlight-ios.git
cd moonlight-ios
python3 setup-deps.py
```
이미 클론한 경우 서브모듈 동기화 및 프리빌드 의존성을 다운로드하세요:
```bash
git submodule update --init --recursive
python3 setup-deps.py
```
이후 `Moonlight.xcodeproj`를 Xcode에서 엽니다.

### 2. 서명 설정 (실기기 설치 시)
1. 왼쪽 네비게이터 상단 **Moonlight** 프로젝트 선택 → **Signing & Capabilities** 탭
2. **Team**에서 본인의 Apple 계정 선택
3. 필요 시 **Bundle Identifier**를 고유 값으로 변경 (`기본값: kr.sldev.moonlight`, 앱 표시 이름 `BB Moonlight`)

### 3. Release 모드로 iPhone에 직접 설치
1. Xcode 상단 스킴 **`Moonlight`** 클릭 → **`Edit Scheme...`** (`⌘ + <`)
2. **`Run → Info → Build Configuration`**을 **`Release`**로 변경
3. 상단 기기 선택에서 연결된 iPhone 지정 후 **`⌘R`** 실행
4. 앱이 실행되면 Xcode의 **`■` (Stop)** 버튼을 눌러 디버거를 분리하면 단독 실행 상태로 폰에 유지됩니다.
   - 무료 Apple 계정(Personal Team)은 설치 후 **7일**, 유료 Apple Developer 계정은 **1년**간 유효합니다.

---

## 라이선스 및 원작자

- 본 프로젝트는 [Moonlight iOS](https://github.com/moonlight-stream/moonlight-ios) (GPLv3)를 포크해 커스터마이징한 저장소입니다.
- 원격 스트리밍 프로토콜 및 코어 구현은 Moonlight Stream 팀과 Sunshine 기여자들에게 저작권이 있습니다.
