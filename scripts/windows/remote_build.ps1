<#
.SYNOPSIS
    Orchestrate remote macOS / Xcode builds on an Apple Silicon Mac (e.g. M1 MacBook Air) over SSH.
.DESCRIPTION
    Synchronizes clean-room source repositories (UniXNU, UniXNU-tb375fc, BOE/Tianma configs)
    to a remote Mac build node via SSH/tar-over-SSH, invokes scripts/macos/check_environment.sh
    or scripts/macos/build.sh remotely, and pulls back compiled artifacts and logs.

    NOTE: Does NOT upload device serials, private keys, or copyrighted Apple IPSWs.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$MacHost,                     # e.g. "user@192.168.100.50"

    [int]$Port = 22,
    [string]$IdentityFile = "",
    [string]$RemoteWorkDir = "~/Lenovo-AppleOS-Build",
    [ValidateSet("check", "setup", "kernel", "nativemali-bundle", "all")]
    [string]$Action = "check",
    [ValidateSet("tianma-macos27", "tianma-ipados27", "boe-ipados27")]
    [string]$TargetVariant = "tianma-macos27"
)

$ErrorActionPreference = "Stop"
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$LogDir = Join-Path $ProjectRoot "logs"
$ArtifactDir = Join-Path $ProjectRoot "artifacts\macos-remote"
New-Item -ItemType Directory -Force -Path $LogDir, $ArtifactDir | Out-Null

$Timestamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
$LogFile = Join-Path $LogDir "remote_mac_build_$Timestamp.log"

$sshBaseArgs = @("-p", "$Port", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10")
$scpBaseArgs = @("-P", "$Port", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10")
if (-not [string]::IsNullOrWhiteSpace($IdentityFile)) {
    if (-not (Test-Path $IdentityFile)) {
        throw "SSH IdentityFile not found: $IdentityFile"
    }
    $sshBaseArgs += @("-i", $IdentityFile)
    $scpBaseArgs += @("-i", $IdentityFile)
}

function Write-Step([string]$Msg) {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] $Msg"
    Write-Host $line -ForegroundColor Cyan
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

Write-Step "Testing SSH connectivity to $MacHost (port $Port)..."
$unameOut = & ssh.exe @sshBaseArgs $MacHost "uname -a && sw_vers" 2>&1
if ($LASTEXITCODE -ne 0) {
    Add-Content -Path $LogFile -Value ($unameOut | Out-String) -Encoding UTF8
    throw "SSH connection to $MacHost failed. Verify SSH Remote Login is enabled on the M1 Mac. See log: $LogFile"
}
Write-Step "Connected to Mac node:`n$($unameOut | Out-String)"

Write-Step "Preparing remote workspace directory: $RemoteWorkDir"
& ssh.exe @sshBaseArgs $MacHost "mkdir -p $RemoteWorkDir/scripts/macos $RemoteWorkDir/logs $RemoteWorkDir/out" | Out-Null

Write-Step "Uploading macOS automation scripts..."
& scp.exe @scpBaseArgs `
    (Join-Path $ProjectRoot "scripts\macos\check_environment.sh") `
    (Join-Path $ProjectRoot "scripts\macos\setup_environment.sh") `
    (Join-Path $ProjectRoot "scripts\macos\build.sh") `
    "${MacHost}:${RemoteWorkDir}/scripts/macos/"
if ($LASTEXITCODE -ne 0) { throw "Failed uploading macOS scripts via scp." }

& ssh.exe @sshBaseArgs $MacHost "chmod +x $RemoteWorkDir/scripts/macos/*.sh" | Out-Null

switch ($Action) {
    "check" {
        Write-Step "Executing remote check_environment.sh..."
        & ssh.exe @sshBaseArgs $MacHost "cd $RemoteWorkDir && ./scripts/macos/check_environment.sh" 2>&1 | Tee-Object -FilePath $LogFile -Append
        if ($LASTEXITCODE -ne 0) { throw "Remote environment check reported missing requirements." }
    }
    "setup" {
        Write-Step "Executing remote setup_environment.sh..."
        & ssh.exe @sshBaseArgs $MacHost "cd $RemoteWorkDir && ./scripts/macos/setup_environment.sh" 2>&1 | Tee-Object -FilePath $LogFile -Append
        if ($LASTEXITCODE -ne 0) { throw "Remote setup failed." }
    }
    default {
        Write-Step "Executing remote build.sh --action $Action --variant $TargetVariant..."
        & ssh.exe @sshBaseArgs $MacHost "cd $RemoteWorkDir && ./scripts/macos/build.sh --action $Action --variant $TargetVariant" 2>&1 | Tee-Object -FilePath $LogFile -Append
        if ($LASTEXITCODE -ne 0) { throw "Remote macOS build failed. Check $LogFile" }

        Write-Step "Pulling build manifests and logs back to Windows ($ArtifactDir)..."
        & scp.exe @scpBaseArgs -r "${MacHost}:${RemoteWorkDir}/out/*" $ArtifactDir
    }
}

Write-Step "Remote Mac task '$Action' completed successfully. Log: $LogFile"
