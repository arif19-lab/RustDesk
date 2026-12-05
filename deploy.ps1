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

# Config holds enc_id (device ID), permanent password + salt, key_pair and peers.
# Deploy never rewrites it, so this is only a timestamped safety snapshot/rollback point.
$ConfigDir   = Join-Path $env:APPDATA "RustDesk\config"
$BackupRoot  = Join-Path $PSScriptRoot "backups\config"
$KeepBackups = 5

Write-Host "3. Backing up RustDesk config (ID, password, peers)..." -ForegroundColor Cyan
if (Test-Path -LiteralPath $ConfigDir) {
    try {
        $configFiles = @(Get-ChildItem -LiteralPath $ConfigDir -Recurse -File -ErrorAction Stop)
        $sha = [Security.Cryptography.SHA256]::Create()
        $joined = ($configFiles | Sort-Object FullName | ForEach-Object {
            "$($_.FullName)|$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)"
        }) -join "`n"
        $fingerprint = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($joined))).Replace("-", "")
        $sha.Dispose()

        $lastBackup = Get-ChildItem -LiteralPath $BackupRoot -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
        $lastFingerprint = ""
        if ($lastBackup) {
            $fpFile = Join-Path $lastBackup.FullName "fingerprint.txt"
            if (Test-Path -LiteralPath $fpFile) {
                $lastFingerprint = (Get-Content -LiteralPath $fpFile -Raw).Trim()
            }
        }

        if ($lastBackup -and $fingerprint -eq $lastFingerprint) {
            Write-Host "   Config unchanged since $($lastBackup.Name) - backup skipped" -ForegroundColor DarkGray
        } else {
            $stamp  = Get-Date -Format "yyyyMMdd-HHmmss"
            $target = Join-Path $BackupRoot $stamp
            foreach ($f in $configFiles) {
                $rel  = $f.FullName.Substring($ConfigDir.Length).TrimStart('\')
                $dest = Join-Path $target $rel
                $destDir = Split-Path -Path $dest -Parent
                if (!(Test-Path -LiteralPath $destDir)) {
                    New-Item -ItemType Directory -Path $destDir -Force | Out-Null
                }
                Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
            }
            Set-Content -LiteralPath (Join-Path $target "fingerprint.txt") -Value $fingerprint -NoNewline
            Get-ChildItem -LiteralPath $BackupRoot -Directory |
                Sort-Object Name -Descending | Select-Object -Skip $KeepBackups |
                Remove-Item -Recurse -Force
            Write-Host "   Saved $($configFiles.Count) file(s) -> backups\config\$stamp (keep last $KeepBackups)" -ForegroundColor DarkGray
        }
    } catch {
        Write-Host "   WARNING: config backup skipped ($($_.Exception.Message))" -ForegroundColor Yellow
    }
} else {
    Write-Host "   No config at $ConfigDir - nothing to back up" -ForegroundColor DarkGray
}

Write-Host "4. Deploying fresh binaries to $InstallDir..." -ForegroundColor Cyan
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

$shieldDll = @("$SourceDir\RustDeskShield.dll", "$PSScriptRoot\RustDeskShield.dll") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if ($shieldDll) {
    Copy-Item $shieldDll "$env:SystemRoot\System32\RustDeskShield.dll" -Force
    Copy-Item $shieldDll "$InstallDir\RustDeskShield.dll" -Force
}

# install_me registers the credential provider itself; deploy bypasses the
# installer, so do the same here or the lock screen keeps loading a stale DLL.
if (Test-Path "$env:SystemRoot\System32\RustDeskShield.dll") {
    $cpClsid = '{A735A943-BB41-45A5-A444-2CD08FAFC000}'
    $cpDll = "$env:SystemRoot\System32\RustDeskShield.dll"
    reg add "HKLM\SOFTWARE\Classes\CLSID\$cpClsid" /ve /d "RustDesk Credential Provider" /f | Out-Null
    reg add "HKLM\SOFTWARE\Classes\CLSID\$cpClsid\InprocServer32" /ve /d "$cpDll" /f | Out-Null
    reg add "HKLM\SOFTWARE\Classes\CLSID\$cpClsid\InprocServer32" /v "ThreadingModel" /d "Apartment" /f | Out-Null
    reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Providers\$cpClsid" /ve /d "RustDesk Credential Provider" /f | Out-Null
    reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization" /v "NoLockScreen" /t REG_DWORD /d 1 /f | Out-Null
    Write-Host "   Credential provider registered (lock-screen unlock enabled)" -ForegroundColor DarkGray
}

Write-Host "5. Starting RustDesk Service..." -ForegroundColor Cyan
Start-Service -Name "RustDesk"

Write-Host "6. Launching updated System Tray..." -ForegroundColor Cyan
Start-Process "$InstallDir\RustDesk.exe" -ArgumentList "--tray"

Write-Host "`n[SUCCESS] RustDesk Service, Tray, and Panic Engine are now fully live and synchronized!" -ForegroundColor Green
Write-Host "Press any key to close..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
