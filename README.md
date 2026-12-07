# BB Moonlight (Backbone Edition)

> [moonlight-stream/moonlight-ios](https://github.com/moonlight-stream/moonlight-ios)를 기반으로 **iPhone 16 Pro + Backbone Pro** 환경에 맞춰 재설계한 가로 모드 전용 콘솔 스트리밍 런처입니다.

[![CI](https://github.com/dltkdgns00/moonlight-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkdgns00/moonlight-ios/actions/workflows/ci.yml)

---

## 주요 특징

- **백본 스타일 가로 전용 콘솔 대시보드**
  - 선택된 게임 커버 아트를 기반으로 한 풀스크린 동적 배경 블러 + 앰비언트 컬러 추출(`ConsoleTheme`)
  - 중앙 게임 스포트라이트, 하단 가로 스크롤 캐러셀, 미니멀 상단 HUD, 필터 탭(`전체` / `최근 플레이` / `즐겨찾기` / `숨김`)
  - Apple 기본 시스템 폰트(SF Pro) 및 SF Symbols 기반 컨트롤러 배지
- **Zero-Touch 100% 컨트롤러 내비게이션**
  - `ConsoleRootViewController` + `LauncherGamepadManager` + `ConsoleInputRouter`로 UIKit 포커스 엔진 간섭 없이 패드만으로 앱 진입부터 게임 실행·설정·호스트 전환·종료까지 조작
  - 게임 스트리밍 시작 시 런처 패드 점유 및 UI 효과음을 즉시 중단(`suspendForStreaming`)해 인게임 컨트롤러 입력과 충돌 없음
- **Quick Resume & 원격 전원 관리**
  - 마지막 연결 호스트(또는 단일 온라인 호스트)의 라이브러리로 즉시 진입
  - **UDP WOL + 사용자 지정 HTTP WOL URL** 병행 지원 (기기 `UserDefaults` 로컬 저장)
  - **외부 HTTP 원격 종료 URL** 지원 (실수 방지 확인 모달 + 기본 `취소` 포커스)
  - **Windows 잠금 화면 PIN 해제 매크로:** iPhone **Keychain**에 저장한 PIN으로 `Desktop` 화면 노출 없이 로딩 화면 뒤에서 자동 잠금 해제 후 선택한 게임 바로 실행
- **Playnite 방식 JSON 테마 엔진 & 콘솔 사운드**
  - 내장 테마 3종 (`Backbone Moonlight`, `Moonlight Pure Ambient`, `OLED Pitch Black`) + `파일 앱 > Documents/Themes/*.json` 외부 테마 핫 리로드 지원
  - 백그라운드 직렬 큐에서 동작하는 저지연 합성 UI 효과음 (`ConsoleSoundEngine`, 설정에서 On/Off 가능)
- **Moonlight 스트리밍 코어 100% 유지**
  - `moonlight-common-c`, 하드웨어 비디오 디코더(HEVC/AV1/HDR10), 오디오/암호화/페어링/네트워크 파이프라인은 원본 Moonlight 그대로 유지 (`Moonlight TV` tvOS 타깃은 제거)

---

## 컨트롤러 조작 가이드

| 입력 | 메인 대시보드 | 호스트 전환 (`B`) | 설정 (`≡`) |
|---|---|---|---|
| **D-Pad ← / →** 또는 **좌측 스틱** | 게임 카드 탐색 (길게 누르면 가속) | 호스트/유틸리티 카드 이동 | 좌/우 값 조절 |
| **D-Pad ↑** | PC 원격 종료 확인창 열기 (온라인 시) | 이전 카드 이동 | 위 항목 이동 |
| **D-Pad ↓** | — | 다음 카드 이동 | 아래 항목 이동 |
| **L1 / R1** | 필터 탭 전환 (`전체` / `최근` / `즐겨찾기`) | — | 설정 카테고리 전환 |
| **A (하단)** | 게임 즉시 실행 / 이어하기 | 호스트 선택 / 유틸 실행 | 항목 적용 / 토글 |
| **B (우측)** | 호스트 전환 오버레이 열기 | 대시보드로 복귀 | 저장 후 닫기 |
| **X (좌측)** | 게임 옵션 (`잠금 해제 후 실행`, 즐겨찾기, 숨김, 종료) / 오프라인 시 WOL | 전원·URL·PIN·삭제 관리 | — |
| **Y (상단)** | 앱 목록·서버 상태 새로고침 | 네트워크 재스캔 | iPhone 16 Pro 최적 프리셋 |
| **Menu (`≡`)** | 설정 열기 | 설정 열기 | 저장 후 닫기 |

> **스트리밍 중 키보드:** 화면을 세 손가락으로 탭하면 iOS Liquid Glass 스타일 키보드 툴바(`Win`, `Esc`, `Tab`, `Shift`, `Ctrl`, `Alt`, `Del`)가 열립니다.

---

## 개인 설정 등록 (기기에만 로컬 저장)

보안을 위해 외부 서버 URL, 토큰, Windows PIN은 코드에 포함하지 않고 앱 내부에만 저장합니다.

- **HTTP WOL URL / HTTP 종료 URL:** `설정 → 테마 & 콘솔` 또는 `호스트 선택(B) → 관리(X)`에서 등록 (기기 `UserDefaults` 저장, UI에서는 쿼리 토큰 마스킹)
- **Windows PIN:** `설정 → 테마 & 콘솔 → Windows PIN 설정` 또는 `호스트 선택(B) → 관리(X)`에서 등록 (iPhone Keychain 암호화 저장)

---

## 빌드 및 iPhone 설치 방법

### 1. 저장소 클론 및 프로젝트 열기
```bash
git clone --recursive https://github.com/dltkdgns00/moonlight-ios.git
cd moonlight-ios
```
이미 클론한 경우 서브모듈을 먼저 동기화하세요:
```bash
git submodule update --init --recursive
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

- 본 프로젝트는 [Moonlight iOS](https://github.com/moonlight-stream/moonlight-ios) (GPLv3)를 포크해 개인용으로 커스터마이징한 저장소입니다.
- 원격 스트리밍 프로토콜 및 코어 구현은 Moonlight Stream 팀과 Sunshine 기여자들에게 저작권이 있습니다.
