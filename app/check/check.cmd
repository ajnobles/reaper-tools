@echo off
rem check.cmd - runs check.ps1. If Windows is set to block PowerShell scripts, it asks first.
rem Same as newsong\check\check.cmd; keep the two in step.
setlocal
set "policy="
for /f "usebackq delims=" %%p in (`powershell -NoProfile -Command Get-ExecutionPolicy`) do set "policy=%%p"
if /i "%policy%"=="RemoteSigned" goto run
if /i "%policy%"=="Unrestricted" goto run
if /i "%policy%"=="Bypass" goto run

echo Windows is set to block PowerShell scripts on this computer (policy: %policy%),
echo so check.ps1 can't run on its own.
echo.
echo It can run once with the block lifted for this one run; no settings are changed.
echo check.ps1 only reads and reports (and runs newsong's check.ps1, which does the same).
echo To see what it does first, open:
echo   %~dp0check.ps1
echo.
choice /c YN /m "Run check.ps1 this once"
if errorlevel 2 goto skip
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0check.ps1" %*
exit /b %errorlevel%

:run
powershell -NoProfile -File "%~dp0check.ps1" %*
exit /b %errorlevel%

:skip
echo.
echo Not run. Without PowerShell, you can still check by hand:
echo   rustc --version    (needs 1.92 or newer)
echo   node --version     (needs 22.18+ on Node 22, 23.6+ on Node 23, or 24+)
echo   py newsong\python\newsong.py --check
exit /b 1
