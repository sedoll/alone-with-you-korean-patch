@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion

echo ========================================================
echo   Alone With You 한국어 패치 제거 (원본 복구)
echo ========================================================
echo.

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
        if exist "%%~P\data.win.bak" (
            set "GAME_DIR=%%~P"
        )
    )
)

if not defined GAME_DIR (
    echo 백업 파일(data.win.bak)이 있는 게임 폴더를 자동으로 찾지 못했습니다.
    set /p "GAME_DIR=게임 폴더 경로: "
    set "GAME_DIR=!GAME_DIR:"=!"
)

if not exist "!GAME_DIR!\data.win.bak" (
    echo.
    echo [오류] "!GAME_DIR!\data.win.bak" 파일을 찾을 수 없습니다.
    echo Epic Games Launcher 또는 Steam의 게임 파일 무결성 검사로 원본을 복구할 수 있습니다.
    pause
    exit /b 1
)

copy /Y "!GAME_DIR!\data.win.bak" "!GAME_DIR!\data.win" >nul
if errorlevel 1 (
    echo [오류] 원본 복구에 실패했습니다. 관리자 권한으로 다시 실행해 주세요.
    pause
    exit /b 1
)
del "!GAME_DIR!\data.win.bak"

echo.
echo [완료] 원본 영어 data.win으로 복구되었습니다.
pause
