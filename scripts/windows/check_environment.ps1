<#
.SYNOPSIS
    Check Windows host development environment for Lenovo Pad Apple OS Porting Project.
.DESCRIPTION
    Inspects Windows version, CPU architecture & BIOS virtualization (VT-x / Hyper-V),
    RAM, disk free space, WSL2 status, global CLI tools, and project-local isolated
    toolchains (.venv and tools/). Writes JSON and Markdown reports to logs/.
#>
[CmdletBinding()]
param(
    [string]$OutputDir = ""
)

$ErrorActionPreference = "Continue"
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $ProjectRoot "logs"
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

Write-Host "[*] Inspecting Windows Host Environment..." -ForegroundColor Cyan

$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cs = Get-CimInstance Win32_ComputerSystem
$board = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$bios = Get-CimInstance Win32_BIOS | Select-Object -First 1

$disks = Get-Volume | Where-Object { $_.DriveLetter } | Sort-Object DriveLetter | ForEach-Object {
    [PSCustomObject]@{
        Drive       = "$($_.DriveLetter):"
        Label       = $_.FileSystemLabel
        FileSystem  = $_.FileSystemType
        TotalGB     = [math]::Round($_.Size / 1GB, 2)
        FreeGB      = [math]::Round($_.SizeRemaining / 1GB, 2)
    }
}

$prevEnc = [Console]::OutputEncoding
[Console]::OutputEncoding = [System.Text.Encoding]::Unicode
$wslListRaw = ((wsl.exe -l -v 2>&1 | Out-String) -replace "`0", "").Trim()
$wslProbeOut = ((wsl.exe -- echo "WSL2_READY" 2>&1 | Out-String) -replace "`0", "").Trim()
$wslExit = $LASTEXITCODE
[Console]::OutputEncoding = $prevEnc
$wslOperational = ($wslExit -eq 0 -and $wslProbeOut -match "WSL2_READY")

$toolNames = @(
    "git", "git-lfs", "python", "py", "cmake", "ninja",
    "clang", "clang++", "llc", "gcc", "rustc", "cargo",
    "make", "docker", "adb", "fastboot", "ssh", "winget", "scoop", "choco", "dtc"
)

$globalTools = @()
foreach ($name in $toolNames) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) {
        $ver = ""
        try {
            switch ($name) {
                "adb"      { $ver = (& $cmd.Source version 2>&1 | Select-Object -First 1) }
                "fastboot" { $ver = (& $cmd.Source --version 2>&1 | Select-Object -First 1) }
                "ssh"      { $ver = (& $cmd.Source -V 2>&1 | Select-Object -First 1) }
                "py"       { $ver = (& $cmd.Source --version 2>&1 | Select-Object -First 1) }
                default    { $ver = (& $cmd.Source --version 2>&1 | Select-Object -First 1) }
            }
        } catch {
            $ver = "present"
        }
        $globalTools += [PSCustomObject]@{
            Tool    = $name
            Status  = "FOUND"
            Path    = $cmd.Source
            Version = ("$ver").Trim()
        }
    } else {
        $globalTools += [PSCustomObject]@{
            Tool    = $name
            Status  = "MISSING"
            Path    = ""
            Version = ""
        }
    }
}

$localTools = @(
    @{ Name = "venv-python"; Path = (Join-Path $ProjectRoot ".venv\Scripts\python.exe"); Args = @("--version") },
    @{ Name = "zig-cc";      Path = (Join-Path $ProjectRoot "tools\zig\zig.exe");        Args = @("cc", "--version") },
    @{ Name = "zig";         Path = (Join-Path $ProjectRoot "tools\zig\zig.exe");        Args = @("version") },
    @{ Name = "cmake-local"; Path = (Join-Path $ProjectRoot "tools\cmake\bin\cmake.exe");Args = @("--version") },
    @{ Name = "dtc-local";   Path = (Join-Path $ProjectRoot "tools\dtc\bin\dtc.exe");    Args = @("--version") },
    @{ Name = "rustc-local"; Path = (Join-Path $ProjectRoot "tools\rust\cargo\bin\rustc.exe"); Args = @("--version") },
    @{ Name = "cargo-local"; Path = (Join-Path $ProjectRoot "tools\rust\cargo\bin\cargo.exe"); Args = @("--version") }
)

$projectToolStatus = @()
foreach ($lt in $localTools) {
    if (Test-Path $lt.Path) {
        $env:RUSTUP_HOME = Join-Path $ProjectRoot "tools\rust\rustup"
        $env:CARGO_HOME  = Join-Path $ProjectRoot "tools\rust\cargo"
        $v = (& $lt.Path @($lt.Args) 2>&1 | Select-Object -First 1)
        $projectToolStatus += [PSCustomObject]@{
            Tool    = $lt.Name
            Status  = "READY"
            Path    = $lt.Path
            Version = ("$v").Trim()
        }
    } else {
        $projectToolStatus += [PSCustomObject]@{
            Tool    = $lt.Name
            Status  = "NOT_INSTALLED"
            Path    = $lt.Path
            Version = ""
        }
    }
}

$report = [Ordered]@{
    TimestampUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    Host = [Ordered]@{
        OSCaption             = $os.Caption
        OSVersion             = $os.Version
        OSBuild               = $os.BuildNumber
        OSArchitecture        = $os.OSArchitecture
        Motherboard           = "$($board.Manufacturer) $($board.Product)"
        BIOSVersion           = "$($bios.Manufacturer) $($bios.SMBIOSBIOSVersion)"
        CPUName               = $cpu.Name
        CPUCores              = $cpu.NumberOfCores
        CPULogicalProcessors  = $cpu.NumberOfLogicalProcessors
        SLATSupported         = $cpu.SecondLevelAddressTranslationExtensions
        FirmwareVirtEnabled   = $cpu.VirtualizationFirmwareEnabled
        HypervisorPresent     = $cs.HypervisorPresent
        TotalRAM_GB           = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
        FreeRAM_GB            = [math]::Round(($os.FreePhysicalMemory * 1KB) / 1GB, 2)
        PowerShellVersion     = $PSVersionTable.PSVersion.ToString()
    }
    Disks = $disks
    WSL = [Ordered]@{
        Operational = $wslOperational
        DistrosRaw  = $wslListRaw
        ProbeOutput = $wslProbeOut
    }
    GlobalTools  = $globalTools
    ProjectTools = $projectToolStatus
}

$jsonPath = Join-Path $OutputDir "windows_env_report.json"
$mdPath   = Join-Path $OutputDir "windows_env_report.md"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($jsonPath, ($report | ConvertTo-Json -Depth 6), $utf8NoBom)

$md = New-Object System.Collections.Generic.List[string]
$md.Add('# Windows Host Environment Check Report')
$md.Add('')
$md.Add(('- **Generated (UTC)**: `{0}`' -f $report.TimestampUtc))
$md.Add(('- **OS**: {0} ({1}, Build {2}, {3})' -f $report.Host.OSCaption, $report.Host.OSVersion, $report.Host.OSBuild, $report.Host.OSArchitecture))
$md.Add(('- **Motherboard / BIOS**: {0} / BIOS {1}' -f $report.Host.Motherboard, $report.Host.BIOSVersion))
$md.Add(('- **CPU**: {0} ({1}C / {2}T)' -f $report.Host.CPUName, $report.Host.CPUCores, $report.Host.CPULogicalProcessors))
$md.Add(('- **RAM**: {0} GiB Total ({1} GiB Free)' -f $report.Host.TotalRAM_GB, $report.Host.FreeRAM_GB))
$md.Add(('- **BIOS Firmware Virtualization (VT-x)**: `{0}` | **Hypervisor Present**: `{1}`' -f $report.Host.FirmwareVirtEnabled, $report.Host.HypervisorPresent))
$md.Add(('- **WSL2 Operational**: `{0}`' -f $wslOperational))
$md.Add('')
$md.Add('## Disk Free Space')
$md.Add('| Drive | Label | FS | Total (GiB) | Free (GiB) |')
$md.Add('| :--- | :--- | :--- | ---: | ---: |')
foreach ($d in $disks) {
    $md.Add(('| {0} | {1} | {2} | {3} | {4} |' -f $d.Drive, $d.Label, $d.FileSystem, $d.TotalGB, $d.FreeGB))
}
$md.Add('')
$md.Add('## Global CLI Tools')
$md.Add('| Tool | Status | Version | Path |')
$md.Add('| :--- | :--- | :--- | :--- |')
foreach ($gt in $globalTools) {
    $p = if ($gt.Path) { '`{0}`' -f $gt.Path } else { '-' }
    $v = if ($gt.Version) { $gt.Version } else { '-' }
    $md.Add(('| `{0}` | {1} | {2} | {3} |' -f $gt.Tool, $gt.Status, $v, $p))
}
$md.Add('')
$md.Add('## Project-Isolated Toolchains (`.venv` & `tools/`)')
$md.Add('| Tool | Status | Version | Path |')
$md.Add('| :--- | :--- | :--- | :--- |')
foreach ($pt in $projectToolStatus) {
    $v = if ($pt.Version) { $pt.Version } else { '-' }
    $md.Add(('| `{0}` | {1} | {2} | `{3}` |' -f $pt.Tool, $pt.Status, $v, $pt.Path))
}

[System.IO.File]::WriteAllText($mdPath, ($md -join "`r`n"), $utf8NoBom)

Write-Host "[+] Environment JSON saved to: $jsonPath" -ForegroundColor Green
Write-Host "[+] Environment Markdown saved to: $mdPath" -ForegroundColor Green
if (-not $wslOperational) {
    Write-Host "[!] WARNING: WSL2 is installed but cannot launch VMs because BIOS Intel VT-x / Hyper-V is disabled." -ForegroundColor Yellow
}
