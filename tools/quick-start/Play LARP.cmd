@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Play-LARP.ps1"
set "LARP_PLAY_EXIT=%ERRORLEVEL%"
if not "%LARP_PLAY_EXIT%"=="0" pause
exit /b %LARP_PLAY_EXIT%
