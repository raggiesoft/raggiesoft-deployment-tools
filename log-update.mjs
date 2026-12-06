#!/usr/bin/env node
/**
 * @license MIT
 * ============================================================================
 * READ-ALONG TEACHING OVERVIEW: raggiesoft-deployment-tools/log-update.mjs
 * ============================================================================
 * WHAT THIS FILE IS:
 *   The cross-platform ("macOS + Linux + Windows 11 Pro") CLI helper for
 *   stamping a new chronological release dispatch onto
 *   `https://updates.raggiesoft.com` (Hallie Sutton & Jonah Holbrook's
 *   Cloudbrook Hollow Dispatch Desk in Vaeloria).
 *
 * MANDATORY HALLIE & JONAH DISPATCH VOICE RULE:
 *   Every Dispatch body MUST be written in the warm, affectionate first-person
 *   voice of maternal cousins Hallie Sutton (born Oct 14, 2002 @ 6:18 AM) and
 *   Jonah Holbrook (born Oct 14, 2002 @ 2:52 PM)—the Creators & Keepers of
 *   Vaeloria writing side by side from their small one-bedroom flat in the
 *   village of Cloudbrook Hollow, Vaeloria!
 *     - Open with a brief, warm lived-in cousin moment at their Cloudbrook Hollow
 *       oak desk (steaming mugs of stovetop hot chocolate, twin-moon dusk or
 *       sunlit orchard breeze, Jonah checking the chronometer, or Hallie pulling
 *       8-hour-and-34-minute older-cousin rank).
 *     - NEVER mention coffee, espresso, or lattes (they ONLY drink hot chocolate!).
 *     - NEVER dump sterile corporate patch notes or banned developer jargon!
 *
 * WHY IT SUPPORTS BOTH CLI FLAGS AND `ai-staging/jenna-update-note.json`:
 *   1. Just like `jenna-sync.sh` reads `ai-staging/jenna-commit-msg.txt` so AI
 *      agents can invoke a static, quote-free command without triggering shell
 *      quoting issues across zsh and PowerShell, any AI session on macOS or
 *      Windows can write `ai-staging/jenna-update-note.json`:
 *        {
 *          "title": "Winter Playlist & Reader Chapter Polish",
 *          "summary": "Added seasonal tracks in The Listening Room...",
 *          "areas": ["Music & Engine Room", "Books & Crossroads"],
 *          "images": [
 *            {
 *              "url": "https://assets.raggiesoft.com/raggiesoft-books/images/library-hero/samantha.jpg",
 *              "alt": "Accessible description of the artwork or screenshot...",
 *              "caption": "Optional caption shown beneath the dispatch plate."
 *            }
 *          ],
 *          "links": [{ "label": "Open The Listening Room", "url": "https://music.raggiesoft.com" }],
 *          "body": "Jonah just poured two fresh mugs of stovetop hot chocolate at our oak desk here in Cloudbrook Hollow, and Hallie..."
 *        }
 *      and then run the 100% static command:
 *        `node raggiesoft-deployment-tools/log-update.mjs`
 *   2. Or from any terminal, pass flags directly:
 *        `node raggiesoft-deployment-tools/log-update.mjs --title "..." --summary "..." --areas "Websites" --body "..."`
 *
 * HOW IT PREVENTS CROSS-SESSION MERGE CONFLICTS:
 *   Instead of editing one shared JSON/Markdown file, `log-update.mjs` stamps
 *   the exact current `America/New_York` Eastern Time (`YYYY-MM-DDTHH:MM:SS-05:00`
 *   or `-04:00` during EDT) and writes a brand-new standalone Markdown file inside
 *   `raggiesoft-servers/raggiesoft.com/subdomains/updates/entries/YYYY/MM/`,
 *   then immediately runs `subdomains/updates/scripts/build.mjs` to validate
 *   consumer-friendly prose and rebuild `dist/`!
 * ============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const workspaceRoot = path.resolve(__dirname, '..');
const updatesRoot = path.join(workspaceRoot, 'raggiesoft-servers/raggiesoft.com/subdomains/updates');
const entriesRoot = path.join(updatesRoot, 'entries');
const buildScriptPath = path.join(updatesRoot, 'scripts/build.mjs');
const defaultInboxPath = path.join(workspaceRoot, 'ai-staging/jenna-update-note.json');

/**
 * Computes the current `America/New_York` ISO-8601 timestamp (`2026-12-03T09:38:12-05:00`),
 * calendar `year` (`2026`), `month` (`12`), and filesystem-safe prefix (`2026-12-03T09-38-12-0500`).
 */
function getEasternNowStamp(customIso) {
  const now = customIso ? new Date(customIso) : new Date();
  if (Number.isNaN(now.getTime())) {
    throw new Error(`Invalid custom timestamp: ${customIso}`);
  }

  const fmt = new Intl.DateTimeFormat('en-US', {
    timeZone: 'America/New_York',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
    timeZoneName: 'longOffset'
  });

  const parts = Object.fromEntries(fmt.formatToParts(now).map((p) => [p.type, p.value]));
  // `GMT-05:00` -> `-05:00`; `GMT` -> `+00:00`
  const rawTz = parts.timeZoneName || 'GMT-05:00';
  const offset = rawTz.replace(/^GMT/, '') || '-05:00';
  const isoTimestamp = `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}:${parts.second}${offset}`;
  const fileStamp = `${parts.year}-${parts.month}-${parts.day}T${parts.hour}-${parts.minute}-${parts.second}${offset.replace(':', '')}`;

  return {
    year: parts.year,
    month: parts.month,
    isoTimestamp,
    fileStamp
  };
}

/**
 * Converts a human headline into a clean lowercase URL slug (`max 56` chars).
 */
function slugify(title) {
  return String(title ?? '')
    .toLowerCase()
    .replace(/['’]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 56)
    .replace(/-+$/g, '');
}

/**
 * Escapes double quotes inside YAML scalar strings.
 */
function yamlQuote(str) {
  return `"${String(str ?? '').replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`;
}

/**
 * Normalizes a raw image entry from CLI flags or JSON (`string` or `{ url, src, alt, caption, href }`).
 */
function normalizeImageInput(raw, fallbackAlt = '') {
  if (!raw) return null;
  if (typeof raw === 'string') {
    const trimmed = raw.trim();
    if (!trimmed) return null;
    return { url: trimmed, alt: fallbackAlt, caption: '', href: '' };
  }
  if (typeof raw === 'object') {
    const url = String(raw.url || raw.src || '').trim();
    if (!url) return null;
    return {
      url,
      alt: String(raw.alt || raw.imageAlt || raw.image_alt || fallbackAlt || '').trim(),
      caption: String(raw.caption || raw.imageCaption || raw.image_caption || '').trim(),
      href: String(raw.href || raw.link || '').trim()
    };
  }
  return null;
}

/**
 * Parses CLI flags (`--title`, `--summary`, `--areas`, `--body`, `--slug`,
 * `--byline`, `--timestamp`, `--link "Label|https://..."`,
 * `--image "https://...|Accessible alt|Optional caption"`, `--inbox <path>`).
 */
function parseArgs(argv) {
  const parsed = {
    inbox: '',
    title: '',
    summary: '',
    slug: '',
    byline: 'Hallie Sutton & Jonah Holbrook',
    timestamp: '',
    areas: [],
    links: [],
    images: [],
    body: ''
  };

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    const next = argv[i + 1];
    if (arg === '--inbox' && next) {
      parsed.inbox = next;
      i++;
    } else if (arg === '--title' && next) {
      parsed.title = next;
      i++;
    } else if (arg === '--summary' && next) {
      parsed.summary = next;
      i++;
    } else if (arg === '--slug' && next) {
      parsed.slug = next;
      i++;
    } else if (arg === '--byline' && next) {
      parsed.byline = next;
      i++;
    } else if (arg === '--timestamp' && next) {
      parsed.timestamp = next;
      i++;
    } else if (arg === '--areas' && next) {
      parsed.areas.push(
        ...next
          .split(',')
          .map((s) => s.trim())
          .filter(Boolean)
      );
      i++;
    } else if (arg === '--link' && next) {
      const sepIdx = next.indexOf('|');
      if (sepIdx > 0) {
        parsed.links.push({
          label: next.slice(0, sepIdx).trim(),
          url: next.slice(sepIdx + 1).trim()
        });
      }
      i++;
    } else if (arg === '--image' && next) {
      const parts = next.split('|').map((s) => s.trim());
      if (parts[0]) {
        parsed.images.push({
          url: parts[0],
          alt: parts[1] || '',
          caption: parts[2] || '',
          href: parts[3] || ''
        });
      }
      i++;
    } else if (arg === '--body' && next) {
      parsed.body = next;
      i++;
    } else if (arg === '--help' || arg === '-h') {
      console.log(`Usage:
  1. Via one-shot JSON inbox (recommended for AI sessions on macOS & Windows):
     Write ai-staging/jenna-update-note.json (include "images": [{ "url", "alt", "caption" }] whenever artwork or screenshots exist!) and run:
       node raggiesoft-deployment-tools/log-update.mjs

  2. Via CLI flags:
     node raggiesoft-deployment-tools/log-update.mjs \\
       --title "Headline" \\
       --summary "One-sentence summary" \\
       --areas "Websites,Books & Crossroads" \\
       --image "https://assets.raggiesoft.com/...|Accessible alt text|Optional caption" \\
       --link "Open Page|https://raggiesoft.com" \\
       --body "Warm first-person Hallie & Jonah dispatch from Cloudbrook Hollow in Vaeloria (hot chocolate only, never dry patch notes)..."`);
      process.exit(0);
    }
  }

  return parsed;
}

function main() {
  const cli = parseArgs(process.argv.slice(2));
  let payload = { ...cli };
  let consumedInboxFile = '';

  const candidateInbox = cli.inbox ? path.resolve(cli.inbox) : defaultInboxPath;
  if (!payload.title && fs.existsSync(candidateInbox)) {
    const jsonRaw = JSON.parse(fs.readFileSync(candidateInbox, 'utf8'));
    const rawImages = Array.isArray(jsonRaw.images) ? [...jsonRaw.images] : [];
    if (jsonRaw.image) {
      rawImages.unshift(
        typeof jsonRaw.image === 'string'
          ? {
              url: jsonRaw.image,
              alt: jsonRaw.imageAlt || jsonRaw.image_alt || '',
              caption: jsonRaw.imageCaption || jsonRaw.image_caption || '',
              href: jsonRaw.imageHref || jsonRaw.image_href || ''
            }
          : jsonRaw.image
      );
    }
    payload = {
      title: jsonRaw.title || '',
      summary: jsonRaw.summary || '',
      slug: jsonRaw.slug || '',
      byline: jsonRaw.byline || 'Hallie Sutton & Jonah Holbrook',
      timestamp: jsonRaw.timestamp || '',
      areas: Array.isArray(jsonRaw.areas) ? jsonRaw.areas : ['Websites'],
      links: Array.isArray(jsonRaw.links) ? jsonRaw.links : [],
      images: rawImages,
      body: Array.isArray(jsonRaw.body) ? jsonRaw.body.join('\n\n') : String(jsonRaw.body || '')
    };
    consumedInboxFile = candidateInbox;
  }

  if (!payload.title || !payload.body) {
    console.error(
      '❌ [log-update] Missing required update title or body. Provide ai-staging/jenna-update-note.json or pass --title and --body.'
    );
    process.exit(1);
  }

  const stamp = getEasternNowStamp(payload.timestamp);
  const baseSlug = payload.slug ? slugify(payload.slug) : slugify(payload.title);
  if (!baseSlug) {
    console.error('❌ [log-update] Could not derive a valid URL slug from title.');
    process.exit(1);
  }

  // Ensure slug uniqueness even if two updates in different months share a similar title.
  let finalSlug = baseSlug;
  const existingDistEntry = path.join(updatesRoot, 'dist/entry', finalSlug);
  if (fs.existsSync(existingDistEntry)) {
    finalSlug = `${baseSlug}-${stamp.year}${stamp.month}`;
  }

  const summary = payload.summary || payload.title;
  const areas = payload.areas.length > 0 ? payload.areas : ['Websites'];
  const areasYaml = areas.map((a) => `  - ${yamlQuote(a)}`).join('\n');
  const linksYaml =
    payload.links.length > 0
      ? `links:\n${payload.links
          .map((l) => `  - label: ${yamlQuote(l.label)}\n    url: ${yamlQuote(l.url)}`)
          .join('\n')}\n`
      : '';

  const normalizedImages = (Array.isArray(payload.images) ? payload.images : [])
    .map((img) => normalizeImageInput(img, payload.title))
    .filter(Boolean);

  const imagesYaml =
    normalizedImages.length > 0
      ? `images:\n${normalizedImages
          .map((img) => {
            const lines = [`  - url: ${yamlQuote(img.url)}`];
            if (img.alt) lines.push(`    alt: ${yamlQuote(img.alt)}`);
            if (img.caption) lines.push(`    caption: ${yamlQuote(img.caption)}`);
            if (img.href) lines.push(`    href: ${yamlQuote(img.href)}`);
            return lines.join('\n');
          })
          .join('\n')}\n`
      : '';

  const mdContent = `---
timestamp: ${yamlQuote(stamp.isoTimestamp)}
slug: ${yamlQuote(finalSlug)}
title: ${yamlQuote(payload.title)}
summary: ${yamlQuote(summary)}
areas:
${areasYaml}
byline: ${yamlQuote(payload.byline || 'Hallie Sutton & Jonah Holbrook')}
${imagesYaml}${linksYaml}---
${payload.body.trim()}
`;

  const targetDir = path.join(entriesRoot, stamp.year, stamp.month);
  fs.mkdirSync(targetDir, { recursive: true });
  const targetFile = path.join(targetDir, `${stamp.fileStamp}-${finalSlug}.md`);
  fs.writeFileSync(targetFile, mdContent, 'utf8');

  // Run `subdomains/updates/scripts/build.mjs` immediately to verify consumer prose & compile `dist/`!
  const buildRes = spawnSync(process.execPath, [buildScriptPath], { stdio: 'inherit' });
  if (buildRes.status !== 0) {
    // Roll back invalid entry file if the consumer-jargon or sparkle linter caught a violation!
    fs.rmSync(targetFile, { force: true });
    console.error('❌ [log-update] Rolled back entry because build/lint check failed. Fix prose and retry.');
    process.exit(buildRes.status || 1);
  }

  if (consumedInboxFile && fs.existsSync(consumedInboxFile)) {
    fs.rmSync(consumedInboxFile, { force: true });
  }

  console.log(`📬 [Cloudbrook Hollow Dispatch Desk] Logged: ${path.relative(workspaceRoot, targetFile)}`);
}

main();
