#Requires -Version 5.1

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[\w\-]+$')]  # パス区切りや .. を弾く
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [ValidateSet('Apply', 'Save')]
    [string]$Action,

    [switch]$Force,

    [switch]$Launch,

    [string[]]$LaunchArgs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Name -eq 'backup') {
    throw "Profile name 'backup' is reserved for the backup directory."
}

if ($Launch -and $Action -ne 'Apply') {
    throw "-Launch is only valid with -Action Apply."
}

$RegKeyPath = 'HKCU\Software\VRChat\vrchat'
$RegKeyPS = 'HKCU:\Software\VRChat\vrchat'
$ProfileRoot = Join-Path $env:LocalAppData 'VRChatProfileSwitcher'
$ProfileDir = Join-Path $ProfileRoot $Name
$BackupDir = Join-Path $ProfileRoot 'backup'
$RegFile = Join-Path $ProfileDir 'vrchat.reg'
$ConfigFile = Join-Path $ProfileRoot 'config.json'
$DefaultLaunchExe = "${env:ProgramFiles(x86)}\Steam\steamapps\common\VRChat\launch.exe"
$Timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$BackupKeep = 10

function Invoke-Reg {
    param([Parameter(Mandatory)][string[]]$RegArgs)
    & reg.exe @RegArgs | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "reg.exe $($RegArgs -join ' ') failed (exit code: $LASTEXITCODE)"
    }
}

New-Item -ItemType Directory -Force -Path $ProfileDir, $BackupDir | Out-Null

$config = $null
$configDirty = $false
if (Test-Path $ConfigFile) {
    $config = Get-Content $ConfigFile -Raw | ConvertFrom-Json
}
if ($null -eq $config) {
    $config = [pscustomobject]@{
        launchExe = $DefaultLaunchExe
        profiles  = [pscustomobject]@{}
    }
    $configDirty = $true
}
if (-not $config.PSObject.Properties['profiles'] -or $null -eq $config.profiles) {
    $config | Add-Member -NotePropertyName 'profiles' -NotePropertyValue ([pscustomobject]@{}) -Force
    $configDirty = $true
}
if (-not $config.profiles.PSObject.Properties[$Name]) {
    $config.profiles | Add-Member -NotePropertyName $Name -NotePropertyValue ([pscustomobject]@{ args = @() })
    $configDirty = $true
}
if ($configDirty) {
    $config | ConvertTo-Json -Depth 10 | Set-Content -Path $ConfigFile -Encoding UTF8
}

if ($Action -eq 'Apply') {
    Write-Host "Apply: $Name -> $RegKeyPath"

    $running = (Get-Process -Name 'VRChat' -ErrorAction SilentlyContinue | Measure-Object).Count
    if ($running -gt 0) {
        Write-Warning "VRChat is running ($running instance(s)). Running instances are unaffected, but do not change their settings until this apply completes."
    }

    if ((Test-Path $RegFile) -and -not $Force) {
        $answer = Read-Host "Replace $RegKeyPath with profile '$Name'? [y/N]"
        if ($answer -notmatch '^[Yy]') {
            Write-Host 'Cancelled.'
            exit 1
        }
    }

    $safetyBackup = $null
    if (Test-Path $RegKeyPS) {
        $safetyBackup = Join-Path $BackupDir "pre-apply_$Timestamp.reg"
        Invoke-Reg 'export', $RegKeyPath, $safetyBackup, '/y'
        Write-Host "  backup:   pre-apply_$Timestamp.reg"
    }
    Get-ChildItem -Path $BackupDir -Filter 'pre-*.reg' |
    Sort-Object Name -Descending |
    Select-Object -Skip $BackupKeep |
    Remove-Item -Force

    if (Test-Path $RegFile) {
        if (Test-Path $RegKeyPS) { Invoke-Reg 'delete', $RegKeyPath, '/f' }
        try {
            Invoke-Reg 'import', $RegFile
        }
        catch {
            if ($safetyBackup -and (Test-Path $safetyBackup)) {
                Write-Warning "Import failed. Restoring registry from $safetyBackup"
                Invoke-Reg 'import', $safetyBackup
            }
            throw
        }
        Write-Host '  registry: applied vrchat.reg'
    }
    else {
        if (Test-Path $RegKeyPS) { Invoke-Reg 'export', $RegKeyPath, $RegFile, '/y' }
        Write-Host '  registry: no saved profile, snapshotted current state'
    }

    if ($Launch) {
        $exe = $DefaultLaunchExe
        if ($config.PSObject.Properties['launchExe'] -and $config.launchExe) {
            $exe = $config.launchExe
        }
        $profileArgs = @()
        if ($config.profiles.$Name.PSObject.Properties['args']) {
            $profileArgs = @($config.profiles.$Name.args)
        }
        if (-not (Test-Path $exe)) {
            throw "launch.exe not found: $exe. Set 'launchExe' in $ConfigFile"
        }
        $allArgs = @($profileArgs + $LaunchArgs | Where-Object { $_ })
        if ($allArgs.Count -gt 0) {
            Start-Process -FilePath $exe -ArgumentList $allArgs
        }
        else {
            Start-Process -FilePath $exe
        }
        Write-Host "  launch:   $exe $($allArgs -join ' ')"
        Write-Host 'Done.'
    }
    else {
        Write-Host 'Done. Start VRChat now.'
    }
}
else {
    Write-Host "Save: $Name <- $RegKeyPath"
    Invoke-Reg 'export', $RegKeyPath, $RegFile, '/y'
    Write-Host '  registry: exported vrchat.reg'
    Write-Host 'Done.'
}
