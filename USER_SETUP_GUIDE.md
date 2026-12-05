# RustDesk Fork — User Setup Guide

> End-user guide: এই fork প্রথমবার ব্যবহার করতে কী লাগবে ও কীভাবে করতে হবে, ধাপে ধাপে।

## 1. System Requirements

### Windows (PC host)
- Windows 10 / 11 (64-bit)
- .NET Framework 4.7.2+ (Windows-এ built-in)
- WebView2 Runtime (Flutter Windows-এর জন্য; না থাকলে installer নিজে install করবে)
- Administrator rights (service install + lockscreen provider-এর জন্য)
- Internet (প্রথম কানেকশন / rendezvous server-এর জন্য)

### Android (phone client)
- Android 7.0+ (API 24+)
- ~50 MB খালি জায়গা
- Internet (WiFi বা mobile data)
- "Install from unknown sources" অনুমতি (APK sideload-এর জন্য)

### Network
- পিসি ও ফোন একই WiFi/LAN-এ থাকলে direct P2P (দ্রুত)
- ভিন্ন network হলে free public relay (rs-ny.rustdesk.com) ব্যবহার হবে (ধীর কিন্তু কাজ করে)

## 2. Installation (PC)

### Option A — Installer (.msi) [Recommended]
1. `RustDesk-<version>.msi` double-click করো
2. UAC prompt-এ **Yes**
3. Installer স্বয়ংক্রিয়ভাবে:
   - `C:\Program Files\RustDesk\`-এ files রাখবে
   - `RustDesk` Windows service install + start করবে
   - Lockscreen Credential Provider register করবে (Panic button + lockscreen unlock)
   - Start Menu shortcut তৈরি করবে
4. Finish → RustDesk tray icon দেখা যাবে (system tray)

### Option B — Portable (.exe)
1. `RustDesk.exe` যেকোনো folder-এ রাখো
2. **Administrator as run** (service install-এর জন্য)
3. Service install prompt আসলে **Yes**
4. ⚠️ Portable-এ lockscreen provider register হবে না (admin installer ছাড়া)

### Verify installation
- System tray-এ RustDesk icon ✅
- Services (`services.msc`) → `RustDesk` → Status: **Running** ✅
- RustDesk window open করলে একটি **ID** দেখাবে (9-10 digit number) ✅

## 3. Installation (Phone)

1. APK file (`app-debug.apk` বা release APK) phone-এ transfer করো
2. Settings → Security → "Install unknown apps" → browser/file manager-এ allow করো
3. APK tap → Install
4. Open RustDesk app
5. App permission চাইলে (storage, accessibility) → Allow

## 4. First-time Use (PC ↔ Phone)

### Step 1: PC ID note করো
- PC-তে RustDesk open করো → main window-এ **ID** দেখাবে (e.g. `123456789`)
- Optional: permanent password set করো (Settings → Security → Permanent password) — না করলে one-time password প্রতিবার চাইবে

### Step 2: Phone থেকে connect
1. Phone app open → "Remote ID" field-এ PC-এর ID লিখো
2. **Connect** tap
3. PC-তে approval dialog আসবে → **Accept**
4. Password চাইলে:
   - One-time password: PC-তে RustDesk window-এ দেখানো password type করো
   - Permanent password: যা set করেছো তা type করো
5. Connected! 🎉

### Step 3: Reconnect (পরের বার)
- Same phone → same PC ID → Connect
- **Approval চাইবে না** (device trusted হয়ে গেছে)
- **Password চাইবে না** (যদি permanent password set থাকে) — one-time password হলে প্রতিবার নতুন password লাগবে

## 5. Password UX (জেনে রাখো)

| ধরন | আচরণ |
|---|---|
| **One-time password** | প্রতি session-এ নতুন generate হয় → প্রতিবার নতুন password লাগবে |
| **Permanent password** | একবার set করলে persists → আর password চাইবে না ✅ |
| **Approval** | প্রতি device-এ একবার → trusted হয়ে গেলে আর চাইবে না |

> 💡 "বারবার password না দিতে চাইলে permanent password set করো।"

## 6. Special Features (এই fork-এর)

### Lockscreen Unlock
- PC lock থাকলে phone থেকে unlock করা যায়
- প্রথমবার UAC/admin approval লাগতে পারে
- ⚠️ `RustDeskShield.dll` + registry intact থাকতে হবে (uninstall করলে ভেঙে যাবে)

### Panic Button (Credential Provider)
- Lock screen-এ "Panic" button দেখাবে
- Press করলে emergency action trigger হয়
- এটা System32 provider + registry CLSID `{A735A943-BB41-45A5-A444-2CD08FAFC000}`-এর উপর নির্ভর করে

### Trusted Devices
- প্রথম approval-এর পর ওই device token save হয়
- পরের connect-এ approval চাইবে না
- Device remove করতে: PC Settings → Trusted Devices → remove

## 7. Uninstall

### PC
- Control Panel → Programs → RustDesk → Uninstall
- অথবা `uninstall_me` (RustDesk-এর built-in uninstall)
- ⚠️ Uninstall করলে service + lockscreen provider + config (ID/password) সব মুছে যাবে
- Config backup চাইলে: `%APPDATA%\RustDesk\config\` manually copy করো আগে

### Phone
- Settings → Apps → RustDesk → Uninstall

## 8. Troubleshooting

| সমস্যা | সমাধান |
|---|---|
| PC-তে ID দেখাচ্ছে না | Service running কিনা check (`services.msc` → RustDesk → Running) |
| Phone connect হচ্ছে না | PC ও phone same network কিনা check; firewall allow করো |
| "Permission denied" / install fail | Administrator as run করো |
| Lockscreen unlock কাজ করছে না | `RustDeskShield.dll` + registry intact কিনা check; reinstall করো |
| Panic button দেখা যাচ্ছে না | Credential Provider registered কিনা check (`reg query HKLM\SOFTWARE\Classes\CLSID\{A735A943-BB41-45A5-A444-2CD08FAFC000}`) |
| Password বারবার চাইছে | One-time password ব্যবহার হচ্ছে → permanent password set করো |
| Old ID/data থেকে যাচ্ছে | `%APPDATA%\RustDesk\config` rename/delete করো |

## 9. Security Notes

- ✅ Permanent password encrypted save হয়
- ✅ Trusted devices token-based (peer-ID ভিত্তিক auto-trust সরানো হয়েছে — security-র জন্য)
- ✅ Lockscreen provider OS-level credential provider — সুরক্ষিত
- ⚠️ One-time password শুধু ওই session-এর জন্য valid
- ⚠️ Config folder (`%APPDATA%\RustDesk\config`) backup/transfer করলে ID/password leak হতে পারে — সাবধানে রাখো

## 10. Support / Issues

- GitHub: issue open করো (fork repo)
- Log file: `%APPDATA%\RustDesk\log\` (debug info-র জন্য)
- Service log: Event Viewer → Application → RustDesk

---

**Quick Start (TL;DR):**
1. PC: `.msi` install → service running ✅
2. Phone: APK install ✅
3. PC ID note → Phone-এ type → Connect → Accept → password → Connected ✅
4. Permanent password set → next time no password ✅