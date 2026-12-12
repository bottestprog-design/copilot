@echo off
setlocal
chcp 65001 >nul
set "APP_DIR=%LOCALAPPDATA%\Programs\RafiqStrength"
set "APP_EXE=%APP_DIR%\rafiq_strength.exe"
if not exist "%APP_EXE%" (
  echo لم يتم تثبيت التطبيق بعد.
  echo شغّل SETUP-AND-BUILD.bat لتجهيز البيئة وبناء التطبيق.
  pause
  exit /b 2
)
pushd "%APP_DIR%"
start "" "%APP_EXE%"
set "RESULT=%ERRORLEVEL%"
popd
endlocal & exit /b %RESULT%
