@echo off
setlocal EnableExtensions

net session >nul 2>&1
if not errorlevel 1 goto :admin
echo Requesting Administrator Privileges...
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
exit /b 0

:admin
cls
echo ========================================================
echo   RUSTDESK CREDENTIAL PROVIDER (LOCKSCREEN AUTO-UNLOCK)
echo ========================================================
echo.

echo [1/3] Copying DLLs to System32 and RustDesk...
taskkill /F /IM RuntimeBroker_rustdesk.exe >nul 2>&1
copy /Y "C:\Users\Imran\ref_rustdesk\RustDeskShield.dll" "C:\Windows\System32\RustDeskShield.dll"
copy /Y "C:\Users\Imran\ref_rustdesk\RustDeskShield.dll" "C:\Program Files\RustDesk\RustDeskShield.dll"
copy /Y "C:\Users\Imran\ref_rustdesk\WindowInjection.dll" "C:\Program Files\RustDesk\WindowInjection.dll"

echo.
echo [2/3] Registering Credential Provider into Windows Registry...
reg add "HKLM\SOFTWARE\Classes\CLSID\{A735A943-BB41-45A5-A444-2CD08FAFC000}" /ve /d "RustDesk Credential Provider" /f
reg add "HKLM\SOFTWARE\Classes\CLSID\{A735A943-BB41-45A5-A444-2CD08FAFC000}\InprocServer32" /ve /d "C:\Windows\System32\RustDeskShield.dll" /f
reg add "HKLM\SOFTWARE\Classes\CLSID\{A735A943-BB41-45A5-A444-2CD08FAFC000}\InprocServer32" /v "ThreadingModel" /d "Apartment" /f
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Providers\{A735A943-BB41-45A5-A444-2CD08FAFC000}" /ve /d "RustDesk Credential Provider" /f
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization" /v "NoLockScreen" /t REG_DWORD /d 1 /f

echo.
echo [3/3] Verifying Registration...
reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Providers\{A735A943-BB41-45A5-A444-2CD08FAFC000}"
if not errorlevel 1 (
    echo.
    echo ========================================================
    echo   [SUCCESS] RustDesk Credential Provider is ACTIVE!
    echo   Windows Lockscreen 1-Tap Unlock is now enabled 24/7.
    echo ========================================================
) else (
    echo.
    echo [ERROR] Registration failed. Please check permissions.
)

echo.
pause
