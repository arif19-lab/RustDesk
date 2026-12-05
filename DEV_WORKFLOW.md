# Dev Workflow — Short Step-by-Step

> Professional developer-এর মতো কাজ করার জন্য short guide।

## একবার সেটআপ (one-time)

```bash
# 1. cargo-watch install
cargo install cargo-watch

# 2. vcpkg env (Git Bash)
export VCPKG_ROOT="C:/Users/<you>/ref_rustdesk/vcpkg"
export LIBCLANG_PATH="C:/Program Files/LLVM/bin"
```

## Daily Development (২টি terminal)

### Terminal 1 — Rust (auto-build)
```bash
cargo watch -x "build --locked --lib --features flutter"
```
- Rust file save → auto compile → DLL update (~10-30s)
- Error দেখালে terminal-এ red text

### Terminal 2 — Flutter (hot reload)
```bash
cd flutter && flutter run -d windows
```
- App window open হবে
- Dart change → press `r` → instant hot reload (1-2s)
- Rust DLL change → press `R` → hot restart (new DLL load)

## কী বদলালে কী করবে

| Change | Action | সময় |
|---|---|---|
| Dart/UI | press `r` | 1-2s |
| Rust code | auto (cargo watch) → press `R` | 10-30s |
| Dependency add | `cargo build` / `flutter pub get` | 1-3 min |
| Final release | `Deploy.bat` | 3-5 min |

## গুরুত্বপূর্ণ নিয়ম

1. **`target/` মুছবে না** → cache loss → full rebuild (2+ min)
2. **Dev-এ `--release` use করবে না** → slow, unnecessary
3. **`flutter build` dev-এ use করবে না** → `flutter run` use করো
4. **Rust change-এ hot reload (r) কাজ করবে না** → hot restart (R) লাগবে
5. **`Deploy.bat` শুধু testing/release-এ** → daily dev-এ নয়

## Android Dev

```bash
# Terminal 1
cd flutter && bash ndk_arm64.sh   # Rust lib build (one-time per change)

# Terminal 2
flutter run -d <device-id>       # hot reload works for Dart
```
- Rust change → rerun `ndk_arm64.sh` → app restart

## Quick Reference

```
Daily:     cargo watch + flutter run  →  seconds
Testing:   Deploy.bat                  →  3-5 min
Release:   cargo build --release + flutter build --release  →  5-10 min
```

**TL;DR:** Professional dev = `cargo watch` (terminal 1) + `flutter run` (terminal 2) + hot reload/restart। Full build শুধু final release-এ।