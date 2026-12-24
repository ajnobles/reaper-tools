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
echo   rustc --version
echo   node --version
echo   py newsong\python\newsong.py --check
echo.
echo The app needs (from shared\versions.json):
rem A one-line PowerShell command, not a script, so the script block doesn't cover it.
rem It only reads versions.json, and words it the same way as shared\versions.ps1.
for %%r in ("%~dp0..\..") do set "VERSIONS_JSON=%%~fr\shared\versions.json"
powershell -NoProfile -Command "$j = Get-Content -Raw $env:VERSIONS_JSON | ConvertFrom-Json; foreach ($p in @(@('Rust', 'rust'), @('Node.js', 'node'))) { $m = @($j.app.($p[1])); if ($m.Count -eq 1) { $t = $m[0] + ' or newer' } else { $t = (($m | Select-Object -SkipLast 1 | ForEach-Object { $_ + '+ on ' + $_.Split('.')[0] + '.x' }) -join ', ') + ', or ' + $m[-1] + '+' }; '  ' + $p[0].PadRight(9) + $t }"
exit /b 1
