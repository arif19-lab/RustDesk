# Self-elevate to Administrator if not already elevated
if (!([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

Write-Host "==========================================================" -ForegroundColor Yellow
Write-Host "  RustDesk System Deployment & Service Synchronization    " -ForegroundColor Yellow
Write-Host "==========================================================" -ForegroundColor Yellow

Write-Host "`n1. Stopping RustDesk Service..." -ForegroundColor Cyan
Stop-Service -Name "RustDesk" -Force -ErrorAction SilentlyContinue

Write-Host "2. Terminating active RustDesk processes..." -ForegroundColor Cyan
taskkill /F /IM "rustdesk.exe" /T 2>$null
taskkill /F /IM "RustDesk.exe" /T 2>$null
taskkill /F /IM "RuntimeBroker_rustdesk.exe" /T 2>$null
Start-Sleep -Seconds 2

$SourceDir  = "$PSScriptRoot\flutter\build\windows\x64\runner\Debug"
$InstallDir = "C:\Program Files\RustDesk"

Write-Host "3. Deploying fresh binaries to $InstallDir..." -ForegroundColor Cyan
if (!(Test-Path $InstallDir)) {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}

robocopy $SourceDir $InstallDir /E /IS /IT /NP /NFL /NDL
$retry = 0
while ($retry -lt 5) {
    try {
        Copy-Item "$SourceDir\rustdesk.exe" "$InstallDir\RustDesk.exe" -Force -ErrorAction Stop
        break
    } catch {
        $retry++
        Write-Host "Waiting for file unlock (attempt $retry)..." -ForegroundColor Yellow
        Start-Sleep -Seconds 1
    }
}

if (Test-Path "$PSScriptRoot\target\debug\librustdesk.dll") {
    Copy-Item "$PSScriptRoot\target\debug\librustdesk.dll" "$InstallDir\librustdesk.dll" -Force
    Write-Host "   Synced librustdesk.dll from target\debug" -ForegroundColor DarkGray
}

$CuaCandidates = @(
    "$env:LOCALAPPDATA\Programs\Cua\cua-driver\bin\cua-driver.exe",
    "$env:USERPROFILE\.cua-driver\packages\current\cua-driver.exe",
    "C:\Users\Imran\AppData\Local\Programs\Cua\cua-driver\bin\cua-driver.exe",
    "$SourceDir\cua-driver.exe"
)
$LatestCua = $CuaCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($LatestCua) {
    Copy-Item $LatestCua "$InstallDir\cua-driver.exe" -Force
    if ((Test-Path $SourceDir) -and ($LatestCua -ne "$SourceDir\cua-driver.exe")) {
        Copy-Item $LatestCua "$SourceDir\cua-driver.exe" -Force
    }
    Write-Host "   Synced cua-driver.exe from $LatestCua" -ForegroundColor DarkGray
}

if (Test-Path "$PSScriptRoot\panic_engine.dll") {
    Copy-Item "$PSScriptRoot\panic_engine.dll" "$InstallDir\panic_engine.dll" -Force
}

if (Test-Path "$SourceDir\RustDeskShield.dll") {
    Copy-Item "$SourceDir\RustDeskShield.dll" "$env:SystemRoot\System32\RustDeskShield.dll" -Force -ErrorAction SilentlyContinue
}

Write-Host "4. Starting RustDesk Service..." -ForegroundColor Cyan
Start-Service -Name "RustDesk"

Write-Host "5. Launching updated System Tray..." -ForegroundColor Cyan
Start-Process "$InstallDir\RustDesk.exe" -ArgumentList "--tray"

Write-Host "`n[SUCCESS] RustDesk Service, Tray, and Panic Engine are now fully live and synchronized!" -ForegroundColor Green
Write-Host "Press any key to close..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
