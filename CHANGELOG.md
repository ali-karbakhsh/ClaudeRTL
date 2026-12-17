# Changelog

All notable changes to **ClaudeRTL** are documented in this file.

## [1.0.0] - 2026-12-17

### Added
- **Pure C# ASAR & Integrity Engine (`lib/ClaudeRTL.AsarEngine.cs`):** Built-in `.NET Framework 4.8` ASAR reader/packer, 4 MB block-hash `ELECTRONASAR` integrity calculator, and Electron Fuse updater with zero Node.js, Python, or Windows SDK dependencies.
- **Version-Agnostic Bundle Injection:** Injects self-contained IIFE hooks before `//# sourceMappingURL=` / EOF without relying on minified bundler symbol names, resilient across Claude Desktop updates.
- **Smart Per-Block BiDi Engine (`lib/payload/claude-rtl-engine.js`, `lib/payload/claude-rtl.css`):**
  - Supports both **Chat** and **Claude Code** conversations, user message bubbles, mixed `<br>` lines inside `<p>` and `<li>`, nested lists, blockquotes, and `AskUserQuestion` cards.
  - Flicker-free `.ProseMirror` composer preserving LTR alignment for pure-English paragraphs while keeping mixed RTL/LTR Persian sentences naturally right-aligned.
  - Left sidebar session titles and header conversation title alignment with left-edge fade masks and hover `...` button clearance.
  - Unified RTL column alignment and horizontal scroll origin for mixed/wide Markdown tables, `.epitaxy-table-expand` overlap clearance, and strict LTR isolation on `pre`, `code`, inline code, links, paths, message timestamps, and KaTeX formulas.
- **Dual-Layer Offline Typography:**
  - Bundles **Vazirmatn** (Variable `100–900`, SIL OFL 1.1) filtered via `unicode-range` to Persian/Arabic characters so Latin UI fonts stay untouched, plus optional support for user-supplied licensed fonts (such as local **IRANYekan** `.woff` weights) and a **Custom Font** file picker.
  - Bundles **JetBrains Mono** Variable (`100–800`, SIL OFL 1.1) alongside **Cascadia Code**, **Claude Default**, or custom code fonts, paired with an optical `ClaudeRTL-CodeFa` (`size-adjust: 94%`) Persian-in-code fallback, `line-height: 1.6`, configurable code scale (`90%–125%`), and toggleable ligatures.
- **Claude-Native Liquid Glass WPF GUI (`lib/ClaudeRTL.Gui.ps1`):** Borderless `WindowChrome` with Windows 11 DWM rounded corners/backdrop, custom glass control templates, live mini-chat + syntax-highlighted code preview, and a collapsible technical log drawer.
- **Safety, Atomic Deployment & Recovery:** Supports both MSIX (`WindowsApps`) and Standard EXE (`%LOCALAPPDATA%\AnthropicClaude`) installs; optional `CoworkVMService` (`cowork-svc.exe`) co-signing to prevent `RPC pipe closed`; immutable `.orig` backups with `manifest.sha256.json` + Windows NTFS Owner/ACL snapshots; atomic `.rtl.tmp` + `SHA-256` verified file replacement (`Copy-FileWithRetry`); resilient `-Status`/`-DryRun`/`-Restore` handling when live `app.asar` is damaged or empty; and automatic `CN=ClaudeRTL-LocalSigner` certificate cleanup on restore. User chats, account data, and Claude settings remain untouched.
