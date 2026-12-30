<#
.SYNOPSIS
    Read-only ADB firmware & 12 GiB memory-map extractor for Lenovo TB375FC.
    NEVER modifies, flashes, unlocks, or writes anything to the tablet.
#>
[CmdletBinding()]
param(
    [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
if (-not $OutDir) { $OutDir = Join-Path (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path "firmware\extracted\tb375fc-unit" }

$adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
if (-not $adb) { Write-Error "adb not found in PATH."; exit 1 }

$devs = & $adb devices | Select-String -Pattern "\tdevice$"
if (-not $devs) { Write-Error "No authorized ADB device connected. Enable USB Debugging first."; exit 1 }

$fwDir = Join-Path $OutDir "vendor_firmware"
$sysDir = Join-Path $OutDir "system_dump"
New-Item -ItemType Directory -Force -Path $fwDir, $sysDir | Out-Null

Write-Host "[1/2] Pulling required TB375FC /vendor/firmware files (read-only)..." -ForegroundColor Cyan
$patterns = @("mali_csffw.bin", "wifi.cfg", "novatek_ts_fw_tm.bin", "novatek_ts_fw_boe.bin", "novatek_ts_mp_tm.bin", "novatek_ts_mp_boe.bin")
$socFiles = (& $adb shell "ls /vendor/firmware/soc7_0_ram_*.bin /vendor/firmware/WIFI_RAM_CODE_*.bin 2>/dev/null") -split "`r?`n" | Where-Object { $_ -and ($_ -notmatch "No such file") }

foreach ($name in $patterns) {
    $remote = "/vendor/firmware/$name"
    & $adb pull $remote (Join-Path $fwDir $name) 2>$null | Out-Null
    if (Test-Path (Join-Path $fwDir $name)) {
        Write-Host ("  [OK] {0}" -f $name) -ForegroundColor Green
    } else {
        Write-Host ("  [SKIP/DENIED] {0}" -f $name) -ForegroundColor Yellow
    }
}
foreach ($remote in $socFiles) {
    $base = Split-Path -Leaf $remote.Trim()
    & $adb pull $remote.Trim() (Join-Path $fwDir $base) 2>$null | Out-Null
    if (Test-Path (Join-Path $fwDir $base)) {
        Write-Host ("  [OK] {0}" -f $base) -ForegroundColor Green
    }
}

Write-Host "`n[2/2] Attempting read-only 12 GiB memory-map & panel dump (requires root/unlocked shell for restricted nodes)..." -ForegroundColor Cyan
$dumps = @{
    "iomem.txt"       = "cat /proc/iomem 2>&1"
    "cmdline.txt"     = "cat /proc/cmdline 2>&1"
    "partitions.txt"  = "cat /proc/partitions 2>&1"
    "meminfo.txt"     = "cat /proc/meminfo 2>&1"
    "dmesg_panel.txt" = "dmesg 2>&1 | grep -iE 'panel|lcm|tianma|boe|nt36532|dram|mblock|ufs' | head -n 200"
}
foreach ($kv in $dumps.GetEnumerator()) {
    $out = & $adb shell $kv.Value
    $out | Set-Content -Encoding UTF8 -Path (Join-Path $sysDir $kv.Key)
}
& $adb pull /sys/firmware/fdt (Join-Path $sysDir "live-fdt.dtb") 2>$null | Out-Null

# Compute SHA256SUMS for all pulled firmware
$hashes = Get-ChildItem -Path $fwDir -File | Sort-Object Name | ForEach-Object {
    "{0}  {1}" -f ((Get-FileHash -Algorithm SHA256 -Path $_.FullName).Hash.ToLower()), $_.Name
}
$hashes | Set-Content -Encoding ASCII -Path (Join-Path $fwDir "SHA256SUMS.txt")
Write-Host ("`n[+] Done. Outputs saved under: {0}" -f $OutDir) -ForegroundColor Green
