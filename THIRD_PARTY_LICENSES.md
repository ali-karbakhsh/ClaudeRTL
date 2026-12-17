# Third-Party Licenses & Font Notices

The **ClaudeRTL** source code (`.ps1`, `.cmd`, `.cs`, `.js`, `.css`) is licensed under the [MIT License](LICENSE). Bundled open-source fonts are governed by their respective licenses below.

---

## 1. Vazirmatn (Bundled — Default Persian Font)

- **Files:** `lib/payload/Vazirmatn[wght].woff2`
- **Copyright:** Copyright 2015 The Vazirmatn Project Authors (`https://github.com/rastikerdar/vazirmatn`)
- **License:** SIL Open Font License, Version 1.1
- **License Text:** [lib/payload/Vazirmatn-OFL.txt](lib/payload/Vazirmatn-OFL.txt)

---

## 2. JetBrains Mono (Bundled — Default Code Font)

- **Files:**
  - `lib/payload/fonts/code/JetBrainsMono[wght].woff2`
  - `lib/ui/JetBrainsMono-Regular.ttf`
- **Copyright:** Copyright 2020 The JetBrains Mono Project Authors (`https://github.com/JetBrains/JetBrainsMono`)
- **License:** SIL Open Font License, Version 1.1
- **License Text:** [lib/payload/fonts/code/OFL.txt](lib/payload/fonts/code/OFL.txt)

---

## 3. Optional User-Supplied Commercial Fonts (e.g., IRANYekan)

- **No commercial font binaries are distributed in this repository.**
- `IRANYekan` is a proprietary typeface by Fontiran (`https://fontiran.com`). Users who hold a valid Fontiran license can place their own `.woff` files in `lib/payload/fonts/iranyekan/` (excluded via `.gitignore` and documented in [lib/payload/fonts/iranyekan/README.md](lib/payload/fonts/iranyekan/README.md)), or select any licensed `.woff2`/`.woff`/`.ttf`/`.otf` file via **Custom Font** in the GUI.
