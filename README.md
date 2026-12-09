<p align="center">
  <img src="Support/AppIcon.png" width="160" alt="MiniIsland 아이콘">
</p>

<h1 align="center">MiniIsland</h1>

<p align="center">MacBook 노치를 iPhone의 Dynamic Island처럼 쓰게 해 주는 macOS 앱</p>

---

## 기능

### 지금 재생 중
- Music·Spotify에서 재생 중인 곡을 노치 옆에 앨범 아트와 파형으로 표시합니다.
- 섬을 클릭하면 펼쳐지고, 앨범 아트·곡 정보·진행 막대·재생 제어가 나타납니다.
- 곡이 바뀌면 앨범 아트가 좌우로 흐려지며 넘어갑니다.

### 알림
시스템 이벤트를 섬에서 잠깐 보여 줍니다. 여러 알림이 겹치면 순서대로 보여 주고, 볼륨처럼 직접 조작하는 알림은 먼저 보여 줍니다.

| 종류 | 내용 |
| --- | --- |
| 볼륨·화면 밝기 | 키를 누르면 시스템 HUD 대신 섬에 표시 |
| 입력 소스 | 한/영 전환 |
| 전원 | 충전 시작, 배터리 부족 |
| 잠금 해제 | 화면 잠금 해제 |
| 블루투스 기기 | AirPods 등 연결·해제 |

### 검색
- `⌘Space` 또는 `⌥Space`로 섬에서 바로 앱·파일·웹을 검색합니다.
- 웹 검색어 추천을 켜면 입력 중에 추천 검색어가 나타납니다.
- 결과 맨 아래의 **AI에게 묻기** 줄을 고르면 검색어를 Claude나 ChatGPT에 질문으로 넘깁니다.
  - Claude: 데스크톱 앱이 있으면 앱의 새 대화 입력창에, 없으면 claude.ai에 질문을 채웁니다. 보내기는 직접 누릅니다.
  - ChatGPT: 브라우저에서 chatgpt.com을 열고 질문을 보냅니다.

### 그 밖에
- 상단 메뉴가 많은 앱에서 메뉴가 노치 쪽까지 닿으면 섬을 접어 메뉴를 가리지 않습니다.
- 펼쳐질 때 트랙패드 햅틱과 뒤쪽 블러가 적용됩니다.
- 대기 상태 CPU 사용량은 0.1% 안팎입니다. 파형 애니메이션은 Core Animation이 처리합니다.

## 설정

섬을 **우클릭 → 설정…** 으로 엽니다.

- **일반**: 로그인 시 자동 실행, 햅틱, 외부 모니터 대신 주 디스플레이에 표시, 메뉴가 겹칠 때 숨기기
- **음악**: 대상 앱(자동 / Music / Spotify)
- **알림**: 종류별 켜기·끄기, 볼륨·밝기 키 가로채기
- **검색**: 단축키, 웹 검색어 추천, AI에게 묻기(Claude / ChatGPT / 끄기)

## 요구 사항

- macOS 14 이상
- 노치가 있는 MacBook 권장 (노치가 없는 화면에서는 화면 위 가운데에 표시)
- Swift 6 툴체인 (Xcode 16 이상 또는 Command Line Tools)

## 빌드와 설치

```bash
git clone https://github.com/sir0n08/MiniIsland.git
cd MiniIsland
./scripts/bundle.sh
```

`build/MiniIsland.app`이 만들어집니다. 응용 프로그램 폴더로 복사해서 실행합니다.

```bash
ditto build/MiniIsland.app /Applications/MiniIsland.app
open /Applications/MiniIsland.app
```

Dock 아이콘이 없는 앱입니다. 끄려면 섬을 우클릭하고 **MiniIsland 종료**를 누릅니다.

### 서명

`bundle.sh`는 로그인 키체인에 `MiniIsland Local Signing`이라는 코드 서명 인증서가 있으면 그것으로 서명하고, 없으면 ad-hoc으로 서명합니다.

ad-hoc 서명은 빌드할 때마다 서명이 바뀌어 손쉬운 사용·블루투스 권한이 풀립니다. 자주 다시 빌드한다면 키체인 접근에서 같은 이름의 자체 서명 코드 서명 인증서를 만들어 두면 권한이 유지됩니다.

## 권한

| 권한 | 용도 | 없으면 |
| --- | --- | --- |
| 손쉬운 사용 | 볼륨·밝기 키 가로채기, 메뉴 겹침 감지 | 시스템 HUD가 그대로 뜨고 메뉴를 가릴 수 있음 |
| 자동화 (Music, Spotify) | 재생 정보 읽기와 재생 제어 | 지금 재생 중이 표시되지 않음 |
| 블루투스 | 기기 연결·해제 알림 | 기기 알림이 뜨지 않음 |

권한을 줬는데도 동작하지 않으면 시스템 설정의 해당 목록에서 MiniIsland를 **−** 로 지운 뒤 다시 허용합니다.

## 프로젝트 구조

```
Sources/MiniIsland/
├── main.swift            # 앱 시작, 패널, 단축키, 우클릭 메뉴
├── IslandModel.swift     # 섬 상태와 알림 대기열
├── AppSettings.swift     # 사용자 설정
├── Services/             # 재생 정보, 볼륨, 밝기, 전원, 블루투스, 입력 소스, 메뉴 겹침, 검색
└── Views/                # 섬, 펼친 화면, 플레이어, 검색, 설정 화면
Support/
├── Info.plist
├── AppIcon.icns
└── AppIcon.png           # 아이콘 원본 (1024px)
scripts/bundle.sh         # 빌드, 번들, 서명
```
