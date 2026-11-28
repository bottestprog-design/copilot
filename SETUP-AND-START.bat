@echo off
setlocal
cd /d "%~dp0"
title LocalAI Creative Studio - One Run Install, Update and Start
echo ============================================================
echo   LOCALAI CREATIVE STUDIO - ONE RUN INSTALL / UPDATE
echo   First run: installs and starts the application.
echo   Later runs: updates the installed application safely.
echo   You only need to run this file.
echo ============================================================
echo.
set "PS=%WINDIR%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell.exe"
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\APPLY-UPDATE.ps1"
set "RESULT=%ERRORLEVEL%"
echo.
if "%RESULT%"=="0" (
  echo LOCALAI CREATIVE STUDIO IS READY.
  echo Use the Desktop icon for daily use.
) else (
  echo INSTALL / UPDATE DID NOT COMPLETE.
  echo Send the complete output and the log path shown above.
  pause
)
exit /b %RESULT%
