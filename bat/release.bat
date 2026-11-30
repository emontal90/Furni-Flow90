@echo off
setlocal enableextensions
cd /d "%~dp0.."
title FurniFlow ERP - Auto Release

where python >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Python not found!
    goto :FAIL
)

where git >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Git not found!
    goto :FAIL
)

:: Get current version from pubspec.yaml
set "FULL_VER="
set "CUR_VER="
for /f "tokens=2 delims=: " %%a in ('findstr /b "version:" pubspec.yaml') do set "FULL_VER=%%a"
for /f "tokens=1 delims=+" %%v in ("%FULL_VER%") do set "CUR_VER=%%v"
if "%CUR_VER%"=="" set "CUR_VER=unknown"

echo ====================================================================
echo             FurniFlow ERP - Automatic Release Manager
echo             Current Version: v%CUR_VER%
echo ====================================================================
echo.

set "BUMP_MODE=patch"
if not "%~1"=="" set "BUMP_MODE=%~1"

set "NEW_VER="
if /i "%BUMP_MODE%"=="custom" (
    if "%~2"=="" (
        echo [ERROR] Custom version requires second argument ^(e.g. release.bat custom 1.2.0^)
        goto :FAIL
    )
    for /f "usebackq delims=" %%i in (`python scripts\bump_version.py custom %~2`) do set "NEW_VER=%%i"
) else (
    for /f "usebackq delims=" %%i in (`python scripts\bump_version.py %BUMP_MODE%`) do set "NEW_VER=%%i"
)

:CHECK_VER
if "%NEW_VER%"=="" (
    echo [ERROR] Failed to update version!
    goto :FAIL
)

echo.
echo [1/3] Version updated: v%CUR_VER% -^> v%NEW_VER%
echo.

echo [2/3] Committing changes to Git...
git add -A
git commit -m "Release v%NEW_VER%"
if errorlevel 1 (
    echo [ERROR] git commit failed!
    goto :FAIL
)
echo.

echo [3/3] Pushing changes to GitHub (APK will be built on GitHub Actions)...
git push origin main
if errorlevel 1 (
    echo.
    echo [ERROR] Git push failed! Please check your internet or GitHub login.
    goto :FAIL
)

echo.
echo ====================================================================
echo [SUCCESS] Release v%NEW_VER% pushed cleanly!
echo GitHub Actions is now building the APK in the cloud.
echo.
echo 1. GitHub Actions Status:
echo    https://github.com/emontal90/Furni-Flow90/actions
echo.
echo 2. GitHub Releases link:
echo    https://github.com/emontal90/Furni-Flow90/releases/latest
echo    Direct Download Link:
echo    https://github.com/emontal90/Furni-Flow90/releases/latest/download/FurniFlow-App.apk
echo ====================================================================
echo.
goto :DONE

:CANCEL
echo.
echo Release cancelled by user.
goto :DONE

:FAIL
echo.
echo Release process aborted due to error.
pause
endlocal
exit /b 1

:DONE
echo.
echo Press any key to close...
pause >nul
endlocal
exit /b 0
