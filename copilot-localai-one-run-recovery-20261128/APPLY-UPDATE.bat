@echo off
setlocal
cd /d "%~dp0"
title LocalAI Creative Studio - Unified Install and Update
call "%~dp0SETUP-AND-START.bat"
exit /b %ERRORLEVEL%
