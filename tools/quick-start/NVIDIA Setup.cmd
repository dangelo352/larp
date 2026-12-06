@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Play-LARP.ps1" -NvidiaSetup
set "LARP_SETUP_EXIT=%ERRORLEVEL%"
pause
exit /b %LARP_SETUP_EXIT%
