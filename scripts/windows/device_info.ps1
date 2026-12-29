<#
.SYNOPSIS
    Read-only Android tablet hardware inspector for Lenovo Pad Apple OS Porting Project.
.DESCRIPTION
    Automatically locates ADB, checks device connection/authorization state, and collects
    strictly read-only hardware parameters required for UniXNU porting.
    Does NOT require root and collects NO personal files, accounts, contacts, or device serials by default.
#>
[CmdletBinding()]
param(
    [string]$OutputDir = "",
    [string]$DeviceSerial = "",
    [switch]$IncludeDeviceIds
)

$ErrorActionPreference = "Continue"
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $ProjectRoot "logs"
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$jsonPath = Join-Path $OutputDir "hardware_info.json"
$mdPath   = Join-Path $OutputDir "hardware_info.md"
$rawPath  = Join-Path $OutputDir "hardware_raw.log"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$rawLog = New-Object System.Collections.Generic.List[string]
function Add-RawLog([string]$Title, [string]$Body) {
    $rawLog.Add("================================================================================")
    $rawLog.Add("### $Title")
    $rawLog.Add("================================================================================")
    $rawLog.Add($Body)
    $rawLog.Add("")
}

$adbCmd = Get-Command adb -ErrorAction SilentlyContinue
$adbPath = if ($adbCmd) { $adbCmd.Source } elseif (Test-Path "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe") { "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" } else { "" }

if ([string]::IsNullOrWhiteSpace($adbPath)) {
    Write-Host "[!] ADB executable not found on PATH or Android SDK." -ForegroundColor Red
    $errReport = [Ordered]@{
        TimestampUtc     = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        AdbFound         = $false
        ConnectionStatus = "ADB_NOT_FOUND"
        Hardware         = $null
    }
    [System.IO.File]::WriteAllText($jsonPath, ($errReport | ConvertTo-Json -Depth 5), $utf8NoBom)
    [System.IO.File]::WriteAllText($mdPath, '# Tablet Hardware Inspection Report`r`n`r`n- **Status**: `ADB_NOT_FOUND`', $utf8NoBom)
    [System.IO.File]::WriteAllText($rawPath, 'ADB_NOT_FOUND', $utf8NoBom)
    exit 1
}

$adbVer = (& $adbPath version 2>&1 | Out-String).Trim()
Add-RawLog "ADB Version" $adbVer

$devOut = (& $adbPath devices -l 2>&1 | Out-String).Trim()
$sanitizedDevOut = $devOut
$connectedDevices = @()
foreach ($line in ($devOut -split "`r?`n")) {
    if ($line -match "^(\S+)\s+(device|unauthorized|offline|recovery|sideload)(.*)$") {
        $ser = $Matches[1]
        $st  = $Matches[2]
        $ext = $Matches[3].Trim()
        $connectedDevices += [PSCustomObject]@{ Serial = $ser; State = $st; Extra = $ext }
        if (-not $IncludeDeviceIds) {
            $sanitizedDevOut = $sanitizedDevOut.Replace($ser, "<REDACTED_SERIAL>")
        }
    }
}
Add-RawLog "ADB Devices List" $sanitizedDevOut

$authorized = @($connectedDevices | Where-Object { $_.State -eq "device" })
if (-not [string]::IsNullOrWhiteSpace($DeviceSerial)) {
    $authorized = @($authorized | Where-Object { $_.Serial -eq $DeviceSerial })
}

if ($authorized.Count -eq 0) {
    $stateMsg = if ($connectedDevices.Count -gt 0) { "DEVICE_NOT_AUTHORIZED_OR_OFFLINE ($($connectedDevices[0].State))" } else { "NO_DEVICE_CONNECTED" }
    Write-Host "[!] No authorized Android tablet detected via ADB: $stateMsg" -ForegroundColor Yellow

    $pendingReport = [Ordered]@{
        TimestampUtc     = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        AdbFound         = $true
        AdbPath          = $adbPath
        ConnectionStatus = $stateMsg
        PrivacyMode      = (-not $IncludeDeviceIds.IsPresent)
        Note             = "Connect the Lenovo tablet with USB Debugging enabled and re-run scripts/windows/device_info.ps1."
        RequiredChecks   = @(
            "ro.product.model (Confirm whether TB375FC / TB373FU or another model)",
            "ro.board.platform / ro.hardware (Confirm MT6897 / MT8792 vs Snapdragon)",
            "Panel LCM variant (Tianma NT36532 vs BOE NT36532 vs Tianma Paper)",
            "RAM & UFS capacity (128GB UFS 3.1 vs 256GB UFS 4.0 LBA geometry!)",
            "Active slot (_a/_b), OEM unlock support, and stock ZUI/ZUXOS firmware build"
        )
    }
    [System.IO.File]::WriteAllText($jsonPath, ($pendingReport | ConvertTo-Json -Depth 5), $utf8NoBom)

    $md = New-Object System.Collections.Generic.List[string]
    $md.Add('# Tablet Hardware Inspection Report (Pending Device Connection)')
    $md.Add('')
    $md.Add(('- **Timestamp (UTC)**: `{0}`' -f $pendingReport.TimestampUtc))
    $md.Add(('- **ADB Path**: `{0}`' -f $adbPath))
    $md.Add(('- **Connection Status**: `{0}`' -f $stateMsg))
    $md.Add(('- **Privacy Protection Mode**: `{0}` (No serials, accounts, or personal files collected)' -f $pendingReport.PrivacyMode))
    $md.Add('')
    $md.Add('## Critical Hardware Parameters Pending Verification')
    $md.Add('1. **Exact Retail Model & Codename**: Verify `ro.product.model` (`Lenovo TB375FC` / `TB373FU` vs older `TB371FC`).')
    $md.Add('2. **SoC & GPU Silicon**: Verify `MT6897` / `MT8792` (Dimensity 8300) and `Mali-G615` (`0xb8a31030`).')
    $md.Add('3. **Display & Touch Panel Variant**: Identify `tianma`, `boe`, or `tianma-paper` (`NT36532`) to select the matching touch firmware (`novatek_ts_fw_tm.bin` vs `novatek_ts_fw_boe.bin`).')
    $md.Add('4. **RAM & UFS Capacity**: Distinguish **128 GB UFS 3.1** vs **256 GB UFS 4.0** (critical for safe `userdata` LBA boundaries!).')
    $md.Add('5. **Firmware & Bootloader State**: Verify ZUI 16 vs ZUXOS 1.5 build, active A/B slot (`_a` / `_b`), and bootloader lock state.')

    [System.IO.File]::WriteAllText($mdPath, ($md -join "`r`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText($rawPath, ($rawLog -join "`r`n"), $utf8NoBom)

    Write-Host "[+] Wrote offline hardware template reports to:" -ForegroundColor Green
    Write-Host "    - $jsonPath"
    Write-Host "    - $mdPath"
    Write-Host "    - $rawPath"
    exit 0
}

$targetSerial = $authorized[0].Serial
Write-Host "[*] Authorized Android device found. Running read-only hardware probe..." -ForegroundColor Cyan

function Invoke-AdbShell([string]$Cmd) {
    $out = (& $adbPath -s $targetSerial shell $Cmd 2>&1 | Out-String).Trim()
    if (-not $IncludeDeviceIds -and -not [string]::IsNullOrWhiteSpace($targetSerial)) {
        $out = $out.Replace($targetSerial, "<REDACTED_SERIAL>")
    }
    if ($out -match "Permission denied" -and $out.Length -lt 160) {
        return "UNAVAILABLE_NON_ROOT ($out)"
    }
    return $out
}

function Get-PropValue([hashtable]$Map, [string]$Key) {
    if ($Map.ContainsKey($Key) -and -not [string]::IsNullOrWhiteSpace($Map[$Key])) {
        return $Map[$Key]
    }
    return "UNAVAILABLE_OR_EMPTY"
}

$allPropsRaw = Invoke-AdbShell "getprop"
$propMap = @{}
$filteredPropsLines = New-Object System.Collections.Generic.List[string]
$sensitivePropRegex = "(serialno|imei|meid|iccid|wifimac|btmac|macaddr|persist\.radio)"

foreach ($line in ($allPropsRaw -split "`r?`n")) {
    if ($line -match "^\[([^\]]+)\]:\s*\[(.*)\]$") {
        $k = $Matches[1]
        $v = $Matches[2]
        if (-not $IncludeDeviceIds -and $k -match $sensitivePropRegex) {
            continue
        }
        $propMap[$k] = $v
        $filteredPropsLines.Add("[$k]: [$v]")
    }
}
Add-RawLog "Filtered System Properties (getprop)" ($filteredPropsLines -join "`r`n")

$unameOut     = Invoke-AdbShell "uname -a"
$cpuInfoOut   = Invoke-AdbShell "cat /proc/cpuinfo"
$memInfoOut   = Invoke-AdbShell "cat /proc/meminfo | head -n 15"
$wmSizeOut    = Invoke-AdbShell "wm size"
$wmDensityOut = Invoke-AdbShell "wm density"
$dumpsysDisp  = Invoke-AdbShell "dumpsys display | grep -E 'mBaseDisplayInfo|DisplayDeviceInfo|refreshRate|supportedModes|fps' | head -n 40"
$glEsOut      = Invoke-AdbShell "dumpsys SurfaceFlinger | grep -E 'GLES:|renderer|vendor|refresh-rate' | head -n 20"
$dfOut        = Invoke-AdbShell "df -h /data /vendor /system 2>/dev/null"
$mountsOut    = Invoke-AdbShell "cat /proc/mounts | grep -E '/dev/block|userdata|vendor|super' | head -n 40"
$byNameOut    = Invoke-AdbShell "ls -l /dev/block/by-name 2>&1"
$dtModelOut   = Invoke-AdbShell "cat /proc/device-tree/model 2>&1; echo ''; cat /proc/device-tree/compatible 2>&1"
$dtChosenOut  = Invoke-AdbShell "ls /proc/device-tree/chosen 2>&1; cat /proc/device-tree/chosen/atag,lcm* 2>&1"
$vendorFwOut  = Invoke-AdbShell "ls -la /vendor/firmware 2>&1 | grep -E 'mali|novatek|nt36|WIFI|soc7|aw88' | head -n 50"
$featuresOut  = Invoke-AdbShell "pm list features | sort"

Add-RawLog "Kernel (uname -a)" $unameOut
Add-RawLog "CPU (/proc/cpuinfo)" $cpuInfoOut
Add-RawLog "Memory (/proc/meminfo)" $memInfoOut
Add-RawLog "Display Size & Modes" "$wmSizeOut`r`n$wmDensityOut`r`n$dumpsysDisp"
Add-RawLog "GPU / SurfaceFlinger GLES" $glEsOut
Add-RawLog "Storage (df -h & mounts)" "$dfOut`r`n`r`n$mountsOut"
Add-RawLog "Partitions (/dev/block/by-name)" $byNameOut
Add-RawLog "Device Tree (/proc/device-tree)" "$dtModelOut`r`n$dtChosenOut"
Add-RawLog "Vendor Firmware Files (/vendor/firmware)" $vendorFwOut
Add-RawLog "System Hardware Features (pm list features)" $featuresOut

$hwReport = [Ordered]@{
    TimestampUtc     = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    AdbFound         = $true
    ConnectionStatus = "CONNECTED_AUTHORIZED"
    PrivacyMode      = (-not $IncludeDeviceIds.IsPresent)
    Identity = [Ordered]@{
        Manufacturer     = Get-PropValue $propMap "ro.product.manufacturer"
        Brand            = Get-PropValue $propMap "ro.product.brand"
        Model            = Get-PropValue $propMap "ro.product.model"
        DeviceCodename   = Get-PropValue $propMap "ro.product.device"
        ProductName      = Get-PropValue $propMap "ro.product.name"
        BoardName        = Get-PropValue $propMap "ro.product.board"
        FastbootHardware = Get-PropValue $propMap "ro.boot.hardware"
    }
    SoC_CPU_GPU = [Ordered]@{
        SoCPlatform      = Get-PropValue $propMap "ro.board.platform"
        SoCMediaTekChip  = Get-PropValue $propMap "ro.mediatek.platform"
        SoCModelProp     = Get-PropValue $propMap "ro.soc.model"
        CPUAbi           = Get-PropValue $propMap "ro.product.cpu.abi"
        GLESProperty     = Get-PropValue $propMap "ro.opengles.version"
        SurfaceFlingerGL = $glEsOut
    }
    OS_Kernel = [Ordered]@{
        AndroidRelease   = Get-PropValue $propMap "ro.build.version.release"
        AndroidSDK       = Get-PropValue $propMap "ro.build.version.sdk"
        SecurityPatch    = Get-PropValue $propMap "ro.build.version.security_patch"
        BuildFingerprint = Get-PropValue $propMap "ro.build.fingerprint"
        DisplayBuildId   = Get-PropValue $propMap "ro.build.display.id"
        KernelUname      = $unameOut
    }
    Display = [Ordered]@{
        WindowManagerSize    = $wmSizeOut
        WindowManagerDensity = $wmDensityOut
        BootLcmProp          = Get-PropValue $propMap "ro.boot.lcm"
        DisplayModesDump     = $dumpsysDisp
    }
    Memory_Storage = [Ordered]@{
        MemInfoHead      = $memInfoOut
        DiskFree         = $dfOut
        VendorFirmware   = $vendorFwOut
    }
    Partitions_Bootloader = [Ordered]@{
        ABUpdate           = Get-PropValue $propMap "ro.build.ab_update"
        ActiveSlot         = Get-PropValue $propMap "ro.boot.slot_suffix"
        DynamicPartitions  = Get-PropValue $propMap "ro.boot.dynamic_partitions"
        VerifiedBootState  = Get-PropValue $propMap "ro.boot.verifiedbootstate"
        FlashLocked        = Get-PropValue $propMap "ro.boot.flash.locked"
        OemUnlockSupported = Get-PropValue $propMap "ro.oem_unlock_supported"
        OemUnlockAllowed   = Get-PropValue $propMap "sys.oem_unlock_allowed"
        BlockByName        = $byNameOut
    }
    DeviceTree = [Ordered]@{
        ModelAndCompat   = $dtModelOut
        ChosenLcm        = $dtChosenOut
    }
}

[System.IO.File]::WriteAllText($jsonPath, ($hwReport | ConvertTo-Json -Depth 6), $utf8NoBom)

$mdOut = New-Object System.Collections.Generic.List[string]
$mdOut.Add('# Lenovo Tablet Read-Only Hardware Report')
$mdOut.Add('')
$mdOut.Add(('- **Timestamp (UTC)**: `{0}`' -f $hwReport.TimestampUtc))
$mdOut.Add(('- **Connection Status**: `{0}`' -f $hwReport.ConnectionStatus))
$mdOut.Add(('- **Privacy Mode**: `{0}`' -f $hwReport.PrivacyMode))
$mdOut.Add('')
$mdOut.Add('## 1. Identity & SoC Platform')
$mdOut.Add('| Field | Measured Value |')
$mdOut.Add('| :--- | :--- |')
$mdOut.Add(('| Brand / Manufacturer | {0} / {1} |' -f $hwReport.Identity.Brand, $hwReport.Identity.Manufacturer))
$mdOut.Add(('| Model (`ro.product.model`) | `{0}` |' -f $hwReport.Identity.Model))
$mdOut.Add(('| Codename (`ro.product.device`) | `{0}` |' -f $hwReport.Identity.DeviceCodename))
$mdOut.Add(('| Product (`ro.product.name`) | `{0}` |' -f $hwReport.Identity.ProductName))
$mdOut.Add(('| SoC (`ro.board.platform` / `ro.soc.model`) | `{0}` / `{1}` |' -f $hwReport.SoC_CPU_GPU.SoCPlatform, $hwReport.SoC_CPU_GPU.SoCModelProp))
$mdOut.Add(('| CPU ABI (`ro.product.cpu.abi`) | `{0}` |' -f $hwReport.SoC_CPU_GPU.CPUAbi))
$mdOut.Add(('| Android Release | {0} (SDK {1}, Patch {2}) |' -f $hwReport.OS_Kernel.AndroidRelease, $hwReport.OS_Kernel.AndroidSDK, $hwReport.OS_Kernel.SecurityPatch))
$mdOut.Add(('| Build ID (`ro.build.display.id`) | `{0}` |' -f $hwReport.OS_Kernel.DisplayBuildId))
$mdOut.Add(('| Build Fingerprint | `{0}` |' -f $hwReport.OS_Kernel.BuildFingerprint))
$mdOut.Add(('| Kernel (`uname -a`) | `{0}` |' -f $hwReport.OS_Kernel.KernelUname))
$mdOut.Add('')
$mdOut.Add('## 2. Partition, Slot & Bootloader State')
$mdOut.Add('| Field | Measured Value |')
$mdOut.Add('| :--- | :--- |')
$mdOut.Add(('| A/B Update (`ro.build.ab_update`) | `{0}` |' -f $hwReport.Partitions_Bootloader.ABUpdate))
$mdOut.Add(('| Active Slot (`ro.boot.slot_suffix`) | `{0}` |' -f $hwReport.Partitions_Bootloader.ActiveSlot))
$mdOut.Add(('| Dynamic Partitions | `{0}` |' -f $hwReport.Partitions_Bootloader.DynamicPartitions))
$mdOut.Add(('| Verified Boot State | `{0}` |' -f $hwReport.Partitions_Bootloader.VerifiedBootState))
$mdOut.Add(('| Flash Locked (`ro.boot.flash.locked`) | `{0}` |' -f $hwReport.Partitions_Bootloader.FlashLocked))
$mdOut.Add(('| OEM Unlock Supported / Allowed | `{0}` / `{1}` |' -f $hwReport.Partitions_Bootloader.OemUnlockSupported, $hwReport.Partitions_Bootloader.OemUnlockAllowed))
$mdOut.Add('')
$mdOut.Add('## 3. GPU, Display, Storage & Device Tree')
$mdOut.Add('### GPU / SurfaceFlinger')
$mdOut.Add('```text')
$mdOut.Add($glEsOut)
$mdOut.Add('```')
$mdOut.Add('### Display Size & Refresh Modes')
$mdOut.Add('```text')
$mdOut.Add("$wmSizeOut`r`n$wmDensityOut`r`n$dumpsysDisp")
$mdOut.Add('```')
$mdOut.Add('### Memory & Storage')
$mdOut.Add('```text')
$mdOut.Add("$memInfoOut`r`n`r`n$dfOut")
$mdOut.Add('```')
$mdOut.Add('### Device Tree (`/proc/device-tree`)')
$mdOut.Add('```text')
$mdOut.Add("$dtModelOut`r`n$dtChosenOut")
$mdOut.Add('```')
$mdOut.Add('### Vendor Firmware (`/vendor/firmware`)')
$mdOut.Add('```text')
$mdOut.Add($vendorFwOut)
$mdOut.Add('```')

[System.IO.File]::WriteAllText($mdPath, ($mdOut -join "`r`n"), $utf8NoBom)
[System.IO.File]::WriteAllText($rawPath, ($rawLog -join "`r`n"), $utf8NoBom)

Write-Host "[+] Hardware inspection complete:" -ForegroundColor Green
Write-Host "    - $jsonPath"
Write-Host "    - $mdPath"
Write-Host "    - $rawPath"
