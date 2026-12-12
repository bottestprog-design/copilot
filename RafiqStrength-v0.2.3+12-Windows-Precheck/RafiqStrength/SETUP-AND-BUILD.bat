@echo off
setlocal EnableExtensions
chcp 65001 >nul
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" (
  echo [ERROR] Windows PowerShell 5.1 was not found.
  pause
  exit /b 10
)
set "MAP_DRIVE="
for %%D in (Z Y X W V U T S R Q P O N M L K J I H G F E D) do (
  if not defined MAP_DRIVE (
    subst %%D: "%~dp0." >nul 2>&1
    if not errorlevel 1 set "MAP_DRIVE=%%D:"
  )
)
if not defined MAP_DRIVE (
  echo [ERROR] Windows could not reserve any temporary drive letter for a short-path mapping.
  pause
  exit /b 11
)
pushd %MAP_DRIVE%\
if errorlevel 1 (
  subst %MAP_DRIVE% /d
  echo [ERROR] Could not access the mapped project folder.
  pause
  exit /b 13
)
echo ============================================================
echo RAFIQ STRENGTH - ONE-CLICK SETUP / RELEASE BUILD
echo ============================================================
echo The project is mapped to a temporary ASCII drive for this run.
echo Flutter will be detected or downloaded, portable Git prepared,
echo Microsoft C++ Build Tools installed if missing, then analyzed,
echo tested, built, installed, smoke-tested and desktop shortcut updated.
echo Microsoft UAC approval and a Windows restart may still be required.
echo.
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%MAP_DRIVE%\tool\build_windows.ps1"
set "RESULT=%ERRORLEVEL%"
popd
subst %MAP_DRIVE% /d
if not "%RESULT%"=="0" (
  echo.
  echo [FAILED] Setup/build failed. Review the log under %LOCALAPPDATA%\RafiqStrength\Tools\logs or the message above.
) else (
  echo.
  echo [SUCCESS] Operation completed successfully.
)
echo.
pause
exit /b %RESULT%
