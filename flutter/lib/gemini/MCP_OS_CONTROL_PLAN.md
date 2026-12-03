# OS-Control MCP Architecture & User Setup Requirements

## Selected Open-Source Stack

Instead of maintaining hand-built GUI/OS automation tools from scratch, the Gemini Live agent integrates battle-tested **Model Context Protocol (MCP)** servers via a lightweight Dart `stdio` JSON-RPC MCP client, while our existing Gemini Live model (`gemini-3.8-live`) remains the sole AI brain (no separate LLM or API key required).

### Primary GUI & OS Automation Server: `trycua/cua` (`cua-driver mcp`)
- **Repository:** `https://github.com/trycua/cua`
- **Why chosen:**
  - **No Node.js or Python runtime required** — ships as a native `cua-driver` binary (`cua-driver.exe` on Windows), making `.exe` distribution and installer bundling clean.
  - **Cross-platform:** Windows (Win32, WPF, WinUI, UWP, Electron, Chromium), macOS (`CuaDriver.app`), Linux (X11 & Wayland).
  - **Accessibility Tree + Vision:** Enumerates windows, parses native UI accessibility trees, takes screenshots, and supports **background delivery mode** (can click/type without stealing physical mouse focus).
  - **MCP command:** `cua-driver mcp` (over `stdio`).

### Optional / Complementary MCP Servers (if Node.js 18+ or Python/uv is present)
- **`wonderwhy-er/DesktopCommanderMCP`** (`npx -y @wonderwhy-er/desktop-commander`): Advanced terminal, diff-editing, and process management. *Requires Node.js 18+.*
- **`iFurySt/open-computer-use`**: Cross-platform semantic OS accessibility MCP server. *Requires Node.js 18+.*
- **`CursorTouch/Windows-MCP`**: Deep Windows UIA MCP server. *Requires Python 3.12+/3.14+ and `uv`.*

> **Note:** Our native Dart tools in `lib/gemini/services/gemini_pc_tools.dart` (`run_shell_command`, `read_file`, `write_file`, `search_files`, `web_fetch`, `open_application`, `system_stats`, `list_processes`) require zero external runtime and can run alongside `cua-driver mcp`.

---

## User Prerequisites (What to Tell Users / Integrate into `.exe` Installer)

### Minimum Required (for `.exe` with `cua-driver`)
1. **OS:** Windows 10 / Windows 11 (x64), macOS 14+, or Linux (X11/Wayland).
2. **`cua-driver` binary:**
   - **Windows (PowerShell):**
     ```powershell
     irm https://cua.ai/driver/install.ps1 | iex
     ```
   - **macOS / Linux:**
     ```bash
     /bin/bash -c "$(curl -fsSL https://cua.ai/driver/install.sh)"
     ```
   - **macOS extra permission:** Grant **Accessibility** and **Screen Recording** permissions to `CuaDriver.app` and the host app.
3. **Gemini API Key:** User's Gemini API key configured in Gemini Live Settings.

### Optional (Only if enabling Node.js/Python MCP servers)
- **Node.js 18+** (for `DesktopCommanderMCP` / `open-computer-use`)
- **Python 3.12+ & `uv`** (for `Windows-MCP`)

### Future `.exe` Installer Integration Checklist
- [ ] Bundle `cua-driver.exe` into the Windows installer (or run `install.ps1` silently during first-run setup).
- [ ] Add startup health check in `GeminiLiveService` (`where cua-driver` / `cua-driver --version`) and show a one-click install/status prompt in Settings if missing.
- [ ] On mobile (Android/iOS), route MCP tool calls over the existing RustDesk remote session bridge to the connected Windows/Desktop host.
