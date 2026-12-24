# check.ps1 - is this Windows computer ready to run newsong? Reports only; installs nothing.
#
#     newsong\check\check   (check.cmd: runs this, asking first if Windows blocks PowerShell scripts)
#     powershell -File newsong\check\check.ps1   (works only if your script policy allows it)
#
# newsong comes in two versions that do the same job; either one is enough:
#   Python (newsong\python\newsong.py) needs Python 3.7 or newer.
#   TypeScript (newsong\ts\cli.ts) needs Node.js 22.18+ on Node 22, 23.6+ on Node 23, or 24+.
# Then each version found runs "--check" to check config.json and its paths.
# check.sh does the same on macOS and Linux; keep the two in step.

$newsong = Split-Path $PSScriptRoot -Parent   # the newsong folder, one up
$failed = $false

function Get-Version($exe, [string[]]$arguments) {
    # Returns "3.13.1" or "", without failing when the program is missing or broken
    try { $out = & $exe @arguments 2>$null } catch { return "" }
    if ($LASTEXITCODE -ne 0) { return "" }
    $m = [regex]::Match("$out", '(\d+)\.(\d+)\.(\d+)')
    if ($m.Success) { return $m.Value } else { return "" }
}

Write-Output "Programs"

# Python: the py launcher first, then python (which may be the Microsoft Store placeholder)
$python = $null
$pyVersion = ""
foreach ($try in @(@('py', '-3'), @('python'))) {
    if (-not (Get-Command $try[0] -ErrorAction SilentlyContinue)) { continue }
    $rest = @($try | Select-Object -Skip 1)
    $pyVersion = Get-Version $try[0] ($rest + @('--version'))
    if ($pyVersion) { $python = $try; break }
}
if (-not $python) {
    Write-Output "  missing  Python (only needed for the Python version)"
} elseif ([version]$pyVersion -lt [version]'3.7') {
    Write-Output "  too old  Python $pyVersion (the Python version needs 3.7 or newer)"
    $python = $null
} else {
    Write-Output "  ok       Python $pyVersion"
}

# Node.js runs .ts files directly from 22.18 on the 22 line, and from 23.6 on
$node = $null
$nodeVersion = ""
if (Get-Command node -ErrorAction SilentlyContinue) { $nodeVersion = Get-Version 'node' @('--version') }
if (-not $nodeVersion) {
    Write-Output "  missing  Node.js (only needed for the TypeScript version)"
} else {
    $v = [version]$nodeVersion
    if (($v.Major -eq 22 -and $v.Minor -ge 18) -or ($v.Major -eq 23 -and $v.Minor -ge 6) -or $v.Major -ge 24) {
        Write-Output "  ok       Node.js $nodeVersion"
        $node = 'node'
    } else {
        Write-Output "  too old  Node.js $nodeVersion (the TypeScript version needs 22.18+ on Node 22, 23.6+ on Node 23, or 24+)"
    }
}

if (-not $python -and -not $node) {
    Write-Output ""
    Write-Output "Neither version of newsong can run. Install either one:"
    Write-Output "  Python 3.7 or newer   https://www.python.org/downloads/"
    Write-Output "  Node.js 22.18+ on Node 22, 23.6+ on Node 23, or 24+ (the LTS is fine)   https://nodejs.org/"
    exit 1
}

if ($python) {
    Write-Output ""
    Write-Output "Python version (py newsong\python\newsong.py)"
    $rest = @($python | Select-Object -Skip 1)
    & $python[0] @rest '-B' (Join-Path $newsong 'python\newsong.py') '--check'
    if ($LASTEXITCODE -ne 0) { $failed = $true }
}
if ($node) {
    Write-Output ""
    Write-Output "TypeScript version (node newsong\ts\cli.ts)"
    & node (Join-Path $newsong 'ts\cli.ts') '--check'
    if ($LASTEXITCODE -ne 0) { $failed = $true }
}

Write-Output ""
if ($failed) {
    Write-Output "Fix the problem above, then run this again."
    exit 1
}
Write-Output "All set."
exit 0
