[CmdletBinding()]
param(
    [ValidateRange(1, 365)][int]$Days = 30,
    [ValidateRange(0, 240)][int]$WatchMinutes = 0,
    [string]$ReportPath,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $root 'lib\RaptorLakeCheck.psm1') -Force

$result = Invoke-RaptorLakeCheck -Root $root -Days $Days -WatchMinutes $WatchMinutes

if ($Json) {
    $result | ConvertTo-Json -Depth 6
} else {
    Write-Summary -Result $result
}

if ($ReportPath) {
    if ([System.IO.Path]::IsPathRooted($ReportPath)) {
        $full = [System.IO.Path]::GetFullPath($ReportPath)
    } else {
        $full = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $ReportPath))
    }
    $result.Report | Set-Content -LiteralPath $full -Encoding UTF8
    Write-Host ('Report written to {0}' -f $full)
}

if ($result.AttentionNeeded) {
    exit 1
}
exit 0
