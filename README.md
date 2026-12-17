[فارسی](README.fa.md) | **English**

# ClaudeRTL

**Smart Persian RTL, bilingual typography, code fonts, and a Liquid Glass desktop manager for Claude Desktop on Windows.**

![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%2F%2011-0078D4?style=flat-square)
![Dependencies](https://img.shields.io/badge/Dependencies-Zero%20(PS%205.1%20%2B%20.NET%204.8)-2EA043?style=flat-square)
![Offline](https://img.shields.io/badge/Mode-100%25%20Offline%20%26%20Reversible-D97757?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-lightgrey?style=flat-square)

---

## ⚡ Quick Start (30 Seconds)

1. **Download or clone** this repository to any folder on your PC.
2. **Quit Claude Desktop completely:** Right-click Claude in the Windows **System Tray** (near the clock) and click **Quit**.
3. Double-click **`ClaudeRTL-Manager.cmd`**, pick your preferences, and click **اعمال / به‌روزرسانی پچ (Apply / Update Patch)**.

> **When Claude Desktop updates:** Simply quit Claude from the tray, reopen `ClaudeRTL-Manager.cmd`, and click **Apply** again. A separate clean backup is created automatically for the new version.

---

## Why ClaudeRTL?

- **Smart Bilingual RTL (`Chat` & `Claude Code`):** Automatically detects Persian/Arabic vs. English direction per paragraph, list, quote, sidebar conversation title, and interactive prompt—even when a Persian sentence starts with an English word or number—while keeping English paragraphs and UI menus cleanly left-aligned.
- **Flicker-Free Typing & Clean Tables:** Keeps the message composer responsive with zero jumping mid-typing, aligns mixed Persian/English table columns neatly without hiding buttons, and isolates code blocks, URLs, timestamps, and math formulas in LTR.
- **Dual-Layer Offline Typography:** Bundles **Vazirmatn** (for Persian prose only, leaving English UI fonts intact) and **JetBrains Mono** (for code blocks with optional ligatures), plus optical sizing so Persian code comments and strings look crisp and balanced beside Latin code.
- **Workspace Sync Included:** Optionally co-signs Claude's Workspace background service (`cowork-svc.exe`) so Claude Code launches cleanly without `RPC pipe closed` errors.
- **Claude-Native Liquid Glass GUI:** Modern Windows 11/10 WPF manager featuring live chat + code preview, instant font controls, and a collapsible technical log drawer.
- **Zero External Dependencies:** Powered by pure PowerShell 5.1 and `.NET 4.8` C#—no Node.js, Python, or Windows SDK required—with support for both Microsoft Store (**MSIX**) and **Standard EXE** installs.

---

## Safety & Reversibility

- **100% Offline & Open Source:** Zero network calls, zero telemetry, and pure plain-text PowerShell/C# source you can inspect line by line.
- **Immutable Backups & Atomic Writes:** Every file replacement stages to a verified temporary file (`SHA-256` checked) before swapping atomically, so live app files are never left half-written or empty.
- **One-Click Factory Restore:** Click **Restore** (or run `-Restore`) to revert byte-for-byte originals, restore exact Windows permissions, and remove temporary local signing certificates.
- **User Data Untouched:** Your chats, account login, and Claude Desktop preferences remain completely untouched. Read more in [SECURITY.md](SECURITY.md).

---

<details>
<summary><strong>GUI Settings & Custom Fonts (including licensed fonts like IRANYekan)</strong></summary>

- **Persian Font (`فونت فارسی`):** Defaults to built-in **Vazirmatn** (`100–900` Variable). Click **انتخاب فایل...** to load any `.woff2`, `.woff`, `.ttf`, or `.otf` font from your PC.
  - *Using IRANYekan:* Proprietary commercial font binaries are omitted from the public repo. If you own a Fontiran license, drop the 8 `.woff` files into `lib/payload/fonts/iranyekan/` (see [its README](lib/payload/fonts/iranyekan/README.md)) to unlock the built-in 8-weight preset automatically, or pick your licensed font file via Custom Font.
- **Prose Sliders:** Font Scale (`85%–135%`), Font Weight (`300–700`), and Line Height (`1.40–2.10`).
- **Code Font (`فونت کد`):** Choose **JetBrains Mono** (bundled offline), **Cascadia Code**, **Claude Default**, or a **Custom** monospace font; adjust Code Scale (`90%–125%`) and toggle operator **Ligatures** (`=>`, `!==`, `<=`, `->`).
- **Behavior Toggles:** Smart RTL & BiDi (`enableRtl`), Workspace service co-signing (`syncCoworkService`), and optional Quick Entry window patching (`applyQuickEntry`).

</details>

<details>
<summary><strong>CLI Reference (Run-ClaudeRTL & Invoke-ClaudeRTL)</strong></summary>

Use **`Run-ClaudeRTL.cmd`** (defaults to `-Status` when called with no arguments) or **`Invoke-ClaudeRTL.ps1`**:

```powershell
# Inspect installed Claude builds, patch state, and backup health (read-only)
.\Run-ClaudeRTL.cmd -Status

# Run full staging and SHA-256 integrity simulation without modifying Claude
.\Run-ClaudeRTL.cmd -DryRun

# Apply patch headlessly using current settings.json (or override font presets)
.\Run-ClaudeRTL.cmd -Apply -FontPreset vazirmatn -CodeFontPreset jetbrains -SyncCoworkService

# Revert 100% byte-for-byte to original state and remove temporary certs
.\Run-ClaudeRTL.cmd -Restore
```

| Flag | Description |
| :--- | :--- |
| `-Gui` | Launch WPF GUI Manager (default with no switches) |
| `-Apply` | Create verified backup (if needed), patch `app.asar`, sync `ELECTRONASAR`, sign binaries |
| `-Restore` | Restore byte-exact originals, Windows owners/ACLs, and remove temporary cert |
| `-Status` | Show detected installs, patch status, integrity match, and backup status |
| `-DryRun` | Simulate staging & verification cleanly without touching live files |
| `-InstallIndex <int>` | Target a specific installation when both MSIX and EXE installs exist (default `0`) |
| `-FontPreset <name>` | `vazirmatn` \| `iranyekan` \| `custom` (falls back cleanly to `vazirmatn` if local IRANYekan files are absent) |
| `-CodeFontPreset <name>` | `jetbrains` \| `cascadia` \| `default` \| `custom` |
| `-SyncCoworkService` / `-SkipCoworkSync` | Force enable or skip `cowork-svc.exe` co-signing |
| `-ApplyQuickEntry` | Also patch Claude Quick Entry window |
| `-Force` / `-NoElevate` / `-LogPath` | Re-apply over patched target / suppress auto-UAC / custom log path |

</details>

<details>
<summary><strong>Troubleshooting & FAQ</strong></summary>

- **"File is locked by another process" during Apply or Restore:**
  Closing the window only hides Claude in the tray. Right-click the Claude icon in the Windows **System Tray → Quit** (or click **بستن کلاد** in the GUI).
- **`Failed to start Claude's workspace — RPC pipe closed` in Claude Code:**
  Make sure **Workspace Sync (`syncCoworkService`)** is turned **On** when applying the patch so `cowork-svc.exe` shares the same local signing certificate as `claude.exe`.
- **MSIX (`WindowsApps`) vs. Standard EXE installs:**
  MSIX packages belong to `TrustedInstaller`, so `-Apply` and `-Restore` request UAC elevation and restore original Windows ownership afterward. `-Status` and `-DryRun` run without Admin rights.
- **Custom `.woff` / `.woff2` fonts in GUI Live Preview:**
  Windows WPF previews `.ttf` / `.otf` and system-installed fonts directly; `.woff` / `.woff2` web fonts are previewed cleanly inside Claude Desktop itself after patching.
- **Moving to another PC:**
  Copy the repo without `backups/`, `logs/`, and `work/` so the target PC generates fresh backups for its own installed Claude build.

</details>

<details>
<summary><strong>Technical Architecture & Project Structure</strong></summary>

```text
ClaudeRTL/
├── ClaudeRTL-Manager.cmd          # Hidden-console STA GUI launcher (double-click entry point)
├── Run-ClaudeRTL.cmd              # CLI wrapper forwarding arguments to Invoke-ClaudeRTL.ps1
├── Invoke-ClaudeRTL.ps1           # Main orchestrator (-Gui, -Apply, -Restore, -Status, -DryRun)
├── settings.json                  # Portable typography & sync settings
├── SECURITY.md                    # Security model, UAC, temporary cert lifecycle & guarantees
├── CHANGELOG.md                   # Release notes
├── LICENSE                        # MIT License (source code)
├── THIRD_PARTY_LICENSES.md        # Vazirmatn (OFL), JetBrains Mono (OFL) & custom font notices
└── lib/
    ├── ClaudeRTL.AsarEngine.cs    # Pure C# (.NET 4.8) ASAR packer, ELECTRONASAR updater & LockInspector
    ├── ClaudeRTL.Backup.ps1       # Immutable .orig backups, SHA-256 manifests & NTFS Owner/ACL snapshots
    ├── ClaudeRTL.Common.ps1       # Install detection, atomic file copy, font resolution & service helpers
    ├── ClaudeRTL.Gui.ps1          # Claude-Native Liquid Glass WPF desktop UI & Live Preview
    ├── ClaudeRTL.Signing.ps1      # LocalMachine/CurrentUser temporary Authenticode cert management
    ├── ui/JetBrainsMono-Regular.ttf
    └── payload/
        ├── claude-rtl-engine.js   # Smart Per-Block BiDi engine & FontFace IPC loader
        ├── claude-rtl.css         # RTL/table/sidebar/KaTeX styles & dual-layer font stacks
        ├── Vazirmatn[wght].woff2  # Bundled Vazirmatn variable font (SIL OFL 1.1)
        ├── Vazirmatn-OFL.txt
        └── fonts/
            ├── code/              # Bundled JetBrainsMono[wght].woff2 + OFL.txt (SIL OFL 1.1)
            └── iranyekan/         # Optional user-supplied commercial font folder (ignored in Git)
```

</details>

---

## Credits & Licenses

- **Ali Karbakhsh** ([@ali-karbakhsh](https://github.com/ali-karbakhsh)) — Creator & Maintainer
- **Google Antigravity** — AI Engineering & Development Partner

Source code is licensed under the **[MIT License](LICENSE)**. Bundled fonts (**Vazirmatn** and **JetBrains Mono**) are licensed under **SIL OFL 1.1** — see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
