# Restores RustDesk config (device ID, permanent password + salt, key_pair, saved peers)
# from a snapshot made by deploy.ps1 in backups\config\.
#
#   .\restore_config.ps1                 restore the newest backup
#   .\restore_config.ps1 -List           show available backups
#   .\restore_config.ps1 -DryRun         show what the newest backup would restore
#   .\restore_config.ps1 -Stamp 20261204-001643
#   .\restore_config.ps1 -Yes            no confirmation prompt
#
# Self-elevates because it stops/starts the RustDesk service and overwrites the
# files that the service owns.

[CmdletBinding()]
param(
    [string]$Stamp,
    [switch]$List,
    [switch]$DryRun,
    [switch]$Yes
)

$ErrorActionPreference = "Stop"

$BackupRoot  = Join-Path $PSScriptRoot "backups\config"
$PreRestore  = Join-Path $PSScriptRoot "backups\pre-restore"
$ConfigDir   = Join-Path $env:APPDATA "RustDesk\config"
$ServiceName = "RustDesk"
$ExePath     = Join-Path $env:ProgramFiles "RustDesk\RustDesk.exe"

function Get-Backups {
    if (!(Test-Path -LiteralPath $BackupRoot)) { return @() }
    @(Get-ChildItem -LiteralPath $BackupRoot -Directory | Sort-Object Name -Descending)
}

function Get-PayloadFiles([string]$Root) {
    @(Get-ChildItem -LiteralPath $Root -Recurse -File |
        Where-Object { $_.Name -ne "fingerprint.txt" })
}

# -List and -DryRun need no admin rights
if ($List) {
    $all = Get-Backups
    if ($all.Count -eq 0) {
        Write-Host "No backups found in $BackupRoot" -ForegroundColor Yellow
        exit 0
    }
    Write-Host "Available backups (newest first) in $BackupRoot :"
    foreach ($b in $all) {
        $files = Get-PayloadFiles $b.FullName
        Write-Host ("  {0}  {1} file(s)  {2:yyyy-MM-dd HH:mm}" -f $b.Name, $files.Count, $b.LastWriteTime)
    }
    exit 0
}

$backups = Get-Backups
if ($backups.Count -eq 0) {
    Write-Host "No backup found in $BackupRoot - nothing to restore." -ForegroundColor Yellow
    exit 1
}

$source = if ($Stamp) { $backups | Where-Object { $_.Name -eq $Stamp } | Select-Object -First 1 } else { $backups[0] }
if (!$source) {
    Write-Host "Backup '$Stamp' not found. Run '.\restore_config.ps1 -List' to see what is available." -ForegroundColor Red
    exit 1
}

$files = Get-PayloadFiles $source.FullName
if ($files.Count -eq 0) {
    Write-Host "Backup $($source.Name) contains no config files - refusing to restore." -ForegroundColor Red
    exit 1
}

Write-Host "==========================================================" -ForegroundColor Yellow
Write-Host "  RustDesk Config Restore                                  " -ForegroundColor Yellow
Write-Host "==========================================================" -ForegroundColor Yellow
Write-Host "Backup : $($source.FullName)"
Write-Host "Target : $ConfigDir"
Write-Host "Files  :"
foreach ($f in $files) {
    Write-Host ("  - " + $f.FullName.Substring($source.FullName.Length).TrimStart('\'))
}

if ($DryRun) {
    Write-Host "`n[DRY RUN] Nothing was changed. Run again without -DryRun to restore." -ForegroundColor Yellow
    exit 0
}

$argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
if ($Stamp) { $argList += " -Stamp $Stamp" }
if ($Yes) { $argList += " -Yes" }

if (!([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "`nRequesting administrator rights..." -ForegroundColor Yellow
    Start-Process powershell.exe -ArgumentList $argList -Verb RunAs
    exit
}

if (!$Yes) {
    $answer = Read-Host "`nRestore this backup? Current config is saved aside first [y/N]"
    if ($answer -notmatch '^(y|yes)$') {
        Write-Host "Aborted - nothing changed." -ForegroundColor Yellow
        exit 0
    }
}

Write-Host "`n1. Stopping RustDesk service and processes..." -ForegroundColor Cyan
Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue
taskkill /F /IM "RustDesk.exe" /T  2>$null | Out-Null
taskkill /F /IM "rustdesk.exe" /T  2>$null | Out-Null
Start-Sleep -Seconds 2

Write-Host "2. Saving current config aside..." -ForegroundColor Cyan
if (Test-Path -LiteralPath $ConfigDir) {
    $aside = Join-Path $PreRestore (Get-Date -Format "yyyyMMdd-HHmmss")
    New-Item -ItemType Directory -Path $aside -Force | Out-Null
    foreach ($f in (Get-ChildItem -LiteralPath $ConfigDir -Recurse -File)) {
        $dest = Join-Path $aside $f.FullName.Substring($ConfigDir.Length).TrimStart('\')
        $destDir = Split-Path -Path $dest -Parent
        if (!(Test-Path -LiteralPath $destDir)) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
    }
    Write-Host "   $aside" -ForegroundColor DarkGray
} else {
    New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null
    Write-Host "   No existing config - created $ConfigDir" -ForegroundColor DarkGray
}

Write-Host "3. Restoring files from backup..." -ForegroundColor Cyan
$mismatch = 0
foreach ($f in $files) {
    $rel  = $f.FullName.Substring($source.FullName.Length).TrimStart('\')
    $dest = Join-Path $ConfigDir $rel
    $destDir = Split-Path -Path $dest -Parent
    if (!(Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
    $a = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
    $b = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
    if ($a -ne $b) {
        $mismatch++
        Write-Host "   MISMATCH: $rel" -ForegroundColor Red
    }
}

Write-Host "4. Starting RustDesk service and tray..." -ForegroundColor Cyan
Start-Service -Name $ServiceName
if (Test-Path -LiteralPath $ExePath) {
    Start-Process $ExePath -ArgumentList "--tray"
}

Write-Host ""
if ($mismatch -eq 0) {
    Write-Host "[OK] Restored $($files.Count) file(s) from $($source.Name) - hashes verified." -ForegroundColor Green
    Write-Host "     Settings -> ID should show the old ID and the old password should work again."
} else {
    Write-Host "[WARN] $mismatch file(s) did not verify - check the log above." -ForegroundColor Yellow
}
Write-Host "     Previous config kept in backups\pre-restore\ if you need to roll back."
Write-Host "Press any key to close..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
