# versions.ps1 - the minimum versions in versions.json, for the Windows check scripts.
# Load it with:   . (Join-Path <repo> 'shared\versions.ps1')
#
#     Test-MinimumVersion newsong node '22.17.0'   -> $false
#     Get-MinimumText newsong node                 -> "22.18+ on 22.x, 23.6+ on 23.x, or 24+"
#
# versions.sh does the same for macOS and Linux; keep the two in step.

$script:Versions = Get-Content (Join-Path $PSScriptRoot 'versions.json') -Raw | ConvertFrom-Json

function Get-Minimums($tool, $program) {
    # The list for one program, e.g. @("22.18", "23.6", "24")
    $list = $script:Versions.$tool.$program
    if (-not $list) { throw "versions.json has no list for $tool $program" }
    return $list   # callers wrap it in @(): PowerShell returns a list of one as a plain string
}

function ConvertTo-Version($text) {
    # "24" -> 24.0, so every entry compares as major.minor
    if ($text.Contains('.')) { return [version]$text } else { return [version]"$text.0" }
}

function Test-MinimumVersion($tool, $program, $version) {
    # True if $version ("22.24.0") is allowed by the list for $tool's $program
    $v = [version]$version
    $mins = @(Get-Minimums $tool $program | ForEach-Object { ConvertTo-Version $_ })
    $same = $mins | Where-Object { $_.Major -eq $v.Major } | Select-Object -First 1
    if ($same) { return ($v.Minor -ge $same.Minor) }
    return ($v.Major -gt $mins[-1].Major)
}

function Get-MinimumText($tool, $program) {
    # What $tool needs of $program, in words: "3.7 or newer" or "22.18+ on 22.x, 23.6+ on 23.x, or 24+"
    $mins = @(Get-Minimums $tool $program)   # @() keeps a list of one a list
    if ($mins.Count -eq 1) { return "$($mins[0]) or newer" }
    $parts = @($mins | Select-Object -SkipLast 1 | ForEach-Object { "$_+ on $($_.Split('.')[0]).x" })
    return ($parts -join ', ') + ", or $($mins[-1])+"
}
