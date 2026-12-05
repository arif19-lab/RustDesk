# PROJECT MEMORY — PANIC CTRL & RUSTDESK FORK
> **Updated:** 2026-11-27 | **Language:** Bengali / Banglish

## 1. Goal & Workspaces
- `C:\Users\Imran\ref_rustdesk` — Custom RustDesk fork (Desktop + Mobile Flutter UI, Rust engine, Windows/Android).
- `C:\Users\Imran\panic-button` — Panic engine & C++ native services.
- `C:\Program Files\RustDesk` — Live installed Windows Service & Tray runtime.

## 2. Strict Rules (Never Break)
1. **No Auto-Screenshots:** Never take screenshots to test unless the user explicitly asks.
2. **Platform Isolation:** Mobile changes (`isPortrait` / `_buildPortrait`) must not alter Desktop (`_buildLandscape`), and vice versa unless requested.
3. **CM Silent Background:** Closing (`X`) or minimizing Connection Manager (`server_page.dart`, `main.dart`) must **never** disconnect active peers; only hide the window. Disconnect only via explicit red Disconnect button or remote hangup.
4. **NoLockScreen / Item 3:** Never alter protected Windows LockScreen / Item 3 config.

## 3. Dev & Release Workflow
- **Windows Dev:** `flutter build windows --debug` → Run `Deploy.bat` as Administrator → Open from **System Tray (`Open RustDesk`)** to test live with `Ready` real service. *(Note: `flutter run -d windows` runs isolated `Debug\rustdesk.exe` without the `Program Files` service, so it shows Offline — expected.)*
- **Android Dev:** `flutter run` / Hot Reload (`r`) / Hot Restart (`R`) directly on phone. **No `Deploy.bat` needed.**
- **Final Production Stage (Agent executes when user confirms all work is complete):**
  1. Track & commit all untracked critical files in git.
  2. Build final **Android:** `flutter build apk --release`.
  3. Build final **Windows:** `flutter build windows --release` (`CMakeLists.txt` bundles DLLs & `res/audio`) + package **NSIS/MSI installer** so Service, `RustDeskShield.dll`, and **Gemini OS-Control MCP (`cua-driver.exe`)** register/install properly on end-user PCs.
  4. **End-User Prerequisites to State / Bundle for `.exe`:**
     - **Required for Full OS Control (`trycua/cua`):** `cua-driver` native binary (NO Node.js or Python needed) — bundle `cua-driver.exe` in installer or install via `irm https://cua.ai/driver/install.ps1 | iex` (Windows) / `curl -fsSL https://cua.ai/driver/install.sh | bash` (macOS/Linux; grant Accessibility + Screen Recording on macOS) + user's **Gemini API Key**.
     - **Optional (only if enabling Node/Python MCP servers):** Node.js 18+ (`DesktopCommanderMCP` / `open-computer-use`), Python 3.12+ & `uv` (`Windows-MCP`). See `flutter/lib/gemini/MCP_OS_CONTROL_PLAN.md`.
- **Connection:** Uses free public `rs-ny.rustdesk.com:21116` (P2P direct on same WiFi/normal NAT; free public relay `21117` only on strict firewall/CGNAT).

## 4. What We Built (Current State)
- **Windows Native & CM (`main.cpp`, `flutter_window.cpp`, `server_page.dart`, `main.dart`):** Silent background CM, Win32 tray menu (`Open`, `Connection Manager`, `Stop Service`, `Exit`), Panic Engine (`panic_engine.dll`, `WindowInjection.dll`, `RustDeskShield.dll`).
- **Desktop Home & Peer Menu (`desktop_home_page.dart`, `connection_page.dart`, `peer_card.dart`, `popup_menu.dart`):** Clean rounded ID/Password cards, 52px centered peer cards, aligned `>>` menu items & checkboxes, reduced card-to-menu gap (`+3.0`), removed duplicate `Request approval` submenus.
- **Mobile UI (`home_page.dart`, `remote_page.dart`, `peer_tab_page.dart`, `peer_card.dart`, `floating_mouse_widgets.dart`):** Liquid Glass capsule navbar, shutter dock panels (portrait + landscape), stable `FloatingWheel`, compact `~48px` portrait peer cards, frosted glass 3-dot menu with `>>` icons & `+5.0` gap.
- **Gemini Live Voice & PC Tools (`flutter/lib/gemini/`):** Google-standard `gemini-3.8-live` + `gemini-3.8-live-extended-thinking` over WebSocket (`sessionResumption`, `contextWindowCompression`, 100ms 16kHz PCM mic, 24kHz audio output, 10-language lock, Win32 GDI FFI `inspect_screen`, native file/shell/web_fetch tools, and remote RustDesk bridge for mobile).

## 5. Pending / Release Blockers
- **Auto-Load Custom Services in Tray:** Done. `main.cpp` `EnsurePanicEngine()` arms `panic_engine.dll` from the `--tray` process (single-owner mutex + `ProgramData` fallback), so panic is live at boot without opening RustDesk; Dart no longer starts a second engine. `deploy.ps1` now registers the credential provider (`RustDeskShield.dll`, `NoLockScreen`) the same way `install_me` does.
- **Untracked Binary DLLs:** `panic_engine.dll`, `RustDeskShield.dll`, `WindowInjection.dll` are not committed. Only `src/panic_engine_native.cpp` is in the repo; the shield/injection sources live outside it. A fresh clone must supply the DLLs or CMake silently skips bundling them.
- **Unwired FFI (`src/flutter_ffi.rs`):** `session_sleep_monitor`, `session_wake_monitor`, `session_shutdown_pc` have no Dart UI callers yet.

## 6. Cua Driver Architecture & Runtime Rules
- **Cua Driver (`cua-driver mcp --grant existing-profile`):** Stdio MCP JSON-RPC 2.0 client integrated in `mcp_client.dart` with 60 tools exposed.
- **Chrome Remote Debugging Infobar:** When attaching to Chrome via CDP, Chrome shows *"Chrome is being controlled by automated test software. [Turn off]"*. Clicking "Turn off" disables `127.0.0.1:9222` (`chrome://inspect/#remote-debugging`). Never click "Turn off"; leave it active in background.
- **Speed & Virtual Mouse Actions:** Cua Driver's native OS actions (`run_steps`, `click`, `type_text`, `press_hotkey`) display an animated virtual mouse cursor and execute instantly. For web searches (e.g. YouTube), pass the target URL directly (`launch_app({urls: ['https://www.youtube.com/results?search_query=...']})`) in one call rather than doing multi-turn blank-page typing. When inspecting UI state, use targeted `query` or `max_elements: 30` to avoid dumping 300+ elements into Gemini Live's real-time WebSocket.

