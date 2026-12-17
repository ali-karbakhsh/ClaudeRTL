# Security Policy & Architecture

**ClaudeRTL** runs 100% locally on your Windows machine with zero network requests and zero telemetry. Every action is transparent, verifiable, and completely reversible.

---

## Why Administrator Privileges (UAC) May Be Requested

- **Microsoft Store / MSIX Builds (`WindowsApps`):** Windows protects `C:\Program Files\WindowsApps\*` under `NT AUTHORITY\SYSTEM` ownership. Updating `app.asar` and `claude.exe` inside MSIX packages requires temporary Administrator access (`UAC`) to modify files and capture/restore the exact Windows owner and ACL permissions.
- **Workspace Service Sync (`CoworkVMService`):** Co-signing `cowork-svc.exe` requires stopping/restarting the Windows service and installing the temporary local certificate under `LocalMachine`.
- **Standard Installs & Read-Only Checks:** Checking `-Status` and running `-DryRun` require no elevation. Writable user-scoped installations under `%LOCALAPPDATA%\AnthropicClaude` also work cleanly without Store ownership changes when `CoworkVMService` sync is not needed.

---

## Temporary Local Code Signing (`CN=ClaudeRTL-LocalSigner`)

Electron desktop applications validate `app.asar` integrity via an embedded `ELECTRONASAR` hash inside `claude.exe`. Updating that hash invalidates Anthropic's original Authenticode signature.

To keep Windows application integrity and Workspace IPC working cleanly:

1. `ClaudeRTL` generates a local, machine-bound self-signed Code Signing certificate (`CN=ClaudeRTL-LocalSigner`, non-exportable key) strictly inside your local certificate store.
2. It signs only your locally patched `claude.exe` (and `cowork-svc.exe` when Workspace sync is enabled).
3. When you run **Restore**, `ClaudeRTL` restores the byte-exact Anthropic-signed binaries (`SHA-256` verified) and **removes every `CN=ClaudeRTL-LocalSigner` certificate** from `My`, `Root`, and `TrustedPublisher`.

---

## Windows SmartScreen & Antivirus False Positives

- Scripts downloaded from the Internet or executables carrying a fresh self-signed local certificate may occasionally trigger SmartScreen or heuristic AV alerts.
- **Plain-Text Inspectable Source:** All PowerShell scripts (`.ps1`), batch wrappers (`.cmd`), frontend styles/scripts (`.css`/`.js`), and the pure C# ASAR/integrity module (`lib/ClaudeRTL.AsarEngine.cs`) are plain-text source code compiled at runtime by Windows `.NET Framework 4.8`—zero opaque precompiled binaries exist anywhere in the repository.

---

## Offline, Privacy & Recovery Guarantees

- **Zero Network Calls & Zero Telemetry:** No external HTTP requests, analytics, update pings, or CDN font fetches are ever made.
- **Atomic File Writes & Immutable Backups:** Originals are saved as read-only `.orig` backups with `manifest.sha256.json` + NTFS Owner/ACL snapshots before the first patch. All file writes stream to a same-directory `.rtl.tmp` file, verify byte length and `SHA-256`, and swap atomically so live files are never left truncated.
- **User Data Untouched:** Your Claude Desktop chats, account state, extensions, and application settings remain completely untouched during both patching and restoring.

---

## Reporting a Vulnerability

If you discover a security concern, unsafe file/ACL edge case, or potential vulnerability, please open a **Private Security Advisory** on GitHub (`Security` -> `Advisories` -> `New draft security advisory`) rather than disclosing details publicly before a fix is ready.
