<#
.SYNOPSIS
    Offline verification gate for Lenovo TB375FC (ZUXOS 1.5.10.103) recovery & unlock kit.
    Read-only: NEVER writes to or flashes any device.
#>
[CmdletBinding()]
param(
    [string]$Root = ""
)

$ErrorActionPreference = "Stop"
if (-not $Root) { $Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path }

$zuiDir     = Join-Path $Root "firmware\original\ZUI_16.0.20.091_PRC"
$zuxosDir   = Join-Path $Root "firmware\original\ZUXOS_1.5.10.103_PRC"
$lkDir      = Join-Path $Root "firmware\original\unlock_lk"
$backupDir  = Join-Path $Root "backups\tb375fc-stock-backup\partitions"
$fwOutDir   = Join-Path $Root "firmware\extracted"

$expectedLkMd5 = "2c01c2ecf1768555d75abf0e42cf7a78"
$requiredBackups = @(
    "nvram", "nvdata", "nvcfg", "protect1", "protect2", "persist",
    "proinfo", "seccfg", "boot_a", "vendor_boot_a", "init_boot_a",
    "lk_a", "dtbo_a", "vbmeta_a"
)

$failures = @()

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " TB375FC (ZUXOS 1.5.10.103) Anti-Brick & Unlock Gate Check" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# 1. Check MediaTek VCOM / Preloader USB drivers installed on Windows
Write-Host "`n[1/4] Checking Windows MediaTek USB VCOM / Preloader driver..." -ForegroundColor Yellow
$mtkDrivers = pnputil /enum-drivers 2>$null | Select-String -Pattern "MediaTek|MTK|PreLoader|VCOM|cdc-acm" -CaseSensitive:$false
if ($mtkDrivers) {
    Write-Host "  [OK] MediaTek driver entries detected in Windows driver store." -ForegroundColor Green
} else {
    Write-Host "  [MISSING] No MediaTek PreLoader/VCOM driver found in pnputil." -ForegroundColor Red
    $failures += "Install MediaTek PreLoader USB VCOM driver on Windows"
}

# 2. Check SP Flash Tool V6 + Signed DA + Stock ROMs
Write-Host "`n[2/4] Checking Stock ROMs & SP Flash Tool V6 kit..." -ForegroundColor Yellow
foreach ($pair in @(@("ZUI 16.0.20.091 (Unlock Baseline)", $zuiDir), @("ZUXOS 1.5.10.103 (Stock Restore)", $zuxosDir))) {
    $label = $pair[0]; $dir = $pair[1]
    $spTool = Get-ChildItem -Path $dir -Recurse -File -Filter "*SPFlashTool*" -ErrorAction SilentlyContinue | Select-Object -First 1
    $daBin  = Get-ChildItem -Path $dir -Recurse -File -Filter "*DA*.bin" -ErrorAction SilentlyContinue | Select-Object -First 1
    $auth   = Get-ChildItem -Path $dir -Recurse -File -Filter "*.auth" -ErrorAction SilentlyContinue | Select-Object -First 1
    $scat   = Get-ChildItem -Path $dir -Recurse -File -Include "*scatter*.xml","*flash*.xml","*scatter*.txt" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($daBin -and $scat) {
        Write-Host ("  [OK] {0}: DA={1}, Scatter={2}, Auth={3}, Tool={4}" -f $label, $daBin.Name, $scat.Name, ($auth.Name), ($spTool.Name)) -ForegroundColor Green
    } else {
        Write-Host ("  [MISSING] {0} in {1}" -f $label, $dir) -ForegroundColor Red
        $failures += "Place $label package in $dir"
    }
}

# 3. Check Engineering Unlock LK MD5
Write-Host "`n[3/4] Checking Engineering Unlock lk_a MD5..." -ForegroundColor Yellow
$lkFile = Get-ChildItem -Path $lkDir -File -Include "*.img","*.bin" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($lkFile) {
    $md5 = (Get-FileHash -Algorithm MD5 -Path $lkFile.FullName).Hash.ToLower()
    if ($md5 -eq $expectedLkMd5) {
        Write-Host ("  [OK] {0} MD5 verified: {1}" -f $lkFile.Name, $md5) -ForegroundColor Green
    } else {
        Write-Host ("  [DANGER] {0} MD5 MISMATCH! Got {1}, expected {2}. DO NOT FLASH!" -f $lkFile.Name, $md5, $expectedLkMd5) -ForegroundColor Red
        $failures += "Engineering LK MD5 mismatch ($md5 != $expectedLkMd5)"
    }
} else {
    Write-Host ("  [MISSING] Place engineering unlock lk image in {0} (expected MD5: {1})" -f $lkDir, $expectedLkMd5) -ForegroundColor Red
    $failures += "Place verified engineering lk image in $lkDir"
}

# 4. Check SP Flash Tool V6 ReadBack Partition Backups
Write-Host "`n[4/4] Checking SP Flash Tool V6 ReadBack Partition Backups..." -ForegroundColor Yellow
$missingParts = @()
$shaLines = @()
foreach ($part in $requiredBackups) {
    $found = Get-ChildItem -Path $backupDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.BaseName -ieq $part -and $_.Length -gt 0 } |
        Select-Object -First 1
    if ($found) {
        $sha = (Get-FileHash -Algorithm SHA256 -Path $found.FullName).Hash.ToLower()
        $shaLines += ("{0}  {1}" -f $sha, $found.Name)
    } else {
        $missingParts += $part
    }
}
if ($missingParts.Count -eq 0) {
    $shaPath = Join-Path $backupDir "SHA256SUMS.txt"
    $shaLines | Set-Content -Encoding ASCII -Path $shaPath
    Write-Host ("  [OK] All {0} critical partitions backed up & hashed -> {1}" -f $requiredBackups.Count, $shaPath) -ForegroundColor Green
} else {
    Write-Host ("  [MISSING] {0}/{1} partition backups missing in {2}: {3}" -f $missingParts.Count, $requiredBackups.Count, $backupDir, ($missingParts -join ", ")) -ForegroundColor Red
    $failures += "Complete SP Flash Tool V6 ReadBack backup into $backupDir"
}

Write-Host "`n============================================================" -ForegroundColor Cyan
if ($failures.Count -eq 0) {
    Write-Host " VERDICT: GREEN GATE - ALL ANTI-BRICK PREREQUISITES VERIFIED" -ForegroundColor Green
    exit 0
} else {
    Write-Host (" VERDICT: RED GATE - {0} PREREQUISITE(S) MISSING (DO NOT FLASH YET)" -f $failures.Count) -ForegroundColor Red
    foreach ($f in $failures) { Write-Host ("   - {0}" -f $f) -ForegroundColor Yellow }
    exit 1
}
