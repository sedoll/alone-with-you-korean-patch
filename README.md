# Alone With You 비공식 한글패치

**Alone With You** (Epic Games Store / Steam PC판)용 비공식 한국어 패치입니다.
메인 스토리, 홀로심(Holo-sim) 데이트 대화, 조사 아이템 설명, 터미널 메시지, UI·메뉴·옵션·엔딩 크레딧까지 게임 내 영어 텍스트 **5,266개**를 한국어로 옮겼습니다.

- 대상: PC판 `AloneWithYou.exe` / `data.win` (Epic Games Store `v1.0.6`에서 검증 완료, Steam판 호환)
- 고유 문자열 **5,266개** 번역 (AI 기계 번역 기반 + 용어집·말투 통일)
  - 게임 내 줄바꿈(`#`, `##`), 문자열 결합 여백, 버튼 아이콘 간격 100% 보존
  - 인게임 영문 키보드 퍼즐 비밀번호(`FILTER`, `PIERRE`, `WILLIAM`, `RABBITS`, `CASTLES`, `MEDFILES`, `SHIBA`, `THIS JOB SUCKS`, `0A3B9C6J`)는 진행 막힘이 없도록 영문 원문을 함께 표기
- 폰트: 네이버 **나눔손글씨 고딕 아니고 고딩** (`Nanum GoDigANiGoGoDing`) 적용
  - 게임 내 14개 폰트(`font_diag`, `font_diag_bold`, `font_menus`, `font_titles`, `font_credits`, `font_dayTitle` 및 모바일/휴대용 변형 포함)를 번역문에 사용된 **1,149개** 전체 글리프(누락 문자 0개)로 비트맵 아틀라스화
- 원본 `data.win`은 수정 전 자동으로 `data.win.bak`으로 백업되며, `uninstall.bat` 실행 한 번으로 즉시 원상 복구됩니다.

> 번역은 AI 기계 번역(Gemini)을 바탕으로 제작되었습니다. 어색한 문장이나 오역을 발견하시면 [이슈](../../issues)로 알려 주세요.

## 스크린샷

| 메인 화면 | 설정 화면 |
|---|---|
| ![메인 화면](images/title.jpg) | ![설정 화면](images/options.jpg) |

## 설치 방법

별도의 Python이나 추가 프로그램 설치 없이 Windows 기본 기능(PowerShell)만으로 바로 적용할 수 있습니다.

1. [Releases](../../releases)에서 `AloneWithYou-Korean-Patch-v1.0.0.zip`을 내려받아 압축을 모두 풉니다.
2. 게임이 꺼진 상태에서 **`install.bat`** 을 더블클릭합니다.
   - Epic Games Store 및 Steam 기본 설치 경로(`C:`~`F:\Epic Games\AloneWithYou`, `D:\epic\AloneWithYou`, `SteamLibrary` 등)에서 게임 폴더를 자동으로 찾습니다.
   - 자동으로 찾지 못하면 `data.win`이 들어 있는 게임 폴더 경로를 직접 입력하면 됩니다.
   - 게임이 `C:\Program Files` 아래에 있어 권한 오류가 나면 `install.bat`을 **관리자 권한으로 실행**해 주세요.
3. 설치가 완료되면 평소처럼 Epic Games Launcher 또는 Steam에서 게임을 실행합니다.

## 제거 (원상 복구)

**`uninstall.bat`** 을 더블클릭하면 자동으로 백업해 둔 `data.win.bak`을 원본 `data.win`으로 되돌립니다.
만약 백업 파일을 지웠다면 Epic Games Launcher 또는 Steam의 **게임 파일 확인(무결성 검사)** 으로 언제든 원본으로 복구할 수 있습니다.

## 주의사항

- **비공식 팬 패치입니다.** 사용에 따른 책임은 사용자에게 있으며, 문제가 생기면 `uninstall.bat`으로 되돌릴 수 있습니다.
- **세이브 파일은 건드리지 않습니다.** 패치 전후의 세이브를 그대로 이어서 플레이할 수 있습니다.
- **터미널 비밀번호 퍼즐 안내**: 게임 내 터미널 입력 키보드는 영문 대문자·숫자만 지원합니다. 단서 대화에 영문 비밀번호가 함께 표기되어 있으니 영문 그대로 입력해 주세요.
- **게임 업데이트 후** 한글이 풀리거나 실행에 문제가 생기면 `uninstall.bat`으로 복구한 뒤 새 패치를 기다리거나 [이슈](../../issues)로 제보해 주세요.
- **`install.bat` 실행 시 Windows SmartScreen 경고**가 뜰 수 있습니다. `추가 정보 → 실행`을 누르면 정상 진행됩니다.
- 패치 파일과 포함된 글꼴을 유료로 판매하거나 유료 배포물에 포함하지 마세요.

## 동작 방식

| 구성 요소 | 설명 |
|---|---|
| `STRG` 청크 | GameMaker `data.win`의 원본 문자열 테이블 오프셋은 그대로 두고, 번역된 UTF-8 한국어 문자열 5,261개(원문 유지 5개 제외)를 청크 말미에 추가해 포인터 테이블만 갱신 |
| `UILR` 청크 | 타이틀·일시정지·설정 UI 레이어의 텍스트 포인터 23개를 번역된 문자열 주소로 갱신 |
| `FONT` / `TPAG` / `TGIN` / `TXTR` | **나눔손글씨 고딕 아니고 고딩** TTF로 14개 폰트용 PNG 비트맵 아틀라스 10장을 생성해 `TXTR`에 추가하고, `default` 텍스처 그룹(`TGIN`)과 각 폰트의 `TPAG`·글리프 테이블을 연결 |
| `AUDO` 청크 | `STRG`·`TXTR` 확장에 따라 이동한 오디오 청크의 내부 포인터 오프셋을 자동 재배치 |

원본 `data.win` 파일의 저작물은 저장소에 포함하지 않으며, 배포되는 `patch_bundle.bin`에는 오직 한국어 번역 사전과 새로 렌더링된 나눔손글씨 아틀라스 PNG만 담겨 있습니다.

## 소스에서 직접 빌드하기

직접 번역문을 수정하거나 다른 `.ttf` 폰트로 교체해 패치를 다시 만들고 싶다면 Python 3.10+와 `pillow`만 있으면 됩니다.

```bash
pip install pillow

# 1. 정품 data.win에 바로 패치 적용 (자동 백업 생성)
python tools/build_patch.py \
  --data-win "D:\epic\AloneWithYou\data.win" \
  --translations translations/ko_kr.json \
  --font fonts/NanumGoDigANiGoGoDing.ttf

# 2. 배포용 standalone 번들(patch_bundle.bin) 생성
python tools/build_patch.py \
  --translations translations/ko_kr.json \
  --font fonts/NanumGoDigANiGoGoDing.ttf \
  --export-bundle patch/patch_bundle.bin
```

## 크레딧 및 라이선스

- 원작 게임: **Alone With You** © 2016, 2026 Benjamin Rivers / BancyCo
- 적용 폰트: **나눔손글씨 고딕 아니고 고딩** (`Nanum GoDigANiGoGoDing`) — Copyright © 2019 NAVER Corporation (CLOVA AI OCR Team). 네이버 나눔글꼴 무료 라이선스를 따릅니다([라이선스 안내](fonts/LICENSE_NANUM.txt)).
- 패치 도구 및 번역 스크립트: MIT License ([LICENSE](LICENSE))
