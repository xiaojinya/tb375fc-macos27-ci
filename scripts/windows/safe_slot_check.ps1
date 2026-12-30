<#
.SYNOPSIS
    Safe read-only wrapper around blackmallangcow/buntos-TB375FC buntos-flash check.
    Verifies Fastboot state, A/B slot status, stock ZUI 16.0.20.091 ROM, and SP Flash Tool backups.
#>
[CmdletBinding()]
param(
    [string]$StockDir  = "",
    [string]$BackupDir = ""
)

$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not $StockDir)  { $StockDir  = Join-Path $root "firmware\original\ZUI_16.0.20.091_PRC" }
if (-not $BackupDir) { $BackupDir = Join-Path $root "backups\tb375fc-stock-backup\partitions" }
$py   = Join-Path $root ".venv\Scripts\python.exe"
$tool = Join-Path $root "forks\blackmallangcow-buntos-TB375FC\tools\install\buntos-flash"

if (-not (Test-Path $py))   { $py = "python" }
if (-not (Test-Path $tool)) { Write-Error "buntos-flash not found at $tool"; exit 1 }

$argsList = @($tool, "check")
if (Test-Path $StockDir)  { $argsList += @("--stock", $StockDir) }
if (Test-Path $BackupDir) { $argsList += @("--backup", $BackupDir) }

Write-Host ("Running: {0} {1}" -f $py, ($argsList -join " ")) -ForegroundColor Cyan
& $py @argsList
exit $LASTEXITCODE
