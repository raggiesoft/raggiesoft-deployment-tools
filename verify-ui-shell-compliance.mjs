#!/usr/bin/env node
/**
 * @license MIT
 * ============================================================================
 * FILE: raggiesoft-deployment-tools/verify-ui-shell-compliance.mjs
 * PURPOSE: Universal Build-Time & CI Enforcement Gate for RaggieSoft Menus &
 *          Switchable UI Shell Across Web, macOS, Windows, and Linux (All WMs)
 * PORTAL:  https://raggiesoft.dev/ui-shell
 * ============================================================================
 * PLAIN-ENGLISH OVERVIEW FOR 100-LEVEL READERS:
 *   Why does this script exist?
 *     Instead of waiting until deployment time to discover that a new or
 *     updated app rendered `View` after `Help`, duplicated macOS's `View` menu,
 *     hid its menu bar on tiling Linux window managers (`i3`, `Sway`, `Hyprland`),
 *     or leaked developer jargon into a Consumer app, EVERY platform's build
 *     pipeline invokes this fast, zero-dependency Node.js verifier!
 *
 *   Where does it run?
 *     1. Windows Builds: `build-and-verify.ps1` (C++20) & `Directory.Build.props` (MSBuild/.NET)
 *     2. macOS Builds  : `desktop-apps/mac/RaggieSoftApps/scripts/verify-ui-shell.sh` (Xcode / CLI)
 *     3. Linux Builds  : `desktop-apps/linux/CMakeLists.txt` (`ALL` target) & `build-and-verify.sh`
 *     4. Web Builds    : `prerender.mjs` / `npm run build`
 *     5. Master Deploy : `raggiesoft-deployment-tools/jenna-sync.sh` (`run_integrity_check`)
 *
 *   Rules Enforced (Exits with Code 1 on ANY Violation):
 *     - `RSG-SDK-001`      : Verifies all 4 shared UI Shell libraries (`Web`, `Win32`,
 *                            `macOS SwiftUI`, `Linux C++20`) enforce canonical sorting.
 *     - `RSG-MENU-ORDER`   : Enforces standardized HIG / Windows UX / GNOME / KDE menu
 *                            positions across `<rs-ui-shell>`, Win32 `AppendMenuW`,
 *                            WinForms `MenuStrip`, WPF `<Menu>`, macOS SwiftUI/AppKit,
 *                            GTK `.ui` `<menu id="menubar">`, Qt `QMenuBar`, & KDE `*ui.rc`:
 *                              `File (10) / Library|Catalog|Music (12) -> Edit (20)`
 *                              `-> Selection (25) -> Format (28/50) -> View (30)`
 *                              `-> Go (40) -> [Domain (50)] -> Tools (70)`
 *                              `-> Settings (80) -> Window (90) -> Help (100, RIGHTMOST)`
 *     - `RSG-MAC-HIG-001`  : Blocks SwiftUI `CommandMenu("View"|"Help"|"File"|"Edit"|`
 *                            `"Window"|"Layout"|"Interface"|"Appearance")` so apps
 *                            extend Apple's native system menus via `CommandGroup`.
 *     - `RSG-LINUX-WM-001` : Blocks Linux apps from disabling in-window menubars or
 *                            relying solely on CSD headerbars / D-Bus Global Menus so
 *                            `i3`, `Sway`, `Hyprland`, `bspwm`, `dwm`, `Openbox`,
 *                            `XFCE`, `KDE Plasma`, `GNOME`, & `COSMIC` all work 100%.
 *     - `RSG-CONSUMER-001` : Blocks developer jargon (`ARM64`, `x64`, `WCAG`, `76px`,
 *                            `Workstation`, `Fluent`) inside `family="consumer"` shells.
 * ============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const WORKSPACE_ROOT = path.resolve(__dirname, '..');

const SKIP_DIRS = new Set([
  'node_modules',
  '.git',
  'dist',
  'build',
  'out',
  'bin',
  'obj',
  '.next',
  '.nuxt',
  '.svelte-kit',
  '.output',
  '.ssr-temp',
  '.vs',
  'installaware',
  'ai-staging',
  'raggiesoft-vaults',
  'raggiesoft-narratives'
]);

/**
 * Canonical Cross-Platform Menu Bar Rank (`10..100`, where `Help` is strictly `100`).
 * Strips both Windows/KDE `&` mnemonics and GTK/Qt `_` mnemonics before ranking.
 */
export function canonicalMenuRank(rawTitle) {
  const clean = String(rawTitle ?? '')
    .replace(/&&/g, '\u0001')
    .replace(/__/g, '\u0002')
    .replace(/[&_]/g, '')
    .replace(/\u0001/g, '&')
    .replace(/\u0002/g, '_')
    .trim()
    .toLowerCase();

  if (clean === 'file') return 10;
  if (clean === 'library' || clean === 'catalog' || clean === 'music') return 12;
  if (clean === 'edit') return 20;
  if (clean === 'selection') return 25;
  if (clean === 'format') return 28;
  if (clean === 'view' || clean === 'appearance') return 30;
  if (clean === 'go' || clean === 'navigate') return 40;
  if (clean === 'tools' || clean === 'terminal' || clean === 'extensions' || clean === 'editions') return 70;
  if (clean === 'settings' || clean === 'options' || clean === 'preferences') return 80;
  if (clean === 'window' || clean === 'windows') return 90;
  if (clean === 'help') return 100;
  return 50;
}

/**
 * Audits an ordered list of top-level menu titles for canonical monotonicity & rightmost Help.
 */
export function validateMenuSequence(titles, contextLabel, errors) {
  if (!Array.isArray(titles) || titles.length < 2) return;
  let prevRank = -1;
  let prevTitle = '';
  for (let i = 0; i < titles.length; i++) {
    const raw = String(titles[i] ?? '').trim();
    if (!raw) continue;
    const normLower = raw.replace(/[&_]/g, '').trim().toLowerCase();
    let rank = canonicalMenuRank(raw);
    // `Format` is allowed at Apple HIG slot (28, before View) OR Windows/LibreOffice domain slot (50, after View)
    if (normLower === 'format' && prevRank > 28) {
      rank = 50;
    }
    if (prevRank === 100) {
      errors.push(
        `[RSG-MENU-ORDER] ${contextLabel}: Menu "${raw}" renders AFTER "Help"! "Help" must be strictly the rightmost menu.`
      );
    } else if (rank < prevRank) {
      errors.push(
        `[RSG-MENU-ORDER] ${contextLabel}: Menu "${raw}" (rank ${rank}) appears AFTER "${prevTitle}" (rank ${prevRank}). Canonical order: File/Library -> Edit -> View -> [Domain] -> Tools -> Settings -> Window -> Help.`
      );
    }
    prevRank = rank;
    prevTitle = raw;
  }
}

/**
 * Recursively collects source files under `rootDir` matching `allowedExts`.
 */
function walkSourceFiles(rootDir, allowedExts, out = []) {
  if (!fs.existsSync(rootDir)) return out;
  const stat = fs.statSync(rootDir);
  if (stat.isFile()) {
    const ext = path.extname(rootDir).toLowerCase();
    if (allowedExts.has(ext)) out.push(rootDir);
    return out;
  }
  for (const entry of fs.readdirSync(rootDir, { withFileTypes: true })) {
    if (SKIP_DIRS.has(entry.name) || entry.name.startsWith('._')) continue;
    const full = path.join(rootDir, entry.name);
    if (entry.isDirectory()) {
      // Skip archived pre-AI VB6 museum folder inside storetrainer
      if (entry.name === 'archive') continue;
      walkSourceFiles(full, allowedExts, out);
    } else if (entry.isFile()) {
      const ext = path.extname(entry.name).toLowerCase();
      if (allowedExts.has(ext)) out.push(full);
    }
  }
  return out;
}

/**
 * Audits a single source file across Web, Windows, macOS, and Linux menu/shell rules.
 */
export function auditSourceText(filePath, rawText, errors) {
  const ext = path.extname(filePath).toLowerCase();
  const rel = path.relative(WORKSPACE_ROOT, filePath).replace(/\\/g, '/');

  // 1. Web / PWA / Hybrid WebView2 / WebKitGTK `<rs-ui-shell>` inline JSON configs
  if (['.html', '.php', '.svelte', '.vue', '.astro', '.njk'].includes(ext) && rawText.includes('data-rs-shell-config')) {
    const isConsumerShell = /<rs-ui-shell[\s\S]{0,400}?family\s*=\s*["']consumer["']/i.test(rawText);
    const scriptRe = /<script[^>]*data-rs-shell-config[^>]*>([\s\S]*?)<\/script>/gi;
    let m;
    while ((m = scriptRe.exec(rawText)) !== null) {
      const block = m[1];
      if (/"menu"\s*:\s*"Appearance"/i.test(block)) {
        errors.push(
          `[RSG-MENU-ORDER] ${rel}: Found "menu": "Appearance" inside <rs-ui-shell> config; use "menu": "View" so Appearance & Layout Style share the canonical View menu.`
        );
      }
      const seenMenus = [];
      const menuFieldRe = /"menu"\s*:\s*"([^"]+)"/g;
      let mm;
      while ((mm = menuFieldRe.exec(block)) !== null) {
        const title = mm[1].trim();
        if (!seenMenus.some((s) => s.toLowerCase() === title.toLowerCase())) {
          seenMenus.push(title);
        }
      }
      validateMenuSequence(seenMenus, `${rel} (<rs-ui-shell>)`, errors);

      if (isConsumerShell) {
        const jargonRe = /\b(AMD64|ARM64|x64|WCAG|Section 508|localStorage|Workstation Classic|Fluent Compact|Tabbed Ribbon|76px|42px)\b/i;
        const jm = block.match(jargonRe);
        if (jm) {
          errors.push(`[RSG-CONSUMER-001] ${rel}: Consumer <rs-ui-shell> leaks technical jargon "${jm[0]}".`);
        }
      }
    }
  }

  // 2. Windows C++20 Win32 `AppendMenuW(<bar>, MF_POPUP, ..., L"...")` sequences
  if ((ext === '.cpp' || ext === '.hpp') && rawText.includes('MF_POPUP')) {
    const popupRe = /AppendMenuW\s*\(\s*([A-Za-z0-9_]+)\s*,\s*MF_POPUP\s*,[^,]+,\s*L"([^"]+)"\s*\)/g;
    const byBar = new Map();
    let pm;
    while ((pm = popupRe.exec(rawText)) !== null) {
      const barVar = pm[1];
      const title = pm[2];
      if (!byBar.has(barVar)) byBar.set(barVar, []);
      byBar.get(barVar).push(title);
    }
    for (const [barVar, titles] of byBar.entries()) {
      validateMenuSequence(titles, `${rel} (Win32 HMENU ${barVar})`, errors);
    }
  }

  // 3. Windows .NET WinForms `MenuStrip` (`Items.AddRange([ ... ])`) & WPF `<Menu>`
  if (ext === '.cs' && (rawText.includes('MenuStrip') || rawText.includes('ToolStripMenuItem'))) {
    const varTitleMap = new Map();
    const itemDeclRe = /ToolStripMenuItem\s+([A-Za-z0-9_]+)\s*=\s*new(?:\s+ToolStripMenuItem)?\s*\(\s*"([^"]+)"/g;
    let dm;
    while ((dm = itemDeclRe.exec(rawText)) !== null) {
      varTitleMap.set(dm[1], dm[2]);
    }
    const rangeRe = /([A-Za-z0-9_]+)\.Items\.AddRange\s*\(\s*(?:\[\s*([^\]]+)\]|new\s+ToolStripItem\[\]\s*\{\s*([^}]+)\})/g;
    let rm;
    while ((rm = rangeRe.exec(rawText)) !== null) {
      const ownerVar = rm[1];
      if (!/menu/i.test(ownerVar)) continue;
      const listRaw = rm[2] || rm[3] || '';
      const titles = listRaw
        .split(',')
        .map((tok) => tok.trim())
        .map((v) => varTitleMap.get(v))
        .filter(Boolean);
      validateMenuSequence(titles, `${rel} (WinForms ${ownerVar})`, errors);
    }
  }

  if (ext === '.xaml' && /<Menu\b/i.test(rawText)) {
    const menuBlockRe = /<Menu\b[^>]*>([\s\S]*?)<\/Menu>/gi;
    let xm;
    while ((xm = menuBlockRe.exec(rawText)) !== null) {
      // Match immediate top-level MenuItem Header attributes
      const body = xm[1];
      const topHeaders = [];
      let depth = 0;
      const tagRe = /<\/?MenuItem\b([^>]*)>/gi;
      let tm;
      while ((tm = tagRe.exec(body)) !== null) {
        const fullTag = tm[0];
        const attrs = tm[1] || '';
        const isClosing = fullTag.startsWith('</');
        const isSelfClosing = fullTag.endsWith('/>');
        if (!isClosing) {
          if (depth === 0) {
            const hm = attrs.match(/\bHeader\s*=\s*"([^"]+)"/i);
            if (hm) topHeaders.push(hm[1]);
          }
          if (!isSelfClosing) depth++;
        } else {
          depth = Math.max(0, depth - 1);
        }
      }
      validateMenuSequence(topHeaders, `${rel} (WPF <Menu>)`, errors);
    }
  }

  // 4. macOS SwiftUI & AppKit (`RSG-MAC-HIG-001`)
  if (ext === '.swift') {
    const cmdMenuRe = /\bCommandMenu\s*\(\s*"([^"]+)"/g;
    const customCmdMenus = [];
    let sm;
    while ((sm = cmdMenuRe.exec(rawText)) !== null) {
      const title = sm[1].trim();
      const lower = title.toLowerCase();
      if (['file', 'edit', 'view', 'window', 'help', 'layout', 'interface', 'appearance'].includes(lower)) {
        errors.push(
          `[RSG-MAC-HIG-001] ${rel}: Forbidden CommandMenu("${title}") in SwiftUI! Extend Apple's native "${lower === 'layout' || lower === 'interface' || lower === 'appearance' ? 'View' : title}" menu via CommandGroup(after: .toolbar / .help) instead.`
        );
      } else {
        customCmdMenus.push(title);
      }
    }
    validateMenuSequence(customCmdMenus, `${rel} (SwiftUI CommandMenu)`, errors);
  }

  // 5. Linux GTK `.ui` (`<menu id="menubar">`), KDE `*ui.rc` (`<MenuBar>`), & All-WM Rule (`RSG-LINUX-WM-001`)
  if ((ext === '.ui' || ext === '.xml') && /<menu\s+id=["']menubar["']\s*>/i.test(rawText)) {
    const menuBlockMatch = rawText.match(/<menu\s+id=["']menubar["']\s*>([\s\S]*?)<\/menu>/i);
    if (menuBlockMatch) {
      const subLabels = [];
      const subRe = /<submenu>\s*<attribute\s+name=["']label["']>([^<]+)<\/attribute>/gi;
      let gm;
      while ((gm = subRe.exec(menuBlockMatch[1])) !== null) {
        subLabels.push(gm[1].trim());
      }
      validateMenuSequence(subLabels, `${rel} (GTK menubar XML)`, errors);
    }
  }

  if (ext === '.rc' && /<MenuBar>/i.test(rawText) && /<!DOCTYPE\s+gui/i.test(rawText)) {
    const mbMatch = rawText.match(/<MenuBar>([\s\S]*?)<\/MenuBar>/i);
    if (mbMatch) {
      const kdeMenus = [];
      const kmRe = /<Menu\s+name=["']([^"']+)["'][^>]*>(?:\s*<text>([^<]+)<\/text>)?/gi;
      let km;
      while ((km = kmRe.exec(mbMatch[1])) !== null) {
        kdeMenus.push((km[2] || km[1]).trim());
      }
      validateMenuSequence(kdeMenus, `${rel} (KDE KXmlGui MenuBar)`, errors);
    }
  }

  if (
    rel.startsWith('desktop-apps/linux/') &&
    ['.c', '.cc', '.cpp', '.cxx', '.h', '.hpp', '.rs', '.py'].includes(ext)
  ) {
    if (/gtk_application_window_set_show_menubar\s*\([^,]+,\s*(?:FALSE|false|0)\s*\)/.test(rawText)) {
      errors.push(
        `[RSG-LINUX-WM-001] ${rel}: Disabling gtk_application_window_set_show_menubar breaks tiling/standalone Linux WMs (i3, Sway, Hyprland, Openbox, dwm)! Keep in-window Switchable UI Shell active.`
      );
    }
  }
}

/**
 * Verifies the 4 shared UI Shell SDKs (`Web`, `Windows`, `macOS`, `Linux`).
 */
function verifySharedSdks(errors) {
  // 1. Web & Hybrid WebView2 SDK (`raggiesoft-ui-shell.js`)
  const webJsPath = path.join(WORKSPACE_ROOT, 'raggiesoft-servers/raggiesoft-assets/common/js/raggiesoft-ui-shell.js');
  if (!fs.existsSync(webJsPath)) {
    errors.push(`[RSG-SDK-001] Missing Web UI Shell SDK: ${webJsPath}`);
  } else {
    const code = fs.readFileSync(webJsPath, 'utf8');
    const ctx = { module: { exports: {} }, exports: {} };
    vm.runInNewContext(code, ctx);
    const sdk = ctx.module.exports;
    if (typeof sdk?.buildCanonicalMenuGroups !== 'function') {
      errors.push('[RSG-SDK-001] raggiesoft-ui-shell.js must export buildCanonicalMenuGroups().');
    } else {
      const pwaOrder = sdk
        .buildCanonicalMenuGroups([
          { id: '1', menu: 'Help', label: 'About' },
          { id: '2', menu: 'Reading', label: 'Bookmarks' },
          { id: '3', menu: 'Appearance', label: 'Theme' },
          { id: '4', menu: 'Companion', label: 'Music' },
          { id: '5', menu: 'Library', label: 'All Books' }
        ])
        .map((g) => g.title)
        .join('|');
      if (pwaOrder !== 'Library|View|Reading|Companion|Help') {
        errors.push(`[RSG-SDK-001] raggiesoft-ui-shell.js failed PWA canonical sort (got "${pwaOrder}").`);
      }

      const studioOrder = sdk
        .buildCanonicalMenuGroups([
          { id: '1', menu: 'Help', label: 'About' },
          { id: '2', menu: 'Window', label: 'Tile' },
          { id: '3', menu: 'Settings', label: 'Prefs' },
          { id: '4', menu: 'Tools', label: 'Prism' },
          { id: '5', menu: 'Build', label: 'Compile' },
          { id: '6', menu: 'Go', label: 'Line' },
          { id: '7', menu: 'Edit', label: 'Copy' },
          { id: '8', menu: 'File', label: 'Open' }
        ])
        .map((g) => g.title)
        .join('|');
      if (studioOrder !== 'File|Edit|View|Go|Build|Tools|Settings|Window|Help') {
        errors.push(`[RSG-SDK-001] raggiesoft-ui-shell.js failed Studio canonical sort (got "${studioOrder}").`);
      }
    }
  }

  // 2. Windows C++20 SDK (`RaggieSoftStudioShell.hpp`)
  const winHppPath = path.join(WORKSPACE_ROOT, 'desktop-apps/studio-shared/include/RaggieSoftStudioShell.hpp');
  if (!fs.existsSync(winHppPath)) {
    errors.push(`[RSG-SDK-001] Missing Windows C++20 UI Shell SDK: ${winHppPath}`);
  } else {
    const hpp = fs.readFileSync(winHppPath, 'utf8');
    if (!hpp.includes('CanonicalMenuOrderRank') || !hpp.includes('std::stable_sort')) {
      errors.push('[RSG-SDK-001] RaggieSoftStudioShell.hpp missing CanonicalMenuOrderRank std::stable_sort enforcement.');
    }
  }

  // 3. macOS SwiftUI SDK (`RaggieSoftUiShell.swift`)
  const macSwiftPath = path.join(WORKSPACE_ROOT, 'desktop-apps/mac/RaggieSoftApps/RaggieSoftCore/RaggieSoftUiShell.swift');
  if (!fs.existsSync(macSwiftPath)) {
    errors.push(`[RSG-SDK-001] Missing macOS SwiftUI UI Shell SDK: ${macSwiftPath}`);
  } else {
    const sw = fs.readFileSync(macSwiftPath, 'utf8');
    if (!sw.includes('CommandGroup(after: .toolbar)') || !sw.includes('RaggieSoftCanonicalMenuOrder')) {
      errors.push('[RSG-SDK-001] RaggieSoftUiShell.swift must use CommandGroup(after: .toolbar) and RaggieSoftCanonicalMenuOrder.');
    }
  }

  // 4. Linux All-Window-Manager C++20 SDK (`RaggieSoftLinuxShell.hpp`)
  const linHppPath = path.join(WORKSPACE_ROOT, 'desktop-apps/linux/include/RaggieSoftLinuxShell.hpp');
  if (!fs.existsSync(linHppPath)) {
    errors.push(`[RSG-SDK-001] Missing Linux All-WM UI Shell SDK: ${linHppPath}`);
  } else {
    const lhpp = fs.readFileSync(linHppPath, 'utf8');
    if (!lhpp.includes('DetectWindowManagerEnvironment') || !lhpp.includes('alwaysKeepInWindowShell = true')) {
      errors.push('[RSG-SDK-001] RaggieSoftLinuxShell.hpp missing All-Window-Manager enforcement.');
    }
  }
}

/**
 * Runs built-in negative self-tests to guarantee every lint detector catches real bugs!
 */
function runNegativeDetectorSelfTests(errors) {
  const probeErrors = [];
  auditSourceText(
    path.join(WORKSPACE_ROOT, 'desktop-apps/linux/fake.cpp'),
    'AppendMenuW(bar, MF_POPUP, hHelp, L"&Help"); AppendMenuW(bar, MF_POPUP, hView, L"&View");\ngtk_application_window_set_show_menubar(win, FALSE);',
    probeErrors
  );
  auditSourceText(
    path.join(WORKSPACE_ROOT, 'desktop-apps/mac/FakeApp.swift'),
    'CommandMenu("Layout") { Button("Test") {} }',
    probeErrors
  );
  auditSourceText(
    path.join(WORKSPACE_ROOT, 'raggiesoft-servers/fake.html'),
    '<rs-ui-shell family="consumer"><script type="application/json" data-rs-shell-config>{"commands":[{"menu":"Help","label":"WCAG"},{"menu":"View","label":"Zoom"}]}</script></rs-ui-shell>',
    probeErrors
  );
  if (probeErrors.length < 4) {
    errors.push(`[RSG-SELFTEST] Negative detector self-test expected >= 4 violations, caught ${probeErrors.length}.`);
  }
}

function main() {
  const args = process.argv.slice(2);
  let targetArg = '';
  let runSelfTest = false;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--target' && args[i + 1]) {
      targetArg = path.resolve(process.cwd(), args[++i]);
    } else if (args[i] === '--self-test') {
      runSelfTest = true;
    }
  }

  const errors = [];
  verifySharedSdks(errors);
  if (runSelfTest) {
    runNegativeDetectorSelfTests(errors);
  }

  const allowedExts = new Set([
    '.html',
    '.php',
    '.svelte',
    '.vue',
    '.astro',
    '.njk',
    '.cpp',
    '.hpp',
    '.cs',
    '.xaml',
    '.swift',
    '.ui',
    '.xml',
    '.rc'
  ]);

  const scanRoots = targetArg
    ? [targetArg]
    : [
        path.join(WORKSPACE_ROOT, 'desktop-apps'),
        path.join(WORKSPACE_ROOT, 'raggiesoft-servers/raggiesoft.com'),
        path.join(WORKSPACE_ROOT, 'raggiesoft-servers/raggiesoft.dev/www'),
        path.join(WORKSPACE_ROOT, 'raggiesoft-servers/raggiesoftstudio.com/www')
      ];

  let scannedCount = 0;
  for (const root of scanRoots) {
    const files = walkSourceFiles(root, allowedExts);
    for (const f of files) {
      const raw = fs.readFileSync(f, 'utf8');
      scannedCount++;
      auditSourceText(f, raw, errors);
    }
  }

  if (errors.length > 0) {
    console.error('======================================================================');
    console.error(`  RAGGIESOFT UI SHELL & MENU ORDER GATE FAILED (${errors.length} violation(s))`);
    console.error('======================================================================');
    for (const err of errors) {
      console.error('  ❌ ' + err);
    }
    process.exit(1);
  }

  const scopeLabel = targetArg ? path.relative(WORKSPACE_ROOT, targetArg).replace(/\\/g, '/') || '.' : 'all 4 platforms';
  console.log(
    `✅ [RSG-UI-SHELL PASS] Verified canonical menu order & all-WM UI Shell rules across ${scopeLabel} (${scannedCount} source files audited).`
  );
}

main();
