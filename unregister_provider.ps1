# Reverts register_provider.ps1: restores the Windows lock screen and removes the
# RustDesk Credential Provider. Use -KeepProvider to touch only the lock screen.
param([switch]$KeepProvider)

$ErrorActionPreference = 'Stop'

if (!([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($KeepProvider) { $psArgs += '-KeepProvider' }
    Start-Process powershell.exe -ArgumentList $psArgs -Verb RunAs
    exit
}

$clsid = '{A735A943-BB41-45A5-A444-2CD08FAFC000}'
$cpPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Providers\$clsid"
$clsidPath = "HKLM:\SOFTWARE\Classes\CLSID\$clsid"
$polPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'

Write-Host "1. Restoring the Windows lock screen..." -ForegroundColor Cyan
if (Test-Path $polPath) {
    if ($null -ne (Get-ItemProperty -Path $polPath -Name NoLockScreen -ErrorAction SilentlyContinue)) {
        Remove-ItemProperty -Path $polPath -Name NoLockScreen -Force
        Write-Host "   NoLockScreen removed. Win+L works again after signing out."
    } else {
        Write-Host "   NoLockScreen was not set, nothing to do."
    }
} else {
    Write-Host "   Personalization policy key not present, nothing to do."
}

if ($KeepProvider) {
    Write-Host "`n2. Credential Provider kept (-KeepProvider)." -ForegroundColor Yellow
    Write-Host "Done." -ForegroundColor Green
    Read-Host "`nPress Enter to close"
    exit
}

Write-Host "`n2. Removing the Credential Provider registration..." -ForegroundColor Cyan
if (Test-Path $cpPath) {
    Remove-Item -Path $cpPath -Recurse -Force
    Write-Host "   Credential Providers entry removed."
} else {
    Write-Host "   Credential Providers entry not present."
}
if (Test-Path $clsidPath) {
    Remove-Item -Path $clsidPath -Recurse -Force
    Write-Host "   CLSID removed."
} else {
    Write-Host "   CLSID not present."
}

Write-Host "`n3. Disabling the System32 DLL (renamed, not deleted)..." -ForegroundColor Cyan
$dll = "$env:SystemRoot\System32\RustDeskShield.dll"
if (Test-Path $dll) {
    Rename-Item -Path $dll -NewName 'RustDeskShield.dll.off' -Force
    Write-Host "   RustDeskShield.dll -> RustDeskShield.dll.off"
} else {
    Write-Host "   No RustDeskShield.dll in System32."
}

Write-Host "`nDone. Sign out and back in if the logon screen still looks wrong." -ForegroundColor Green
Write-Host "To undo: ren C:\Windows\System32\RustDeskShield.dll.off RustDeskShield.dll  then run Register-RustDeskShield.bat" -ForegroundColor DarkGray
Read-Host "`nPress Enter to close"
