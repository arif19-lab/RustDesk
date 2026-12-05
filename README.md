# RustDesk — Custom Fork (`arif19-lab`)

> **This is a personal fork, not the official RustDesk.** Upstream project: **[rustdesk/rustdesk](https://github.com/rustdesk/rustdesk)** — the official README, installers and support live there.
>
> There are **no releases or prebuilt installers** in this repository. It is source code plus the fork's own documentation. Nothing here is supported; use it at your own risk.

A modified [RustDesk](https://github.com/rustdesk/rustdesk) client (Flutter UI + Rust core) that adds Windows lock-screen unlock, an on-device Gemini Live voice assistant with OS control, a panic/credential-provider shield, and a deploy pipeline that backs up the config before it replaces binaries.

## What this fork adds

| Area | Change |
|---|---|
| **Windows lock-screen unlock** | The unlock action calls `bind.sessionOsLogin` → `session_os_login` (`src/flutter_ffi.rs`, `src/ui_session_interface.rs`) instead of the wrong session binding, so the credential provider actually unlocks the desktop. |
| **Gemini Live voice + tools** | `flutter/lib/gemini/`: `gemini-3.x-live` over WebSocket (session resumption, context-window compression, 16 kHz PCM mic, 24 kHz output), Win32 GDI screen inspection, native file/shell/web tools, and an MCP client (`cua-driver`) with an operator manual. |
| **Panic engine & shield** | `panic_engine.dll` armed from the `--tray` process at boot, `RustDeskShield.dll` credential provider (`NoLockScreen`) plus `WindowInjection.dll`, wired by `deploy.ps1` the same way `install_me` does. |
| **Custom UI** | Desktop: rounded ID/password cards, compact peer cards, reduced menu gaps. Mobile: liquid-glass capsule nav bar, shutter dock panels, stable floating wheel. Silent background connection manager — closing the window never drops a peer. |
| **Deploy tooling** | `Deploy.bat` / `deploy.ps1`: stops the service, snapshots `%APPDATA%\RustDesk\config` to `backups\config\<timestamp>\` (keeps the last five), compiles Rust, builds Flutter, copies the DLLs, restarts the service and the tray. `restore_config.ps1` restores a snapshot with SHA-256 verification, `-List`, `-DryRun` and `-Yes`. |

## Repository layout

```
src/                 Rust app, session protocol, server, Windows/mobile FFI
libs/hbb_common/     shared with rustdesk-server (git submodule)
libs/base/           client-only Rust: options, protos, file transfer
libs/scrap/          screen capture
libs/enigo/          input simulation
flutter/             Flutter UI (desktop/, mobile/, common/, gemini/, web/)
deploy.ps1           build + backup config + deploy to Program Files + restart service
restore_config.ps1   restore a config snapshot
```

## Build

Prerequisites (Windows host): Flutter 3.44+, Visual Studio 2022/2025, LLVM, a Rust toolchain, and `vcpkg` with `libyuv libvpx aom opus --triplet x64-windows-static`. Android needs cargo-ndk 3.1.2, NDK 28.x and the `aarch64-linux-android` target.

```bash
export VCPKG_ROOT="<path>/vcpkg"
export LIBCLANG_PATH="C:/Program Files/LLVM/bin"

cargo build --locked --lib --features flutter   # 1. Rust core -> librustdesk.dll
cd flutter && flutter build windows --release    # 2. UI (copies the DLL)
```

Changing Rust code means step 1 must run **before** step 2, otherwise Flutter ships a stale DLL. `Deploy.bat` (run as Administrator) does both, backs up the config, and restarts the service.

> **A fresh clone does not build as-is.** Generated files are intentionally not tracked: `flutter/lib/generated_bridge.dart`, `src/bridge_generated.rs(.io.rs)` (produced by the project's `flutter_rust_bridge` codegen), `flutter/android/gradlew`, `flutter/android/gradle/wrapper/gradle-wrapper.jar`, and `flutter/web/js/src` (the hand-written web client, kept out of the repo). See [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md) before building.

## Documentation

- [`BUILD_AND_RELEASE.md`](BUILD_AND_RELEASE.md) — build, release, service restart, APK, config backup & restore
- [`DEV_WORKFLOW.md`](DEV_WORKFLOW.md) — daily loop (`cargo watch`, hot reload / hot restart, what to rebuild when)
- [`USER_SETUP_GUIDE.md`](USER_SETUP_GUIDE.md) — end-user install: requirements, `.msi`, portable, phone, verify
- [`PROJECT_MEMORY.md`](PROJECT_MEMORY.md) — current state, strict rules, known release blockers
- [`flutter/lib/gemini/MCP_OS_CONTROL_PLAN.md`](flutter/lib/gemini/MCP_OS_CONTROL_PLAN.md) — Gemini OS-control / MCP architecture
- [`flutter/lib/gemini/KYURA_OPERATOR_MANUAL.md`](flutter/lib/gemini/KYURA_OPERATOR_MANUAL.md) — voice operator manual

Most of these guides are written in Bengali/Banglish.

## Deliberately not in this repository

- `backups/` — config snapshots contain the salted password hash, `salt`, `enc_id` and `key_pair`. Publishing them would leak credentials.
- Built binaries — `RustDeskShield.dll`, `panic_engine.dll`, `WindowInjection.dll`, `.exe`, `.msi`, `.apk`. A clone must build or supply them; without them CMake silently skips bundling and lock-screen unlock / panic features are inert.
- Generated bridge code, Gradle wrapper and `flutter/web/js/src` (see Build above).

## License

AGPL-3.0, inherited from upstream RustDesk — see [`LICENCE`](LICENCE). Any distributed build of this fork must keep the corresponding source available under the same license.

## Credits

All credit for RustDesk itself goes to the [RustDesk project and its contributors](https://github.com/rustdesk/rustdesk). This fork only layers the changes listed above on top of their work.
