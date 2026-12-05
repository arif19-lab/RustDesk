# RustDesk Fork — Build & Release Guide

> সংক্ষিপ্ত কিন্তু সম্পূর্ণ গাইড। প্রতিটি ধাপ ক্রমানুসারে করতে হবে।

## 1. Architecture (এক নজরে)

```
┌─────────────────────────────────────────────────────────────┐
│  Flutter UI (Dart)  ──FFI──►  Rust core (librustdesk.dll)   │
│  flutter/               src/, libs/                          │
│                                                              │
│  Windows Service "RustDesk" (LocalSystem) ──► loads DLL     │
│  Lockscreen provider (RustDeskShield.dll + CLSID) ──► KEEP   │
└─────────────────────────────────────────────────────────────┘
```

- **Rust core** = `src/`, `libs/` → compile হয় `cargo` দিয়ে → `librustdesk.dll`
- **Flutter UI** = `flutter/` → `flutter build` দিয়ে build; Rust compile করে না, শুধু DLL কপি করে
- **Service** = `RustDesk` Windows service, LocalSystem account-এ চলে, DLL load করে

## 2. Prerequisites (একবার সেটআপ)

```bash
# vcpkg (project folder-এ)
git clone https://github.com/microsoft/vcpkg.git vcpkg
cd vcpkg && bootstrap-vcpkg.bat
vcpkg install libyuv libvpx aom opus --triplet x64-windows-static --classic

# Env vars (Git Bash)
export VCPKG_ROOT="C:/Users/<you>/ref_rustdesk/vcpkg"
export LIBCLANG_PATH="C:/Program Files/LLVM/bin"
```

- Flutter 3.44+, VS 2022/2025 Community, LLVM, Rust toolchain
- Android: cargo-ndk 3.1.2, NDK 28.x, `rustup target add aarch64-linux-android`

## 3. Build Steps (Windows) — ক্রম গুরুত্বপূর্ণ

```bash
# Step 1: Rust compile (librustdesk.dll তৈরি)
VCPKG_ROOT="..." LIBCLANG_PATH="..." cargo build --locked --lib --features flutter

# Step 2: Flutter build (DLL কপি + UI build)
cd flutter && flutter build windows --release && cd ..

# Step 3: installer (.msi) — Flutter's build pipeline
cd flutter && flutter build windows --release  # installer target if configured
```

> ⚠️ **Rust code বদলালে Step 1 আগে চালাতেই হবে।** `flutter build` একা চালালে পুরনো DLL কপি হয়।
> সবচেয়ে নিরাপদ: **`Deploy.bat`** চালাও — এটা cargo + flutter + copy একসাথে করে।

## 4. Release vs Debug

| | Debug | Release |
|---|---|---|
| কমান্ড | `cargo build --lib --features flutter` | `cargo build --release --lib --features flutter` |
| DLL | `target/debug/librustdesk.dll` (78 MB) | `target/release/librustdesk.dll` (ছোট) |
| Flutter | `flutter build windows --debug` | `flutter build windows --release` |
| ব্যবহার | development/testing | production release |

Production-এ সবসময় `--release` ব্যবহার করো।

## 5. Service Restart (DLL replace-এর পর বাধ্যতামূলক)

Service চলমান থাকলে DLL lock হয় → "Permission denied"।

```powershell
Stop-Service -Name "RustDesk" -Force
# DLL replace here
Start-Service -Name "RustDesk"
```

অথবা `Deploy.bat` (এটা নিজেই service stop/copy/start করে)।

## 6. Android APK

```bash
# Rust lib
cd flutter && bash ndk_arm64.sh   # cargo-ndk
# APK build
flutter build apk --release
```

- প্রয়োজন: cargo-ndk 3.1.2, NDK 28.x, `aarch64-linux-android` target
- ⚠️ এই মেশিনে `openssl-src` build fail হয় (MSYS perl issue) → pre-built openssl বা perl fix লাগবে
- APK-এর `librustdesk.so` যাচাই: `strings librustdesk.so | grep trusted-auto-peers` → `0` হতে হবে

## 7. Fresh ID / Clean State (test-এর জন্য)

RustDesk ID/password/peers থাকে `%APPDATA%\RustDesk\config\`-এ (Program Files নয়)।

```powershell
Stop-Service -Name "RustDesk" -Force
taskkill /F /IM rustdesk.exe /T   # elevated if needed
Remove-Item "$env:APPDATA\RustDesk\config" -Recurse -Force
Start-Service -Name "RustDesk"
Start-Process "C:\Program Files\RustDesk\RustDesk.exe"
```

- `remote_id = ''` + empty `peers/` = fresh state ✅
- Config backup (`config_old_*`) মুছে ফেলো (stale data restore হতে পারে)

### Config auto-backup (`Deploy.bat`)

`deploy.ps1` প্রতিবার চালানোর সময় (service stop-এর পরে, binary copy-র আগে) পুরো config folder snapshot নেয়:

```
backups\config\20261204-001500\   ← RustDesk.toml, RustDesk2.toml, RustDesk_local.toml, peers\*
├── fingerprint.txt               ← content hash (backup আর বদলায়নি হলে নতুন folder তৈরি হয় না)
```

- শেষ **৫টি** backup রাখা হয়, পুরনোটা auto-delete; `backups/` gitignored
- **Restore (script):** `restore_config.ps1` → `.\restore_config.ps1 -List` (কী আছে দেখো) / `-DryRun` (কী restore হবে দেখো, কিছু বদলাবে না) / `.\restore_config.ps1` (সর্বশেষ backup) / `.\restore_config.ps1 -Stamp 20261204-001643` / `-Yes` (prompt ছাড়া)
  - নিজেই admin elevation নেয়, service + tray বন্ধ করে, বর্তমান config `backups\pre-restore\<stamp>\`-এ সরিয়ে রাখে, তারপর restore + SHA256 verify + service/tray start করে
- **Restore (manual):** service + tray বন্ধ → `backups\config\<stamp>\*` কপি করে `%APPDATA%\RustDesk\config\`-এ বসাও → service start
- এতে `enc_id` (ID), `password`+`salt` (permanent password) আর `key_pair` — সবই ফিরে আসে; backup না থাকলে ওই তিনটে regenerate হয় (নতুন ID + পুরনো password অচল)

## 8. Lockscreen Provider — কখনো মুছবে না

```
C:\Windows\System32\RustDeskShield.dll          (1,245,670 bytes)
Registry: HKLM\SOFTWARE\Classes\CLSID\{A735A943-BB41-45A5-A444-2CD08FAFC000}
          "Panic Credential Provider"
NoLockScreen = 1
```

- `register_provider.ps1` / `Register-RustDeskShield.bat` এগুলো install করে
- `unregister_provider.ps1` (নতুন, `-KeepProvider` option) rollback-এর জন্য
- `src/platform/windows.rs` `get_after_install()` (~1729) shield install করে; `uninstall_me()`-এ cleanup নেই (ইচ্ছাকৃত)

## 9. Git / Branch

```bash
git branch: feature/custom-fork
commits: d4ea0f1 (104 files), d4a09cb (fix)
push: git remote add mine <url> && git push -u mine feature/custom-fork
```

- vcpkg/, *.dll, *.log, flutter/android/build/, test scripts → `.gitignore`-এ আছে

## 10. Troubleshooting

| সমস্যা | কারণ | সমাধান |
|---|---|---|
| "Permission denied" DLL copy | Service চলমান | Service stop → copy → start |
| Flutter build succeeds but old code চলে | cargo build করা হয়নি | `cargo build` আগে চালাও |
| Config reset হয় না | Elevated process lock | `request_elevation` + taskkill |
| Android build fail (openssl) | MSYS perl missing | Pre-built openssl বা perl install |
| Old ID/peers থেকে যায় | config folder মুছা হয়নি | `%APPDATA%\RustDesk\config` rename/delete |

## 11. Password UX (যা আশা করা যায়)

- **One-time password** → প্রতি session-এ নতুন (expected, security)
- **Permanent password** → একবার দিলে persists ✅
- **Approval** → প্রতি device-এ একবার (`trusted_devices`, token-based)
- Peer-ID ভিত্তিক auto-trust সরানো হয়েছে (unverified) → security-র জন্য

---

**TL;DR:** `cargo build` → `flutter build --release` → service restart. Rust code বদলালে সবসময় `cargo build` আগে। Lockscreen provider কখনো মুছবে না। Config = `%APPDATA%\RustDesk\config`।