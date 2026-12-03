# Register RustDesk Credential Provider into Windows
$ErrorActionPreference = 'Stop'

$srcDll = 'C:\Users\Imran\ref_rustdesk\RustDeskShield.dll'
$destSys32 = 'C:\Windows\System32\RustDeskShield.dll'
$destProgFiles = 'C:\Program Files\RustDesk\RustDeskShield.dll'

Copy-Item $srcDll $destProgFiles -Force
Copy-Item $srcDll $destSys32 -Force

$clsid = '{A735A943-BB41-45A5-A444-2CD08FAFC000}'

# 1. Register CLSID
$clsidPath = "HKLM:\SOFTWARE\Classes\CLSID\$clsid"
if (-not (Test-Path $clsidPath)) { New-Item -Path $clsidPath -Force | Out-Null }
Set-ItemProperty -Path $clsidPath -Name '(default)' -Value 'RustDesk Credential Provider'

# 2. Register InprocServer32
$inprocPath = "$clsidPath\InprocServer32"
if (-not (Test-Path $inprocPath)) { New-Item -Path $inprocPath -Force | Out-Null }
Set-ItemProperty -Path $inprocPath -Name '(default)' -Value $destSys32
Set-ItemProperty -Path $inprocPath -Name 'ThreadingModel' -Value 'Apartment'

# 3. Register Credential Provider
$cpPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Providers\$clsid"
if (-not (Test-Path $cpPath)) { New-Item -Path $cpPath -Force | Out-Null }
Set-ItemProperty -Path $cpPath -Name '(default)' -Value 'RustDesk Credential Provider'

# 4. Remove Windows Lock Screen curtain (NoLockScreen = 1)
$polPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
if (-not (Test-Path $polPath)) { New-Item -Path $polPath -Force | Out-Null }
Set-ItemProperty -Path $polPath -Name 'NoLockScreen' -Value 1 -Type DWord

Write-Output "SUCCESS: RustDesk Credential Provider Registered Successfully!"
