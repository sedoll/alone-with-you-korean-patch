@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion

echo ========================================================
echo   Alone With You 비공식 한국어 패치 설치기
echo   폰트: 네이버 나눔손글씨 고딕 아니고 고딩
echo ========================================================
echo.

set "SCRIPT_DIR=%~dp0"
set "BUNDLE=%SCRIPT_DIR%patch\patch_bundle.bin"
set "PS_SCRIPT=%SCRIPT_DIR%tools\apply_bundle.ps1"

if not exist "%BUNDLE%" (
    echo [오류] patch\patch_bundle.bin 파일을 찾을 수 없습니다.
    echo 압축을 모두 푼 뒤 install.bat을 실행해 주세요.
    pause
    exit /b 1
)

set "GAME_DIR="

for %%P in (
    "C:\Program Files\Epic Games\AloneWithYou"
    "C:\Program Files (x86)\Epic Games\AloneWithYou"
    "D:\Epic Games\AloneWithYou"
    "D:\epic\AloneWithYou"
    "E:\Epic Games\AloneWithYou"
    "F:\Epic Games\AloneWithYou"
    "C:\Program Files (x86)\Steam\steamapps\common\Alone With You"
    "D:\SteamLibrary\steamapps\common\Alone With You"
    "E:\SteamLibrary\steamapps\common\Alone With You"
    "F:\SteamLibrary\steamapps\common\Alone With You"
) do (
    if not defined GAME_DIR (
        if exist "%%~P\data.win" (
            set "GAME_DIR=%%~P"
        )
    )
)

if not defined GAME_DIR (
    echo 게임 설치 폴더를 자동으로 찾지 못했습니다.
    echo AloneWithYou.exe와 data.win이 있는 폴더 경로를 입력해 주세요.
    echo 예: D:\Epic Games\AloneWithYou
    echo.
    set /p "GAME_DIR=게임 폴더 경로: "
    set "GAME_DIR=!GAME_DIR:"=!"
)

if not exist "!GAME_DIR!\data.win" (
    echo.
    echo [오류] "!GAME_DIR!\data.win" 파일을 찾을 수 없습니다.
    pause
    exit /b 1
)

echo 대상 게임 폴더: !GAME_DIR!
echo.
echo 게임을 종료한 상태에서 진행해 주세요. 패치를 적용합니다...
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%PS_SCRIPT%" -DataWinPath "!GAME_DIR!\data.win" -BundlePath "%BUNDLE%"
if errorlevel 1 (
    echo.
    echo [오류] 패치 적용에 실패했습니다.
    echo Program Files 아래에 설치된 경우 관리자 권한으로 다시 실행해 주세요.
    pause
    exit /b 1
)

echo.
echo ========================================================
echo   한글 패치 설치가 완료되었습니다!
echo   원상 복구가 필요하면 uninstall.bat을 실행하세요.
echo ========================================================
pause
