/* Claude Desktop Smart Per-Block BiDi Engine (Pure Vanilla JS, CSP-safe, React-safe)
 * Fixes all 6 real-world bugs:
 *  1. Zero-flicker ProseMirror per-paragraph BiDi via synchronous microtask + reentrancy guard + hysteresis; never locks root.
 *  2. Mixed user-message bubbles align each <p> independently.
 *  3. RTL tables keep all columns straight right-aligned while preserving LTR isolate on English cells + top spacer for Expand button.
 *  4. <p> with <br>-separated mixed-direction lines uses safe CSS unicode-bidi: plaintext without splitting React nodes.
 *  5. Inline code, KaTeX (.katex, .katex-inline, .math), URLs, and file paths locked to dir="ltr" + unicode-bidi: isolate.
 *  6. AskUserQuestion radio option labels, descriptions, and headings in Claude Code properly aligned RTL.
 *  7. Smart RTL for left sidebar chat/session titles (excluding nav menus/folders/profile) and top header chat title.
 */
(function initClaudeRtlEngine() {
  "use strict";

  if (globalThis.__claudeRtlEngineStarted) return;
  globalThis.__claudeRtlEngineStarted = true;

  var TECH_TOKENS = new Set([
    "js", "ts", "jsx", "tsx", "css", "html", "sql", "xml", "json", "yaml", "yml",
    "npm", "git", "api", "ui", "ux", "db", "orm", "cli", "ide", "cpu", "gpu", "ram",
    "http", "https", "url", "cdn", "jwt", "dom", "node", "vue", "php", "ios", "sdk",
    "ssh", "tcp", "udp", "ip", "dns", "ssl", "tls", "aws", "gcp", "ai", "mcp", "ws", "ipc"
  ]);

  var PUNCT_TABLE = new Uint8Array(12288);
  [40, 41, 91, 93, 123, 125, 60, 62, 34, 39, 171, 187, 8220, 8221, 8222, 8223, 8242, 8243, 8216, 8217, 8249, 8250].forEach(function (cp) {
    if (cp < PUNCT_TABLE.length) PUNCT_TABLE[cp] = 1;
  });

  var RE_SYMBOLS_ONLY = /^[\d\u06F0-\u06F9\u0660-\u0669\s\-–—−_*•·‣▪◦○●□■◆◇☆★+#@+=~`|\\\/.,!?:;…]+$/;
  var RE_LIST_NUM = /^[\d\u06F0-\u06F9\u0660-\u0669]+[.\-):]$/;
  var RE_ARROWS = /(?:<==|==>|<--|-->|<=|=>|<-|->|[-–—−]{1,}>)/g;
  var RE_ARROW_SINGLE = /^(?:<==|==>|<--|-->|<=|=>|<-|->|[-–—−]{1,}>)$/;
  var RE_URL = /^(?:https?:\/\/|www\.|app:\/\/|claude-ui:\/\/)/i;
  var RE_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  var RE_PATH = /^(?:[A-Za-z]:[\\/]|~?[\\/])[\w.\-\\/ :@%+=~]+$|^[\w.\-\\/]+(?:\/|\\)[\w.\-\\/]+$/;
  var RE_EXT = /\.([a-zA-Z0-9]{1,5})$/;
  var RE_FILE_CHARS = /^[\w.-]+$/;
  var RE_SEMVER = /^v?\d+(?:\.\d+){1,3}(?:[-+][\w.-]+)?$/i;
  var RE_FENCED_CODE = /```[\s\S]*?```/g;
  var RE_INLINE_CODE = /`[^`]+`/g;
  var RE_MD_IMG = /!\[[^\]]*\]\([^)]*\)/g;
  var RE_MD_LINK = /\[([^\]]+)\]\([^)]*\)/g;
  var RE_MD_HEADING = /^#{1,6}\s+/gm;
  var RE_MD_BOLD = /(\*\*|__)(.*?)\1/g;
  var RE_MD_ITALIC = /(\*|_)([^*\n]+?)\1/g;
  var RE_WS = /\s+/;

  function isRtlCode(c) {
    return (c >= 0x0600 && c <= 0x06FF) ||
      (c >= 0x0590 && c <= 0x05FF) ||
      (c >= 0x0750 && c <= 0x077F) ||
      (c >= 0x08A0 && c <= 0x08FF) ||
      (c >= 0xFB50 && c <= 0xFDFF) ||
      (c >= 0xFE70 && c <= 0xFEFF);
  }

  function isLatinCode(c) {
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
  }

  function hasRtlChar(str) {
    for (var i = 0; i < str.length; i++) {
      if (isRtlCode(str.charCodeAt(i))) return true;
    }
    return false;
  }

  function hasLatinChar(str) {
    for (var i = 0; i < str.length; i++) {
      if (isLatinCode(str.charCodeAt(i))) return true;
    }
    return false;
  }

  function isEmojiCode(cp) {
    return (cp >= 0x1F300 && cp <= 0x1F5FF) ||
      (cp >= 0x1F600 && cp <= 0x1F64F) ||
      (cp >= 0x1F680 && cp <= 0x1F6FF) ||
      (cp >= 0x1F900 && cp <= 0x1F9FF) ||
      (cp >= 0x1FA70 && cp <= 0x1FAFF) ||
      (cp >= 0x2600 && cp <= 0x26FF) ||
      (cp >= 0x2700 && cp <= 0x27BF) ||
      (cp >= 0x1F3FB && cp <= 0x1F3FF) ||
      (cp >= 0x1F1E6 && cp <= 0x1F1FF) ||
      cp === 0x200D ||
      (cp >= 0xFE00 && cp <= 0xFE0F) ||
      cp === 0x20E3 ||
      (cp >= 0xE0020 && cp <= 0xE007F);
  }

  function stripMarkdown(text) {
    if (!text) return "";
    if (text.indexOf("`") === -1 && text.indexOf("*") === -1 && text.indexOf("#") === -1 && text.indexOf("[") === -1) {
      return text;
    }
    return text
      .replace(RE_FENCED_CODE, " ")
      .replace(RE_INLINE_CODE, " ")
      .replace(RE_MD_IMG, " ")
      .replace(RE_MD_LINK, "$1")
      .replace(RE_MD_HEADING, "")
      .replace(RE_MD_BOLD, "$2")
      .replace(RE_MD_ITALIC, "$2");
  }

  function isIgnoredTechToken(word) {
    if (!word) return false;
    var len = word.length;
    if (len >= 2 && len <= 5) {
      var allUpper = true;
      for (var i = 0; i < len; i++) {
        var ch = word.charCodeAt(i);
        if (ch < 65 || ch > 90) { allUpper = false; break; }
      }
      if (allUpper) return true;
    }
    if (len <= 5 && TECH_TOKENS.has(word.toLowerCase())) return true;
    if (len > 4 && RE_URL.test(word)) return true;
    if (word.indexOf("@") !== -1 && RE_EMAIL.test(word)) return true;
    if ((word.indexOf("/") !== -1 || word.indexOf("\\") !== -1) && RE_PATH.test(word)) return true;
    if (word.indexOf(".") !== -1) {
      if (RE_EXT.test(word) && RE_FILE_CHARS.test(word)) return true;
      if (RE_SEMVER.test(word)) return true;
    }
    return false;
  }

  function trimTokenPunct(tok) {
    if (!tok) return tok;
    var start = 0;
    var end = tok.length;
    while (start < end) {
      var c = tok.charCodeAt(start);
      if (c === 45 || c === 95 || c === 42 || c === 35 || c === 43 || c === 61 || c === 126 ||
          c === 96 || c === 124 || c === 92 || c === 47 || c === 46 || c === 44 || c === 33 ||
          c === 63 || c === 58 || c === 59 || c === 64 || c === 60 || c === 62 || c === 8211 ||
          c === 8212 || c === 8722 || c === 8226 || c === 183 || c === 8227 || c === 9642 ||
          c === 9702 || c === 9675 || c === 9679 || c === 9633 || c === 9632 || c === 9670 ||
          c === 9671 || c === 9734 || c === 9733 || c === 8230) {
        start++;
      } else break;
    }
    while (end > start) {
      var c2 = tok.charCodeAt(end - 1);
      if (c2 === 44 || c2 === 58 || c2 === 59 || c2 === 33 || c2 === 63 || c2 === 8230 || c2 === 46) {
        end--;
      } else break;
    }
    return tok.slice(start, end);
  }

  function stripBracketsAndEmoji(str) {
    if (!str) return "";
    var out = "";
    for (var i = 0; i < str.length;) {
      var cp = str.codePointAt(i);
      var step = cp > 0xFFFF ? 2 : 1;
      if (!((cp < PUNCT_TABLE.length && PUNCT_TABLE[cp]) || isEmojiCode(cp))) {
        out += step === 2 ? str[i] + str[i + 1] : str[i];
      }
      i += step;
    }
    return out;
  }

  function tokenizeDirectionFlags(text) {
    var cleaned = stripBracketsAndEmoji(stripMarkdown(text).replace(RE_ARROWS, " ")).trim();
    if (!cleaned) return [];
    var parts = cleaned.split(RE_WS);
    var flags = [];
    for (var i = 0; i < parts.length; i++) {
      var raw = parts[i];
      if (!raw || RE_ARROW_SINGLE.test(raw)) continue;
      var tok = trimTokenPunct(raw);
      if (!tok) continue;
      if (hasRtlChar(tok)) {
        flags.push(true);
      } else if (!RE_SYMBOLS_ONLY.test(tok) && !RE_LIST_NUM.test(tok) && !isIgnoredTechToken(tok)) {
        for (var j = 0; j < tok.length; j++) {
          if (isLatinCode(tok.charCodeAt(j))) {
            flags.push(false);
            break;
          }
        }
      }
    }
    return flags;
  }

  function analyzeTextDirection(text, prevDir) {
    if (!text || typeof text !== "string") return null;
    var trimmed = text.trim();
    if (!trimmed) return null;

    var hasRtl = hasRtlChar(trimmed);
    var hasLatin = hasLatinChar(trimmed);
    if (hasRtl && !hasLatin) return "rtl";
    if (!hasRtl && hasLatin) return "ltr";
    if (!hasRtl && !hasLatin) return null;

    var flags = tokenizeDirectionFlags(trimmed);
    var n = flags.length;
    if (n === 0) return hasRtl ? "rtl" : "ltr";

    var totalRtl = 0;
    var longestRtlRun = 0;
    var curRun = 0;
    var trailingLtr = 0;
    for (var k = 0; k < n; k++) {
      if (flags[k]) {
        totalRtl++;
        curRun++;
        if (curRun > longestRtlRun) longestRtlRun = curRun;
        trailingLtr = 0;
      } else {
        curRun = 0;
        trailingLtr++;
      }
    }

    var firstRtl = flags[0];
    var lastRtl = flags[n - 1];
    var totalLtr = n - totalRtl;

    // Hysteresis for live typing: if tied or marginal within 1 token when already established, preserve prevDir
    if (prevDir && n >= 2 && Math.abs(totalRtl - totalLtr) <= 1 && !(firstRtl && lastRtl) && !(!firstRtl && !lastRtl)) {
      return prevDir;
    }

    if (n >= 2) {
      if (firstRtl && lastRtl) return "rtl";
      if (!firstRtl && !lastRtl) {
        return (longestRtlRun >= 4 && (longestRtlRun > (trailingLtr << 1) || totalRtl > totalLtr)) ? "rtl" : "ltr";
      }
    }

    if (n < 5) {
      if (totalRtl === 0) return "ltr";
      return (firstRtl || totalRtl === n || totalRtl >= totalLtr) ? "rtl" : "ltr";
    }

    if (n <= 10) {
      var half = (n + 1) >> 1;
      var firstHalfRtl = 0;
      for (var m = 0; m < half; m++) {
        if (flags[m]) firstHalfRtl++;
      }
      if (firstHalfRtl > half / 2) return "rtl";
      if (firstHalfRtl < half / 2) return "ltr";
      return totalRtl > n / 2 ? "rtl" : "ltr";
    }

    var pct = (totalRtl / n) * 100;
    if (pct >= 70 || pct <= 30) return totalRtl > n / 2 ? "rtl" : "ltr";
    if (lastRtl && totalRtl > n / 2) return "rtl";
    if (Math.abs(totalRtl - totalLtr) <= 10) return firstRtl ? "rtl" : "ltr";
    return totalRtl > n / 2 ? "rtl" : "ltr";
  }

  var CONTAINER_SELECTOR = [
    ".standard-markdown",
    ".progressive-markdown",
    ".font-claude-response",
    ".prose",
    '[data-cds="Prose"]',
    '[data-cds="AssistantMessage"]',
    ".cds-user-message-body",
    ".epitaxy-step-words",
    ".epitaxy-document-prose",
    ".epitaxy-user-list",
    '[class*="markdown"]',
    "#standard-markdown-artifact",
    "#markdown-artifact",
    '[data-testid="user-message"]',
    '[data-testid*="message"]',
    ".font-user-message",
    '[data-testid="ask-user-answers-card"]',
    "[data-ask-user-input-banner]",
    '[data-cds="AskUserQuestion"]',
    "main"
  ].join(", ");

  var UI_CHROME_SELECTOR = 'nav, aside, header, [data-sidebar], [role="navigation"], [role="menubar"], [role="toolbar"], [data-cds="MessageActions"]';

  var CODE_MATH_SELECTOR = [
    "pre",
    "code",
    "kbd",
    "samp",
    "[data-not-prose]",
    ".cm-editor",
    ".cm-content",
    ".cm-line",
    '[data-streamdown="code-block"]',
    "[data-language]",
    '[class^="InlineCode-"]',
    '[class*=" InlineCode-"]',
    ".katex",
    ".katex-inline",
    ".katex-display",
    ".math",
    ".math-inline",
    ".math-display",
    ".math-pending",
    '[role="math"]'
  ].join(", ");

  var BLOCK_SELECTOR = 'p, h1, h2, h3, h4, h5, h6, li, blockquote, [role="blockquote"], dt, dd, figcaption, caption, [data-code-line-group]';

  var SIDEBAR_ROOT_SELECTOR = ".dframe-sidebar, aside, nav, [data-sidebar]";
  var SIDEBAR_SESSION_CONTAINER_SELECTOR = '.df-session-list, [data-testid="sidebar-recents"], [data-recents-list], [data-group-list]';
  var SIDEBAR_EXCLUDE_SELECTOR = [
    "[data-sidebar-group-label]",
    ".df-footer-row",
    "[data-sidebar-footer]",
    "[data-placeholder-label]",
    "[data-empty-group-hint]",
    "[data-show-less]",
    "[data-nav-end-spacer]",
    "[data-editing]",
    "[data-cds-rename-box]",
    "[data-row-controls]",
    ".df-row-description",
    ".df-name-suffix",
    ".df-leading-slot"
  ].join(", ");

  var HEADER_ROOT_SELECTOR = ".dframe-chrome-title-slot, .dframe-header, .epitaxy-titlebar, header";
  var HEADER_TITLE_SELECTOR = [
    ".dframe-chrome-title-slot .dframe-fade-label",
    ".dframe-chrome-title-slot .truncate",
    ".dframe-chrome-title-slot [data-pane-title]",
    ".dframe-chrome-title-slot [data-title-menu-trigger]",
    '.dframe-chrome-title-slot [data-testid="chat-title-button"]',
    ".dframe-header .dframe-fade-label",
    ".dframe-header [data-pane-title]",
    '.dframe-header [data-testid="channel-created-thread-title"]',
    ".dframe-header [data-title-menu-trigger]",
    '.dframe-header [data-testid="chat-title-button"]',
    ".dframe-header [data-static-title] > *",
    ".dframe-header [data-split-title]",
    'header [data-testid="chat-title-button"]',
    'header [data-testid="channel-created-thread-title"]',
    "header [data-title-menu-trigger]",
    "header [data-pane-title]"
  ].join(", ");

  var blockCache = new WeakMap();
  var sidebarCache = new WeakMap();
  var headerCache = new WeakMap();
  var containerStates = new WeakMap();
  var activeContainers = new Set();
  var wiredEditors = new WeakSet();
  var observedChromeRoots = new WeakSet();
  var pendingContainers = new Set();
  var containerRaf = 0;
  var rootTimer = null;
  var chromeTimer = null;
  var intersectionObserver = null;

  function isInsideCodeOrMath(el) {
    return !!(el && el.closest && el.closest(CODE_MATH_SELECTOR));
  }

  function isInsideUiChrome(el) {
    return !!(el && el.closest && el.closest(UI_CHROME_SELECTOR));
  }

  function isIconElement(el) {
    return !!(el && el.closest && el.closest('[data-cds="Icon"], svg'));
  }

  function getTextSignature(text) {
    var len = text.length;
    if (len <= 40) return len + ":" + text;
    return len + ":" + text.slice(0, 20) + "|" + text.slice(-20);
  }

  function extractProseText(el) {
    if (!el) return "";
    if (!el.querySelector || !el.querySelector(CODE_MATH_SELECTOR)) {
      return el.textContent || "";
    }
    var out = "";
    var walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        var p = node.parentElement;
        if (p && p.closest && p.closest(CODE_MATH_SELECTOR + ', [data-cds="Icon"], svg')) {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var cur;
    while ((cur = walker.nextNode())) {
      out += cur.nodeValue + " ";
    }
    return out.trim() ? out : (el.textContent || "");
  }

  function setDirSafe(el, dir) {
    if (!el || el.nodeType !== 1) return;
    if (el.getAttribute("data-claude-rtl-dir") !== dir) {
      el.setAttribute("data-claude-rtl-dir", dir);
    }
    if (el.getAttribute("dir") !== dir) {
      el.setAttribute("dir", dir);
    }
  }

  function clearMixedBr(el) {
    if (el.hasAttribute("data-claude-rtl-mixed-br")) {
      el.removeAttribute("data-claude-rtl-mixed-br");
    }
    if (el.hasAttribute("data-claude-rtl-mixed-dir")) {
      el.removeAttribute("data-claude-rtl-mixed-dir");
    }
  }

  // Bug 3/4: Inspect <p> or <li> with direct <br> children safely without mutating React DOM nodes
  function splitLinesByBr(blockEl) {
    var lines = [""];
    var walker = document.createTreeWalker(blockEl, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        if (node.nodeType === 1) {
          if (node.tagName === "BR") {
            var owner = node.parentElement ? node.parentElement.closest("p, li, blockquote, pre") : null;
            return (!owner || owner === blockEl) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
          }
          if (node.matches && node.matches(CODE_MATH_SELECTOR + ', [data-cds="Icon"], svg, p, ul, ol, blockquote')) {
            return NodeFilter.FILTER_REJECT;
          }
          return NodeFilter.FILTER_SKIP;
        }
        var txtOwner = node.parentElement ? node.parentElement.closest("p, li, blockquote, pre") : null;
        if (txtOwner && txtOwner !== blockEl) return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var cur;
    while ((cur = walker.nextNode())) {
      if (cur.nodeType === 1 && cur.tagName === "BR") {
        lines.push("");
      } else if (cur.nodeType === 3) {
        lines[lines.length - 1] += cur.nodeValue;
      }
    }
    return lines;
  }

  function hasDirectBr(blockEl) {
    var brs = blockEl.querySelectorAll("br");
    for (var i = 0; i < brs.length; i++) {
      var owner = brs[i].parentElement ? brs[i].parentElement.closest("p, li, blockquote, pre") : null;
      if (!owner || owner === blockEl) return true;
    }
    return false;
  }

  function lockCodeAndMath(root) {
    if (!root || !root.querySelectorAll) return;
    var nodes = root.querySelectorAll(CODE_MATH_SELECTOR);
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i];
      if (n.getAttribute("dir") !== "ltr") n.setAttribute("dir", "ltr");
      if (n.getAttribute("data-claude-rtl-lock") !== "ltr") n.setAttribute("data-claude-rtl-lock", "ltr");
    }
    // Lock Claude Code metadata timestamps/actions outside user message body so "12 hours ago" never flips
    var metaNodes = root.querySelectorAll(
      '[data-cds="UserMessage"] time, [data-cds="AssistantMessage"] time, ' +
      '[data-cds="UserMessage"] .tabular-nums, [data-cds="MessageActions"]'
    );
    for (var m = 0; m < metaNodes.length; m++) {
      var mn = metaNodes[m];
      if (mn.closest && mn.closest(".cds-user-message-body, .prose, [data-cds=\"Prose\"], .epitaxy-step-words")) continue;
      if (mn.getAttribute("dir") !== "ltr") mn.setAttribute("dir", "ltr");
      if (mn.getAttribute("data-claude-rtl-lock") !== "ltr") mn.setAttribute("data-claude-rtl-lock", "ltr");
    }
    var links = root.querySelectorAll("a[href]");
    for (var j = 0; j < links.length; j++) {
      var a = links[j];
      if (isInsideCodeOrMath(a)) continue;
      var txt = (a.textContent || "").trim();
      if (txt && !hasRtlChar(txt) && (RE_URL.test(txt) || RE_PATH.test(txt) || RE_EMAIL.test(txt))) {
        if (a.getAttribute("dir") !== "ltr") a.setAttribute("dir", "ltr");
        if (a.getAttribute("data-claude-rtl-lock") !== "ltr") a.setAttribute("data-claude-rtl-lock", "ltr");
      }
    }
  }

  function processBlock(el) {
    if (!el || el.nodeType !== 1) return null;
    if (isIconElement(el) || isInsideCodeOrMath(el) || isInsideUiChrome(el)) return null;
    if (el.closest && el.closest('button, [role="button"], [role="menuitem"], .ProseMirror, time')) return null;

    // Multi-line Claude Code UserMessage <p> wrapping per-line [data-code-line-group] spans:
    // Let each [data-code-line-group] decide its own RTL/LTR independently without forcing a wrong parent dir.
    if (el.tagName === "P" && el.querySelector && el.querySelector("[data-code-line-group]")) {
      clearMixedBr(el);
      var lineGroups = el.querySelectorAll("[data-code-line-group]");
      var gRtl = 0;
      var gLtr = 0;
      for (var gi = 0; gi < lineGroups.length; gi++) {
        var gd = processBlock(lineGroups[gi]);
        if (gd === "rtl") gRtl++;
        else if (gd === "ltr") gLtr++;
      }
      if (gRtl > 0 && gLtr > 0) {
        if (el.getAttribute("data-claude-rtl-multi") !== "1") el.setAttribute("data-claude-rtl-multi", "1");
        if (el.hasAttribute("data-claude-rtl-dir")) el.removeAttribute("data-claude-rtl-dir");
        if (el.hasAttribute("dir")) el.removeAttribute("dir");
        return "rtl";
      }
      if (el.hasAttribute("data-claude-rtl-multi")) el.removeAttribute("data-claude-rtl-multi");
      var gDir = gRtl > 0 ? "rtl" : (gLtr > 0 ? "ltr" : null);
      if (gDir) {
        setDirSafe(el, gDir);
        return gDir;
      }
    }

    // Bug 3: Check <p> and <li> with direct <br> for opposing line directions
    if ((el.tagName === "P" || el.tagName === "LI") && hasDirectBr(el)) {
      var lines = splitLinesByBr(el);
      var rtlLines = 0;
      var ltrLines = 0;
      for (var li = 0; li < lines.length; li++) {
        var lineTxt = lines[li].trim();
        if (!lineTxt) continue;
        var ld = analyzeTextDirection(lineTxt);
        if (ld === "rtl") rtlLines++;
        else if (ld === "ltr") ltrLines++;
      }
      if (rtlLines > 0 && ltrLines > 0) {
        var domDir = rtlLines >= ltrLines ? "rtl" : "ltr";
        if (el.getAttribute("data-claude-rtl-mixed-br") !== "1") {
          el.setAttribute("data-claude-rtl-mixed-br", "1");
        }
        if (el.getAttribute("data-claude-rtl-mixed-dir") !== domDir) {
          el.setAttribute("data-claude-rtl-mixed-dir", domDir);
        }
        if (el.hasAttribute("data-claude-rtl-dir")) el.removeAttribute("data-claude-rtl-dir");
        if (el.hasAttribute("dir")) el.removeAttribute("dir");
        return domDir;
      }
    }
    clearMixedBr(el);
    if (el.hasAttribute("data-claude-rtl-multi")) el.removeAttribute("data-claude-rtl-multi");

    var raw = extractProseText(el);
    var trimmed = raw.trim();
    if (!trimmed) return null;

    var sig = getTextSignature(trimmed);
    var cached = blockCache.get(el);
    var dir;
    if (cached && cached.sig === sig) {
      dir = cached.dir;
    } else {
      dir = analyzeTextDirection(trimmed, cached ? cached.dir : null);
      if (!dir) return null;
      blockCache.set(el, { sig: sig, dir: dir });
    }

    setDirSafe(el, dir);
    return dir;
  }

  function processLists(root) {
    var lists = root.querySelectorAll("ul, ol");
    for (var i = 0; i < lists.length; i++) {
      var list = lists[i];
      if (isInsideCodeOrMath(list) || isInsideUiChrome(list)) continue;
      if (list.closest && list.closest(".ProseMirror")) continue;
      var items = list.children;
      var rtlCount = 0;
      var ltrCount = 0;
      for (var j = 0; j < items.length; j++) {
        var item = items[j];
        var d = item.getAttribute("data-claude-rtl-dir");
        if (!d && item.getAttribute("data-claude-rtl-mixed-br") === "1") {
          d = item.getAttribute("data-claude-rtl-mixed-dir");
        }
        if (d === "rtl") rtlCount++;
        else if (d === "ltr") ltrCount++;
      }
      if (rtlCount > 0 || ltrCount > 0) {
        setDirSafe(list, rtlCount >= ltrCount ? "rtl" : "ltr");
      }
    }
  }

  // Bug 4: Straight column alignment + wide table scroll + Expand button clearance
  function processTables(root) {
    var tables = root.querySelectorAll("table");
    for (var i = 0; i < tables.length; i++) {
      var table = tables[i];
      if (isInsideCodeOrMath(table) || isInsideUiChrome(table)) continue;
      var cells = table.querySelectorAll("th, td, caption");
      var combined = "";
      for (var j = 0; j < cells.length; j++) {
        var t = (cells[j].textContent || "").trim();
        if (t) combined += " " + t;
        if (combined.length > 2000) break;
      }
      var tableDir = analyzeTextDirection(combined);
      if (!tableDir) continue;

      var maxCols = 0;
      var rows = table.rows;
      for (var r = 0; r < rows.length && r < 5; r++) {
        if (rows[r].cells && rows[r].cells.length > maxCols) {
          maxCols = rows[r].cells.length;
        }
      }
      var isWideRtl = tableDir === "rtl" && maxCols >= 4;
      if (isWideRtl) {
        if (table.getAttribute("data-claude-rtl-wide") !== "1") table.setAttribute("data-claude-rtl-wide", "1");
      } else if (table.hasAttribute("data-claude-rtl-wide")) {
        table.removeAttribute("data-claude-rtl-wide");
      }

      var scroller = table.closest ? table.closest(".epitaxy-table-scroll, .md-table-scroll, .overflow-x-auto") : null;
      if (scroller) {
        if (scroller.getAttribute("data-claude-rtl-table-scroll") !== tableDir) {
          scroller.setAttribute("data-claude-rtl-table-scroll", tableDir);
        }
        if (scroller.getAttribute("dir") !== tableDir) {
          scroller.setAttribute("dir", tableDir);
        }
        if (isWideRtl) {
          if (scroller.getAttribute("data-claude-rtl-wide") !== "1") scroller.setAttribute("data-claude-rtl-wide", "1");
        } else if (scroller.hasAttribute("data-claude-rtl-wide")) {
          scroller.removeAttribute("data-claude-rtl-wide");
        }
        var fig = scroller.parentElement;
        if (fig && fig.querySelector) {
          var expandSpan = fig.querySelector(":scope > .epitaxy-table-expand");
          if (expandSpan && expandSpan.children && expandSpan.children.length > 0 && tableDir === "rtl") {
            if (fig.getAttribute("data-claude-rtl-has-expand") !== "1") {
              fig.setAttribute("data-claude-rtl-has-expand", "1");
            }
          } else if (fig.hasAttribute("data-claude-rtl-has-expand")) {
            fig.removeAttribute("data-claude-rtl-has-expand");
          }
        }
      }

      setDirSafe(table, tableDir);
      for (var k = 0; k < cells.length; k++) {
        var cell = cells[k];
        var cellTxt = extractProseText(cell).trim();
        if (!cellTxt) continue;
        var cellDir = analyzeTextDirection(cellTxt) || tableDir;
        if (cell.getAttribute("data-claude-rtl-cell") !== cellDir) {
          cell.setAttribute("data-claude-rtl-cell", cellDir);
        }
        if (cell.getAttribute("dir") !== cellDir) {
          cell.setAttribute("dir", cellDir);
        }
        if (isWideRtl) {
          if (cellTxt.length <= 26 && cellTxt.indexOf("\n") === -1) {
            if (cell.getAttribute("data-claude-rtl-cell-size") !== "compact") cell.setAttribute("data-claude-rtl-cell-size", "compact");
          } else if (cellTxt.length >= 42) {
            if (cell.getAttribute("data-claude-rtl-cell-size") !== "wide") cell.setAttribute("data-claude-rtl-cell-size", "wide");
          } else if (cell.hasAttribute("data-claude-rtl-cell-size")) {
            cell.removeAttribute("data-claude-rtl-cell-size");
          }
        } else if (cell.hasAttribute("data-claude-rtl-cell-size")) {
          cell.removeAttribute("data-claude-rtl-cell-size");
        }
      }
    }
  }

  // Bug 6: AskUserQuestion headings, radio option labels & descriptions
  function processAskUserQuestion(root) {
    var cards = [];
    if (root.matches && root.matches('[data-cds="AskUserQuestion"], [data-testid="ask-user-answers-card"], [data-ask-user-input-banner]')) {
      cards.push(root);
    }
    if (root.querySelectorAll) {
      var inner = root.querySelectorAll('[data-cds="AskUserQuestion"], [data-testid="ask-user-answers-card"], [data-ask-user-input-banner]');
      for (var i = 0; i < inner.length; i++) cards.push(inner[i]);
    }
    for (var c = 0; c < cards.length; c++) {
      var card = cards[c];
      var targets = card.querySelectorAll(
        '[data-cds-question-text], [id$="-heading"], [data-cds-option-row] span.text-primary, [data-cds-option-row] span.text-footnote, [role="listitem"] span.text-primary, [role="listitem"] span.text-footnote, [role="listitem"] [id$="-description"]'
      );
      for (var t = 0; t < targets.length; t++) {
        var el = targets[t];
        if (isIconElement(el) || isInsideCodeOrMath(el)) continue;
        var txt = (el.textContent || "").trim();
        if (!txt) continue;
        var d = analyzeTextDirection(txt);
        if (!d) continue;
        if (el.getAttribute("data-claude-rtl-qtext") !== d) {
          el.setAttribute("data-claude-rtl-qtext", d);
        }
        if (el.getAttribute("dir") !== d) {
          el.setAttribute("dir", d);
        }
      }
      var inputs = card.querySelectorAll('input[type="text"], textarea');
      for (var inp = 0; inp < inputs.length; inp++) {
        wireComposer(inputs[inp]);
      }
    }
  }

  function extractUiTitleText(el) {
    if (!el) return "";
    if (!el.querySelector || !el.querySelector('[data-cds="Icon"], svg, .df-name-suffix, kbd, [data-row-controls]')) {
      return el.textContent || "";
    }
    var out = "";
    var walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        var p = node.parentElement;
        if (p && p.closest && p.closest('[data-cds="Icon"], svg, .df-name-suffix, kbd, [data-row-controls]')) {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var cur;
    while ((cur = walker.nextNode())) {
      out += cur.nodeValue;
    }
    return out;
  }

  function resolveSidebarLabelTarget(rowEl) {
    if (!rowEl) return null;
    if (rowEl.matches && rowEl.matches("[data-row]")) {
      var labelHost = rowEl.querySelector("[data-row-label]");
      if (labelHost) {
        var fade = labelHost.querySelector(".dframe-fade-label");
        if (fade) return fade;
        var inner = labelHost.querySelector(":scope > span.min-w-0:not(.df-name-suffix)");
        return inner || labelHost;
      }
      return rowEl.querySelector(".dframe-fade-label") || null;
    }
    // Fallback for classic <a> session links outside [data-row]
    return rowEl.querySelector('.dframe-fade-label, .truncate, [dir="auto"]') || rowEl;
  }

  function isSessionSidebarRow(rowEl) {
    if (!rowEl || rowEl.nodeType !== 1) return false;
    if (!rowEl.closest || !rowEl.closest(SIDEBAR_ROOT_SELECTOR)) return false;
    if (rowEl.closest(SIDEBAR_EXCLUDE_SELECTOR)) return false;
    if (rowEl.querySelector && rowEl.querySelector("[data-sidebar-group-label], [data-show-less], [data-editing], [data-cds-rename-box]")) {
      return false;
    }
    if (rowEl.matches("[data-row]")) {
      if (rowEl.closest(SIDEBAR_SESSION_CONTAINER_SELECTOR)) return true;
      if (rowEl.hasAttribute("data-row-key")) return true;
      var mainLink = rowEl.querySelector('a[data-row-main-button][href*="/chat/"], a[data-row-main-button][href*="/code/"], a[data-row-main-button][href*="/cowork/"]');
      return !!mainLink;
    }
    if (rowEl.matches('a[href*="/chat/"], a[href*="/code/"], a[href*="/cowork/"]')) {
      if (rowEl.closest("[data-row]")) return false;
      var href = rowEl.getAttribute("href") || "";
      if (/^\/(?:chats|recents|new)\/?(?:[?#]|$)/i.test(href)) return false;
      return true;
    }
    return false;
  }

  function applySidebarTitleDirection(rowEl) {
    if (!isSessionSidebarRow(rowEl)) return;
    var labelEl = resolveSidebarLabelTarget(rowEl);
    if (!labelEl || labelEl.closest(SIDEBAR_EXCLUDE_SELECTOR) || isInsideCodeOrMath(labelEl)) return;

    var txt = extractUiTitleText(labelEl).trim();
    if (!txt) {
      if (labelEl.hasAttribute("data-claude-rtl-sidebar-dir")) labelEl.removeAttribute("data-claude-rtl-sidebar-dir");
      if (rowEl.hasAttribute("data-claude-rtl-sidebar-row")) rowEl.removeAttribute("data-claude-rtl-sidebar-row");
      return;
    }

    var sig = getTextSignature(txt);
    var cached = sidebarCache.get(labelEl);
    var dir;
    if (cached && cached.sig === sig) {
      dir = cached.dir;
    } else {
      dir = analyzeTextDirection(txt, cached ? cached.dir : null);
      sidebarCache.set(labelEl, { sig: sig, dir: dir });
    }

    if (dir === "rtl") {
      if (labelEl.getAttribute("data-claude-rtl-sidebar-dir") !== "rtl") {
        labelEl.setAttribute("data-claude-rtl-sidebar-dir", "rtl");
      }
      if (labelEl.getAttribute("dir") !== "rtl") {
        labelEl.setAttribute("dir", "rtl");
      }
      if (rowEl.getAttribute("data-claude-rtl-sidebar-row") !== "rtl") {
        rowEl.setAttribute("data-claude-rtl-sidebar-row", "rtl");
      }
    } else if (
      labelEl.getAttribute("data-claude-rtl-sidebar-dir") === "rtl" ||
      rowEl.hasAttribute("data-claude-rtl-sidebar-row")
    ) {
      labelEl.setAttribute("data-claude-rtl-sidebar-dir", "ltr");
      if (labelEl.getAttribute("dir") !== "ltr") {
        labelEl.setAttribute("dir", "ltr");
      }
      rowEl.removeAttribute("data-claude-rtl-sidebar-row");
    }
  }

  function processSidebarTitles(root) {
    if (!root || root.nodeType !== 1) return;
    if (root.closest) {
      var hostRow = root.closest('[data-row], a[href*="/chat/"], a[href*="/code/"], a[href*="/cowork/"]');
      if (hostRow) applySidebarTitleDirection(hostRow);
    }
    var scanScope = root;
    if (root.matches && !root.matches(SIDEBAR_ROOT_SELECTOR) && !root.querySelector(SIDEBAR_ROOT_SELECTOR)) {
      if (!root.closest || !root.closest(SIDEBAR_ROOT_SELECTOR)) return;
    }
    var candidates = scanScope.querySelectorAll(
      '.dframe-sidebar [data-row], aside [data-row], nav [data-row], [data-sidebar] [data-row], ' +
      '.dframe-sidebar a[href*="/chat/"], .dframe-sidebar a[href*="/code/"], .dframe-sidebar a[href*="/cowork/"], ' +
      'aside a[href*="/chat/"], nav a[href*="/chat/"]'
    );
    for (var i = 0; i < candidates.length; i++) {
      applySidebarTitleDirection(candidates[i]);
    }
  }

  function applyHeaderTitleDirection(el) {
    if (!el || el.nodeType !== 1) return;
    if (isIconElement(el) || isInsideCodeOrMath(el)) return;
    // Prefer inner fade/truncate element when button wraps both label and dropdown caret
    if (el.querySelector && !el.matches(".dframe-fade-label, .truncate") &&
        el.querySelector(".dframe-fade-label, .truncate")) {
      return;
    }
    var txt = extractUiTitleText(el).trim();
    if (!txt) {
      if (el.hasAttribute("data-claude-rtl-header-dir")) el.removeAttribute("data-claude-rtl-header-dir");
      return;
    }
    var sig = getTextSignature(txt);
    var cached = headerCache.get(el);
    var dir;
    if (cached && cached.sig === sig) {
      dir = cached.dir;
    } else {
      dir = analyzeTextDirection(txt, cached ? cached.dir : null);
      headerCache.set(el, { sig: sig, dir: dir });
    }
    if (dir === "rtl") {
      if (el.getAttribute("data-claude-rtl-header-dir") !== "rtl") {
        el.setAttribute("data-claude-rtl-header-dir", "rtl");
      }
      if (el.getAttribute("dir") !== "rtl") {
        el.setAttribute("dir", "rtl");
      }
    } else if (dir === "ltr" && el.getAttribute("data-claude-rtl-header-dir") === "rtl") {
      el.setAttribute("data-claude-rtl-header-dir", "ltr");
      if (el.getAttribute("dir") !== "ltr") {
        el.setAttribute("dir", "ltr");
      }
    }
  }

  function processHeaderTitles(root) {
    if (!root || root.nodeType !== 1) return;
    var scope = root;
    if (root.closest) {
      var hdr = root.closest(HEADER_ROOT_SELECTOR);
      if (hdr) scope = hdr;
    }
    if (scope.matches && scope.matches(HEADER_TITLE_SELECTOR)) {
      applyHeaderTitleDirection(scope);
    }
    if (scope.querySelectorAll) {
      var list = scope.querySelectorAll(HEADER_TITLE_SELECTOR);
      for (var i = 0; i < list.length; i++) {
        applyHeaderTitleDirection(list[i]);
      }
    }
  }

  function scheduleChromeSync() {
    if (chromeTimer) return;
    chromeTimer = setTimeout(function () {
      chromeTimer = null;
      if (!document.body) return;
      processSidebarTitles(document.body);
      processHeaderTitles(document.body);
    }, 120);
  }

  function observeChromeRoot(el) {
    if (!el || observedChromeRoots.has(el)) return;
    observedChromeRoots.add(el);
    var mo = new MutationObserver(function (mutations) {
      var touched = false;
      for (var i = 0; i < mutations.length; i++) {
        var m = mutations[i];
        if (m.type === "characterData" || (m.addedNodes && m.addedNodes.length > 0)) {
          touched = true;
          break;
        }
      }
      if (touched) scheduleChromeSync();
    });
    mo.observe(el, { childList: true, subtree: true, characterData: true });
  }

  function processContainer(container) {
    if (!container || !container.isConnected || isInsideUiChrome(container)) return;
    if (container.closest && container.closest(".ProseMirror")) return;

    if (container.getAttribute("data-claude-rtl-prose") !== "1") {
      container.setAttribute("data-claude-rtl-prose", "1");
    }

    lockCodeAndMath(container);
    processAskUserQuestion(container);

    var blocks = container.querySelectorAll(BLOCK_SELECTOR);
    var rtlBlocks = 0;
    var ltrBlocks = 0;

    if (blocks.length > 0) {
      for (var i = 0; i < blocks.length; i++) {
        var bDir = processBlock(blocks[i]);
        if (bDir === "rtl") rtlBlocks++;
        else if (bDir === "ltr") ltrBlocks++;
      }
      processLists(container);
      processTables(container);
    } else {
      processTables(container);
    }

    var isUserMsg = container.matches && container.matches('[data-testid="user-message"], .font-user-message, .cds-user-message-body');
    if (isUserMsg) {
      if (rtlBlocks > 0 && ltrBlocks > 0) {
        if (container.getAttribute("data-claude-rtl-multi") !== "1") {
          container.setAttribute("data-claude-rtl-multi", "1");
        }
        if (container.hasAttribute("data-claude-rtl-dir")) container.removeAttribute("data-claude-rtl-dir");
      } else {
        if (container.hasAttribute("data-claude-rtl-multi")) container.removeAttribute("data-claude-rtl-multi");
        if (blocks.length === 0) {
          processBlock(container);
        } else {
          setDirSafe(container, rtlBlocks >= ltrBlocks ? "rtl" : "ltr");
        }
      }
    } else if (blocks.length === 0 && container.tagName !== "MAIN" &&
        !(container.matches && container.matches('[data-cds="AskUserQuestion"], [data-testid="ask-user-answers-card"], [data-ask-user-input-banner]'))) {
      processBlock(container);
    }
  }

  function scheduleContainerProcess(container) {
    pendingContainers.add(container);
    if (containerRaf) return;
    containerRaf = requestAnimationFrame(function () {
      containerRaf = 0;
      var batch = Array.from(pendingContainers);
      pendingContainers.clear();
      for (var i = 0; i < batch.length; i++) {
        var c = batch[i];
        var st = containerStates.get(c);
        if (!st) continue;
        var now = Date.now();
        if (now - st.lastRun >= 100) {
          st.lastRun = now;
          processContainer(c);
        } else if (!st.timer) {
          (function (target, state) {
            state.timer = setTimeout(function () {
              state.timer = null;
              state.lastRun = Date.now();
              processContainer(target);
            }, 120);
          })(c, st);
        }
      }
    });
  }

  function observeContainer(container) {
    if (!container || containerStates.has(container)) return;
    if (container.closest && container.closest(".ProseMirror")) return;
    var state = { observer: null, lastRun: 0, timer: null };
    containerStates.set(container, state);

    if (intersectionObserver) {
      intersectionObserver.observe(container);
    } else {
      attachContainerMutationObserver(container, state);
      processContainer(container);
    }
  }

  function attachContainerMutationObserver(container, state) {
    if (state.observer) return;
    var mo = new MutationObserver(function (mutations) {
      var meaningful = false;
      for (var i = 0; i < mutations.length; i++) {
        var m = mutations[i];
        if (m.type === "characterData") {
          if ((m.target.nodeValue || "").trim().length > 0) {
            meaningful = true;
            break;
          }
        } else if (m.addedNodes && m.addedNodes.length > 0) {
          meaningful = true;
          break;
        }
      }
      if (meaningful) scheduleContainerProcess(container);
    });
    mo.observe(container, { childList: true, subtree: true, characterData: true });
    state.observer = mo;
    activeContainers.add(container);
  }

  function detachContainerMutationObserver(container, state) {
    if (state.observer) {
      state.observer.disconnect();
      state.observer = null;
    }
    if (state.timer) {
      clearTimeout(state.timer);
      state.timer = null;
    }
    activeContainers.delete(container);
  }

  // Bug 1 Fix: Zero-flicker ProseMirror / textarea composer handler
  // Runs synchronously via microtask before Chromium paints frame; never touches root .ProseMirror dir
  var composerMutating = false;
  var composerCache = new WeakMap();
  var composerObservers = new WeakMap();

  function processComposer(editor) {
    if (!editor || !editor.isConnected || composerMutating) return;
    composerMutating = true;
    try {
      if (editor.tagName === "TEXTAREA" || editor.tagName === "INPUT") {
        var val = (editor.value || "").trim();
        if (!val) {
          if (editor.hasAttribute("data-claude-rtl-dir")) editor.removeAttribute("data-claude-rtl-dir");
          if (editor.hasAttribute("dir")) editor.removeAttribute("dir");
          return;
        }
        var prev = composerCache.get(editor) || null;
        var dir = analyzeTextDirection(val, prev);
        if (dir) {
          composerCache.set(editor, dir);
          setDirSafe(editor, dir);
        }
        return;
      }

      // Ensure root .ProseMirror NEVER holds forced rtl/ltr lock
      if (editor.hasAttribute("data-claude-rtl-dir")) editor.removeAttribute("data-claude-rtl-dir");
      if (editor.getAttribute("dir") === "rtl" || editor.getAttribute("dir") === "ltr") {
        editor.removeAttribute("dir");
      }

      var blocks = editor.querySelectorAll("p, li, h1, h2, h3, h4, h5, h6, blockquote");
      for (var i = 0; i < blocks.length; i++) {
        var blk = blocks[i];
        var pText = (blk.textContent || "").trim();
        if (!pText) {
          if (blk.hasAttribute("data-claude-rtl-dir")) blk.removeAttribute("data-claude-rtl-dir");
          if (blk.hasAttribute("dir")) blk.removeAttribute("dir");
          composerCache.delete(blk);
          continue;
        }
        var pPrev = composerCache.get(blk) || blk.getAttribute("data-claude-rtl-dir") || null;
        var pDir = analyzeTextDirection(pText, pPrev);
        if (pDir) {
          composerCache.set(blk, pDir);
          setDirSafe(blk, pDir);
        }
      }
    } finally {
      var obs = composerObservers.get(editor);
      if (obs) obs.takeRecords();
      composerMutating = false;
    }
  }

  function wireComposer(editor) {
    if (!editor || wiredEditors.has(editor)) return;
    wiredEditors.add(editor);

    var queued = false;
    var scheduleMicro = function () {
      if (queued || composerMutating) return;
      queued = true;
      queueMicrotask(function () {
        queued = false;
        processComposer(editor);
      });
    };

    editor.addEventListener("input", scheduleMicro, { passive: true });
    editor.addEventListener("paste", scheduleMicro, { passive: true });
    editor.addEventListener("compositionend", scheduleMicro, { passive: true });

    if (editor.tagName !== "TEXTAREA" && editor.tagName !== "INPUT") {
      // Catch ProseMirror transaction attribute resets (e.g. resetting dir="auto") BEFORE paint
      var pmObserver = new MutationObserver(function () {
        if (!composerMutating) scheduleMicro();
      });
      pmObserver.observe(editor, {
        childList: true,
        subtree: true,
        characterData: true,
        attributes: true,
        attributeFilter: ["dir"]
      });
      composerObservers.set(editor, pmObserver);
    }

    processComposer(editor);
  }

  function scanRoot(root) {
    if (!root || root.nodeType !== 1) return;

    if (root.matches && root.matches(CONTAINER_SELECTOR)) {
      observeContainer(root);
    }
    if (root.matches && root.matches('[data-cds="AskUserQuestion"], [data-testid="ask-user-answers-card"], [data-ask-user-input-banner]')) {
      processAskUserQuestion(root);
    }
    if (root.querySelectorAll) {
      var containers = root.querySelectorAll(CONTAINER_SELECTOR);
      for (var i = 0; i < containers.length; i++) {
        observeContainer(containers[i]);
      }
      var editors = root.querySelectorAll('.ProseMirror, .tiptap, .epitaxy-prompt-input [data-text-editor]:not([data-read-only]), textarea');
      for (var j = 0; j < editors.length; j++) {
        wireComposer(editors[j]);
      }
    }
    if (root.matches && root.matches('.ProseMirror, .tiptap, .epitaxy-prompt-input [data-text-editor]:not([data-read-only]), textarea')) {
      wireComposer(root);
    }
    if (root.matches && root.matches(SIDEBAR_ROOT_SELECTOR + ", " + HEADER_ROOT_SELECTOR)) {
      observeChromeRoot(root);
    }
    if (root.querySelectorAll) {
      var chromeRoots = root.querySelectorAll(SIDEBAR_ROOT_SELECTOR + ", " + HEADER_ROOT_SELECTOR);
      for (var k = 0; k < chromeRoots.length; k++) {
        observeChromeRoot(chromeRoots[k]);
      }
    }
    processSidebarTitles(root);
    processHeaderTitles(root);
  }

  function start() {
    if (!document.body) {
      document.addEventListener("DOMContentLoaded", start, { once: true });
      return;
    }

    if ("IntersectionObserver" in window) {
      intersectionObserver = new IntersectionObserver(function (entries) {
        for (var i = 0; i < entries.length; i++) {
          var entry = entries[i];
          var target = entry.target;
          var state = containerStates.get(target);
          if (!state) continue;
          if (entry.isIntersecting) {
            attachContainerMutationObserver(target, state);
            scheduleContainerProcess(target);
          } else {
            detachContainerMutationObserver(target, state);
          }
        }
      }, { root: null, rootMargin: "350px 0px", threshold: 0 });
    }

    scanRoot(document.body);

    var rootObserver = new MutationObserver(function (mutations) {
      for (var i = 0; i < mutations.length; i++) {
        var target = mutations[i].target;
        if (target && target.closest && target.closest(".ProseMirror")) continue;
        var added = mutations[i].addedNodes;
        for (var j = 0; j < added.length; j++) {
          if (added[j].nodeType === 1) {
            scanRoot(added[j]);
          }
        }
      }
      if (!rootTimer) {
        rootTimer = setTimeout(function () {
          rootTimer = null;
          scanRoot(document.body);
          activeContainers.forEach(function (c) {
            if (c.isConnected) scheduleContainerProcess(c);
            else activeContainers.delete(c);
          });
          processSidebarTitles(document.body);
          processHeaderTitles(document.body);
        }, 350);
      }
    });

    rootObserver.observe(document.body, { childList: true, subtree: true });

    window.addEventListener("popstate", function () {
      setTimeout(function () { scanRoot(document.body); }, 150);
    }, { passive: true });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start, { once: true });
  } else {
    start();
  }
})();
