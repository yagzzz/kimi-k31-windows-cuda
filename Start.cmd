@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Kimi.ps1" -Action Menu
set "exitcode=%errorlevel%"
pause
exit /b %exitcode%
