# check.ps1 - is this Windows computer ready to build the Reaper Tools app? Reports only;
# installs nothing.
#
#     app\check\check   (check.cmd: runs this, asking first if Windows blocks PowerShell scripts)
#
# The app (Tauri) needs, on top of what newsong needs:
#   Rust, with the MSVC toolchain
#   Microsoft C++ Build Tools and a Windows SDK
#   WebView2 Runtime (built into Windows 11)
#   Node.js, with npm
# The minimum versions are in shared\versions.json.
# Then it runs the TypeScript newsong's --check (config.json, its paths, the template), since the
# app makes songs with it. Not newsong's own check script, which would also check Python.
# check.sh does the same on macOS and Linux; keep the two in step.

$app = Split-Path $PSScriptRoot -Parent   # the app folder, one up
$repo = Split-Path $app -Parent
. (Join-Path $repo 'shared\versions.ps1')
$failed = $false

function Get-Version($exe, [string[]]$arguments) {
    # Returns "1.92.0" or "", without failing when the program is missing or broken
    try { $out = & $exe @arguments 2>$null } catch { return "" }
    if ($LASTEXITCODE -ne 0) { return "" }
    $m = [regex]::Match("$out", '(\d+)\.(\d+)\.(\d+)')
    if ($m.Success) { return $m.Value } else { return "" }
}

function Write-Problem($text) {
    Write-Output $text
    $script:failed = $true
}

Write-Output "Programs for the app"

# Rust. rustup puts it in %USERPROFILE%\.cargo\bin, which a terminal opened before the
# install doesn't have on its PATH yet.
$rustVersion = ""
if (Get-Command rustc -ErrorAction SilentlyContinue) { $rustVersion = Get-Version 'rustc' @('--version') }
if (-not $rustVersion) {
    if (Test-Path (Join-Path $env:USERPROFILE '.cargo\bin\rustc.exe')) {
        Write-Problem "  missing  Rust is installed but not on PATH yet; open a new terminal and run this again"
    } else {
        Write-Problem "  missing  Rust $(Get-MinimumText app rust)   https://rustup.rs/"
    }
} elseif (-not (Test-MinimumVersion app rust $rustVersion)) {
    Write-Problem "  too old  Rust $rustVersion (needs $(Get-MinimumText app rust); run: rustup update)"
} else {
    $hostLine = (& rustc -vV 2>$null | Where-Object { $_ -like 'host:*' })
    if ("$hostLine" -notlike '*-msvc') {
        Write-Problem "  wrong    Rust $rustVersion uses $("$hostLine".Replace('host: ', '')); Tauri needs the MSVC one (rustup default stable-msvc)"
    } elseif (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        Write-Problem "  missing  cargo (comes with Rust; try: rustup update)"
    } else {
        Write-Output "  ok       Rust $rustVersion"
    }
}

# Microsoft C++ Build Tools (Visual Studio or the Build Tools, with the C++ workload)
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vc = ""
if (Test-Path $vswhere) {
    $component = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'Microsoft.VisualStudio.Component.VC.Tools.ARM64' }
                 else { 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' }
    $vc = & $vswhere -products * -latest -requires $component -format value -property displayName 2>$null |
          Select-Object -First 1
}
if ($vc) {
    Write-Output "  ok       $vc (C++ tools)"
} else {
    Write-Problem ("  missing  Microsoft C++ Build Tools with ""Desktop development with C++""" +
                   "   https://visualstudio.microsoft.com/visual-cpp-build-tools/")
}

# Windows SDK (installed with the C++ workload)
$sdk = Get-ChildItem (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Include') -Directory -ErrorAction SilentlyContinue |
       Sort-Object { [version]$_.Name } | Select-Object -Last 1
if ($sdk) {
    Write-Output "  ok       Windows SDK $($sdk.Name)"
} else {
    Write-Problem "  missing  Windows SDK (add it in the Visual Studio Installer, under the C++ workload)"
}

# WebView2 Runtime: Edge's updater records it per machine or per user
$webview = ""
foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
                 'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
                 'HKCU:\Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}') {
    $pv = (Get-ItemProperty $key -ErrorAction SilentlyContinue).pv
    if ($pv -and $pv -ne '0.0.0.0') { $webview = $pv; break }
}
if ($webview) {
    Write-Output "  ok       WebView2 Runtime $webview"
} else {
    Write-Problem "  missing  WebView2 Runtime   https://developer.microsoft.com/microsoft-edge/webview2/"
}

# Node.js and npm, to build the app and run newsong
$nodeOk = $false
$nodeVersion = ""
if (Get-Command node -ErrorAction SilentlyContinue) { $nodeVersion = Get-Version 'node' @('--version') }
if (-not $nodeVersion) {
    Write-Problem "  missing  Node.js (the LTS is fine)   https://nodejs.org/"
} else {
    if (Test-MinimumVersion app node $nodeVersion) {
        if (Get-Command npm -ErrorAction SilentlyContinue) {
            Write-Output "  ok       Node.js $nodeVersion"
            $nodeOk = $true
        } else {
            Write-Problem "  missing  npm (comes with Node.js; reinstall Node.js)"
        }
    } else {
        Write-Problem "  too old  Node.js $nodeVersion (needs $(Get-MinimumText app node))"
    }
}

if (-not (Test-Path (Join-Path $app 'node_modules'))) {
    Write-Output ""
    Write-Output "Next, once the programs above are ok: cd app, then npm install"
}

# newsong: the app uses its config.json and templates
Write-Output ""
Write-Output "newsong (node newsong\ts\cli.ts --check)"
if ($nodeOk) {
    & node (Join-Path $repo 'newsong\ts\cli.ts') '--check'
    if ($LASTEXITCODE -ne 0) { $failed = $true }
} else {
    Write-Output "  skipped  needs Node.js, above"
}

Write-Output ""
if ($failed) {
    Write-Output "The app isn't ready yet: fix the problems above, then run this again."
    exit 1
}
Write-Output "Ready to build the app: cd app, then npm run tauri dev"
exit 0
