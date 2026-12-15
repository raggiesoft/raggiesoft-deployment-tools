#!/usr/bin/env python3
"""
================================================================================
ARCHITECTURAL BLOCK COMMENT: stamp-band-logo.py
================================================================================
PLAIN-ENGLISH OVERVIEW (100-LEVEL INTRO):
    Every album cover (`album-art.jpg`) and album social preview banner
    (`social-preview.jpg`) across **Engine Room Records** exists in TWO paired
    editions inside each album folder (`artists/<artist>/<album>/`):

      1. **Unstamped Clean / DSP Masters (`album-art-clean.jpg` & `social-preview-clean.jpg`)**:
         100% free of corner brand medallions, URLs, or copyright lines so
         Harper (`harper/03-album-processor.sh`) can upscale `album-art-clean.jpg`
         into `streaming-services/album-art/album-art.jpg` (`3000x3000`) in strict
         compliance with **Apple Music** and **DistroKid** cover-art rules (exact
         Artist Name + Album Title only).
      2. **Stamped First-Party Masters (`album-art.jpg` & `social-preview.jpg`)**:
         Carries the artist's circular/emblematic transparent `512x512` `RGBA`
         `band-logo.png` medallion in the bottom-right corner—matching the
         canonical sizing established on 1987's *Electric Color*:
           - **Square / Portrait Sleeves (`w <= h * 1.15`, e.g. `1024x1024`)**:
             Scales `band-logo.png` (`512x512` with `~87%` inner emblem span) to
             **`12.5%` (`1/8th`) of image height** (`128x128 px` on `1024x1024`,
             `256x256 px` on `2048x2048`) and places it flush at
             `(W - box_size, H - box_size)`, reproducing *Electric Color*'s
             `album-art.jpg` down to 2 pixels!
           - **Widescreen Social Banners (`w > h * 1.15`, e.g. `1200x630`)**:
             Scales `band-logo.png` to **`13.8%` of image height** (`87x87 px`
             on `1200x630`, `149x149 px` on `1920x1080`) placed flush at
             `(W - box_size, H - box_size)`, reproducing *Electric Color*'s
             `social-preview.jpg` down to 1 pixel!

    **PERMANENT CANON EXEMPTION (`the-stardust-engine/1992-friction`)**:
    1992's shelved *Friction* cover (Cassidy O'Connell's atmospheric shuttle
    re-entry drawing) is **NEVER** stamped. Both `album-art-clean.jpg` and
    `album-art.jpg` remain 100% unstamped by design.

    **STORY CINEMA PLATES STAY CLEAN ON DISK**:
    Story Cinema `16:9` / `4:3` slideshow plates are never stamped on disk
    because The Listening Room (`ListeningStageModal.svelte`) renders each
    artist's transparent `band-logo.png` dynamically as a YouTube-style sliding
    bottom-right watermark bug that glides above visible player controls and
    slides into the true bottom-right corner when controls auto-hide.

    **PURE-PILLOW `512x512` `RGBA` LOGO CUTOUT MODE (`--extract-rgba-logos`)**:
    Converts solid dark-background `RGB` `band-logo.png` squares (`crimson-node`,
    `fractured-prisms`, `mana-canvas`, `the-arctic-symphony-project`,
    `the-paper-wall`) into normalized `512x512` transparent `RGBA` medallions
    with the exact same `444 px` (`~86.7%`) inner emblem span as
    `the-stardust-engine/band-logo.png` and `firelight/band-logo.png` (`0` AI
    tokens!).

USAGE EXAMPLES:
    # 1. Render a non-destructive 1-album approval preview into a scratch/artifact folder:
    ./raggiesoft-deployment-tools/stamp-band-logo.py \
        --artist the-stardust-engine \
        --album 2015-reignition \
        --preview-dir /tmp/stamp-preview

    # 2. Preserve *-clean.jpg and stamp album-art.jpg + social-preview.jpg for one album:
    ./raggiesoft-deployment-tools/stamp-band-logo.py \
        --artist the-stardust-engine \
        --album 2015-reignition

    # 3. Batch-stamp all ready albums across one artist (skips 1992-friction & AI-regen queue):
    ./raggiesoft-deployment-tools/stamp-band-logo.py \
        --artist the-stardust-engine \
        --all-albums

    # 4. Batch-stamp all ready albums across ALL Engine Room Records artists:
    ./raggiesoft-deployment-tools/stamp-band-logo.py --all-artists

    # 5. Convert dark-background RGB band-logo.png files to transparent 512x512 RGBA:
    ./raggiesoft-deployment-tools/stamp-band-logo.py --extract-rgba-logos
================================================================================
"""

import argparse
from collections import deque
import glob
import math
import os
import shutil
import sys
from typing import Dict, List, Optional, Set, Tuple
from PIL import Image, ImageDraw, ImageFilter


# Resolve workspace paths relative to `raggiesoft-deployment-tools/stamp-band-logo.py`
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
WORKSPACE_ROOT = os.path.dirname(SCRIPT_DIR)
ARTISTS_DIR = os.path.join(
    WORKSPACE_ROOT,
    "raggiesoft-servers",
    "raggiesoft-assets",
    "engine-room-records",
    "artists",
)

# ------------------------------------------------------------------------------
# 1. Permanent Canon Exemptions (NEVER stamped!)
# ------------------------------------------------------------------------------
# `1992-friction` is Cassidy O'Connell's raw shuttle atmospheric re-entry drawing
# from the 1992 Friction disaster and must NEVER carry a corporate/band stamp.
EXEMPT_ALBUMS: Set[Tuple[str, str]] = {
    ("the-stardust-engine", "1992-friction"),
}

# ------------------------------------------------------------------------------
# 2. Metered AI Clean-Pass Guard Sets (Skip auto-copying to *-clean.jpg!)
# ------------------------------------------------------------------------------
# Any `album-art.jpg` listed here currently has EITHER:
#   (a) an older/oversized baked-in logo badge (or 630x630 sub-3000px resolution),
#   (b) Apple Music rejection triggers (URLs, composer/copyright credits, label logos),
#   (c) a real-world gear brand on stage equipment (`1993-runebreaker-live`), OR
#   (d) wide bottom title typography/flourishes extending into the bottom-right
#       12.5% stamp zone (e.g., `2016-live-at-the-crucible`).
# Once a freshly regenerated clean master is saved to `album-art-clean.jpg`,
# `stamp-band-logo.py` automatically detects `album-art-clean.jpg` and stamps
# `album-art-clean.jpg` -> `album-art.jpg`!
NEEDS_AI_CLEAN_ALBUM_ART: Set[Tuple[str, str]] = {
    # Pre-stamped or 630x630 Stardust Engine covers (12):
    ("the-stardust-engine", "1987-electric-color"),
    ("the-stardust-engine", "1989-neon-hearts"),
    ("the-stardust-engine", "1995-the-warehouse-tapes"),
    ("the-stardust-engine", "1996-ad-astra-single"),
    ("the-stardust-engine", "1997-forger-nation-war-chest"),
    ("the-stardust-engine", "1997-hard-reset"),
    ("the-stardust-engine", "2001-midnight-drivers"),
    ("the-stardust-engine", "2003-mile-marker-98"),
    ("the-stardust-engine", "2003-sanctuary-zero-g"),
    ("the-stardust-engine", "2007-lost-sounds"),
    ("the-stardust-engine", "2008-our-own-frequency"),
    ("the-stardust-engine", "2011-starfield-calibration"),
    # Wide bottom title extends into bottom-right 12.5% stamp zone on Stardust (4):
    ("the-stardust-engine", "2002-live-at-the-chancellery"),
    ("the-stardust-engine", "2003-live-in-virginia-beach"),
    ("the-stardust-engine", "2016-live-at-the-crucible"),
    ("the-stardust-engine", "2016-the-forgers-call"),
    # Firelight covers with bottom URL / composer credit / label logos (6):
    ("firelight", "1987-silver-gauntlet-of-aethel"),
    ("firelight", "2017-silver-gauntlet-of-aethel"),
    ("firelight", "2017-silver-gauntlet-of-aethel-book-i"),
    ("firelight", "2017-silver-gauntlet-of-aethel-book-ii"),
    ("firelight", "2017-silver-gauntlet-of-aethel-book-iii"),
    ("firelight", "2025-silver-gauntlet-of-aethel"),
    # Non-Stardust covers with wide bottom title/flourish or stage gear logo (7):
    ("fractured-prisms", "1985-live-at-independence-stadium"),
    ("mana-canvas", "1993-runebreaker-live"),
    ("the-arctic-symphony-project", "1996-a-symphony-of-snow"),
    ("the-paper-wall", "2001-static-and-silence-book-1"),
    ("the-paper-wall", "2001-static-and-silence-book-2"),
    ("the-paper-wall", "2003-eleventh-child-book-1"),
    ("the-paper-wall", "2003-eleventh-child-book-2"),
}

# Social previews that already carry a baked-in corner logo, dirty footer text,
# or bottom-right title/artwork collision until regenerated into `social-preview-clean.jpg`:
NEEDS_AI_CLEAN_SOCIAL_PREVIEW: Set[Tuple[str, str]] = {
    ("the-stardust-engine", "1987-electric-color"),
    ("the-stardust-engine", "1989-neon-hearts"),
    ("the-stardust-engine", "1995-the-warehouse-tapes"),
    ("the-stardust-engine", "1996-ad-astra-single"),
    ("the-stardust-engine", "1997-forger-nation-war-chest"),
    ("the-stardust-engine", "1997-hard-reset"),
    ("the-stardust-engine", "1999-hard-reset-live"),
    ("the-stardust-engine", "2001-midnight-drivers"),
    ("the-stardust-engine", "2002-live-at-the-chancellery"),
    ("the-stardust-engine", "2003-live-in-virginia-beach"),
    ("the-stardust-engine", "2003-mile-marker-98"),
    ("the-stardust-engine", "2003-sanctuary-zero-g"),
    ("the-stardust-engine", "2007-lost-sounds"),
    ("the-stardust-engine", "2008-our-own-frequency"),
    ("the-stardust-engine", "2011-starfield-calibration"),
    ("the-stardust-engine", "2016-live-at-the-crucible"),
    ("the-stardust-engine", "2016-the-forgers-call"),
    ("crimson-node", "2002-crimson-node"),
    ("firelight", "1987-silver-gauntlet-of-aethel"),
    ("firelight", "2017-silver-gauntlet-of-aethel"),
    ("firelight", "2017-silver-gauntlet-of-aethel-book-i"),
    ("firelight", "2017-silver-gauntlet-of-aethel-book-ii"),
    ("firelight", "2017-silver-gauntlet-of-aethel-book-iii"),
    ("firelight", "2025-silver-gauntlet-of-aethel"),
    ("fractured-prisms", "1985-live-at-independence-stadium"),
    ("mana-canvas", "1993-runebreaker-live"),
    ("the-arctic-symphony-project", "1996-a-symphony-of-snow"),
    ("the-paper-wall", "2001-static-and-silence-book-1"),
    ("the-paper-wall", "2001-static-and-silence-book-2"),
    ("the-paper-wall", "2003-eleventh-child-book-1"),
    ("the-paper-wall", "2003-eleventh-child-book-2"),
}

# Solid-dark-background `RGB` artist logos convertible to clean `512x512` `RGBA` in pure Pillow
RGB_CUTOUT_ARTISTS: Tuple[str, ...] = (
    "crimson-node",
    "fractured-prisms",
    "mana-canvas",
    "the-arctic-symphony-project",
    "the-hoshizora-ensemble",
    "the-paper-wall",
)


def is_logo_transparent(logo_img: Image.Image) -> bool:
    """
    Return True only if `logo_img` has an alpha channel with genuinely transparent
    corner pixels (preventing an opaque black square from being stamped over cover art!).
    """
    if logo_img.mode != "RGBA":
        return False
    alpha = logo_img.getchannel("A")
    w, h = logo_img.size
    corners = [
        alpha.getpixel((0, 0)),
        alpha.getpixel((w - 1, 0)),
        alpha.getpixel((0, h - 1)),
        alpha.getpixel((w - 1, h - 1)),
    ]
    return min(corners) < 16


def extract_emblem_rgba(
    path: str,
    slug: str,
    target_size: int = 512,
    target_span: int = 444,
) -> Image.Image:
    """
    Convert a solid dark-background `RGB` `band-logo.png` into a clean, anti-aliased
    `512x512` `RGBA` medallion whose inner opaque bounding box spans `444 px`
    (`86.7%` of `512`), matching `the-stardust-engine/band-logo.png` and
    `firelight/band-logo.png`!
    """
    with Image.open(path) as raw:
        src = raw.convert("RGB")

    # Work at `1024x1024` (`2x` supersampled relative to `512x512`) for crisp edges
    if src.width != 1024 or src.height != 1024:
        src = src.resize((1024, 1024), Image.Resampling.LANCZOS)
    w, h = src.size

    # Special geometric case: `fractured-prisms` is an 8-vertex straight-faceted
    # diamond crystal surrounded by a neutral dark-gray radial spotlight vignette.
    # A `4x` supersampled (`4096x4096` -> `1024x1024`) polygon mask preserves
    # razor-sharp jewel facets with zero radial-gradient halo!
    if slug == "fractured-prisms":
        hi_mask = Image.new("L", (w * 4, h * 4), 0)
        hi_draw = ImageDraw.Draw(hi_mask)
        crystal_pts_1024 = [
            (510, 152),
            (718, 320),
            (848, 353),
            (686, 718),
            (512, 933),
            (336, 718),
            (170, 353),
            (304, 320),
        ]
        hi_draw.polygon([(x * 4, y * 4) for (x, y) in crystal_pts_1024], fill=255)
        alpha_1024 = hi_mask.resize((w, h), Image.Resampling.LANCZOS)
        out = src.convert("RGBA")
        out.putalpha(alpha_1024)
    else:
        px = src.load()
        # Sample the four 16x16 corners to measure the exact dark background RGB
        samples = []
        for cx0, cy0 in ((0, 0), (w - 16, 0), (0, h - 16), (w - 16, h - 16)):
            for yy in range(cy0, cy0 + 16):
                for xx in range(cx0, cx0 + 16):
                    samples.append(px[xx, yy])
        mid = len(samples) // 2
        bg_r = sorted(s[0] for s in samples)[mid]
        bg_g = sorted(s[1] for s in samples)[mid]
        bg_b = sorted(s[2] for s in samples)[mid]

        # Circular seals lock their interior disc opaque so exterior flood-fill
        # can never leak across sub-pixel outer ring gaps into dark inner fields.
        circular_core_r: Dict[str, float] = {
            "crimson-node": 0.432 * w,
            "the-arctic-symphony-project": 0.435 * w,
            "the-hoshizora-ensemble": 0.452 * w,
            "the-paper-wall": 0.485 * w,
        }
        core_r = circular_core_r.get(slug, 0.0)
        cx_mid, cy_mid = (w - 1) * 0.5, (h - 1) * 0.5

        dist = [0.0] * (w * h)
        core_lock = bytearray(w * h)
        for y in range(h):
            row_off = y * w
            dy = y - cy_mid
            for x in range(w):
                idx = row_off + x
                r, g, b = px[x, y]
                dr, dg, db = abs(r - bg_r), abs(g - bg_g), abs(b - bg_b)
                sat = max(r, g, b) - min(r, g, b)
                dist[idx] = max(dr, dg, db) + 0.25 * (dr + dg + db) + 0.25 * sat
                if core_r > 0.0:
                    if math.hypot(x - cx_mid, dy) <= core_r:
                        core_lock[idx] = 1
                elif slug == "mana-canvas":
                    # Lock the wooden palette & shield core while allowing outer musical-staff pockets to key out
                    if ((x - cx_mid) / (0.23 * w)) ** 2 + (dy / (0.28 * h)) ** 2 <= 1.0:
                        core_lock[idx] = 1

        # Breadth-first exterior flood-fill from all 4 image edges
        wall = 46.0
        visited = bytearray(w * h)
        q: deque[int] = deque()
        for x in range(w):
            for idx in (x, (h - 1) * w + x):
                if not visited[idx] and not core_lock[idx] and dist[idx] < wall:
                    visited[idx] = 1
                    q.append(idx)
        for y in range(h):
            for idx in (y * w, y * w + (w - 1)):
                if not visited[idx] and not core_lock[idx] and dist[idx] < wall:
                    visited[idx] = 1
                    q.append(idx)

        while q:
            idx = q.popleft()
            x, y = idx % w, idx // w
            for nx, ny, ni in ((x - 1, y, idx - 1), (x + 1, y, idx + 1), (x, y - 1, idx - w), (x, y + 1, idx + w)):
                if 0 <= nx < w and 0 <= ny < h and not visited[ni] and not core_lock[ni] and dist[ni] < wall:
                    visited[ni] = 1
                    q.append(ni)

        # Key out enclosed background pockets between outer musical staff lines on Mana Canvas
        if slug == "mana-canvas":
            for idx in range(w * h):
                if not visited[idx] and not core_lock[idx] and dist[idx] < 24.0:
                    visited[idx] = 1

        # Un-premultiply background color across the exterior transition band so
        # soft neon/magical glow retains pure color with zero dark fringe
        out = Image.new("RGBA", (w, h))
        opx = out.load()
        d_low, d_high = 16.0, 56.0
        for y in range(h):
            row_off = y * w
            for x in range(w):
                idx = row_off + x
                r, g, b = px[x, y]
                if visited[idx]:
                    d = dist[idx]
                    if d <= d_low:
                        opx[x, y] = (0, 0, 0, 0)
                    else:
                        af = min(1.0, (d - d_low) / (d_high - d_low))
                        af = af * af * (3.0 - 2.0 * af)
                        a = int(round(af * 255))
                        if a <= 3:
                            opx[x, y] = (0, 0, 0, 0)
                        else:
                            inv = 1.0 - af
                            ur = int(round(max(0.0, min(255.0, (r - bg_r * inv) / af))))
                            ug = int(round(max(0.0, min(255.0, (g - bg_g * inv) / af))))
                            ub = int(round(max(0.0, min(255.0, (b - bg_b * inv) / af))))
                            opx[x, y] = (ur, ug, ub, a)
                else:
                    opx[x, y] = (r, g, b, 255)

    # Normalize trimmed emblem into a `512x512` `RGBA` canvas with `target_span = 444`
    bbox = out.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
    if not bbox:
        return out.resize((target_size, target_size), Image.Resampling.LANCZOS)
    cropped = out.crop(bbox)
    cw, ch = cropped.size
    scale = target_span / float(max(cw, ch))
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
    canvas.paste(resized, ((target_size - nw) // 2, (target_size - nh) // 2), resized)
    return canvas


def stamp_logo_onto_image(
    base_img: Image.Image,
    logo_rgba: Image.Image,
    scale_override: Optional[float] = None,
    shadow_opacity: float = 0.42,
) -> Image.Image:
    """
    Composite `logo_rgba` onto the bottom-right corner of `base_img` using the
    canonical *Electric Color* `12.5%` (`1/8th`) square-sleeve height proportion
    (or `13.8%` height proportion on `16:9` widescreen social preview banners).
    """
    canvas = base_img.convert("RGBA")
    width, height = canvas.size
    is_widescreen = width > int(height * 1.15)

    ratio = (
        scale_override
        if (scale_override is not None and scale_override > 0.01)
        else (0.138 if is_widescreen else 0.125)
    )
    box_size = max(32, int(round(height * ratio)))
    resized_logo = logo_rgba.resize((box_size, box_size), Image.Resampling.LANCZOS)

    # Flush `(W - box_size, H - box_size)` reproduces Electric Color's exact
    # corner margin on BOTH 1:1 album-art.jpg AND 1200x630 social-preview.jpg
    # because every normalized 512x512 band-logo.png carries ~34px alpha margin!
    pos_x = max(0, width - box_size)
    pos_y = max(0, height - box_size)

    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))

    # Add a soft Gaussian drop-shadow halo behind the medallion so dark outer
    # rings remain legible over dark space fields and bright daylight scenes alike
    if shadow_opacity > 0.01:
        _, _, _, alpha_ch = resized_logo.split()
        shadow_alpha = alpha_ch.point(lambda a: int(round(a * min(1.0, shadow_opacity))))
        blur_r = max(2.0, box_size * 0.045)
        shadow_blurred = shadow_alpha.filter(ImageFilter.GaussianBlur(radius=blur_r))
        shadow_patch = Image.merge(
            "RGBA",
            (
                Image.new("L", (box_size, box_size), 4),
                Image.new("L", (box_size, box_size), 5),
                Image.new("L", (box_size, box_size), 12),
                shadow_blurred,
            ),
        )
        off = max(1, int(round(box_size * 0.015)))
        overlay.paste(
            shadow_patch,
            (min(width - box_size, pos_x + off), min(height - box_size, pos_y + off)),
            shadow_patch,
        )

    overlay.paste(resized_logo, (pos_x, pos_y), resized_logo)
    return Image.alpha_composite(canvas, overlay).convert("RGB")


def stamp_file(
    input_path: str,
    output_path: str,
    logo_rgba: Image.Image,
    scale_override: Optional[float],
    shadow_opacity: float,
    quality: int,
) -> None:
    """Read `input_path`, stamp `logo_rgba` on bottom-right, and save `output_path`."""
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    with Image.open(input_path) as src:
        stamped = stamp_logo_onto_image(
            src,
            logo_rgba,
            scale_override=scale_override,
            shadow_opacity=shadow_opacity,
        )
    ext = os.path.splitext(output_path)[1].lower()
    if ext in (".jpg", ".jpeg"):
        stamped.save(output_path, format="JPEG", quality=quality, subsampling=0, optimize=True)
    elif ext == ".webp":
        stamped.save(output_path, format="WEBP", quality=quality)
    else:
        stamped.save(output_path)


def process_album_dir(
    artist_slug: str,
    album_dir: str,
    logo_rgba: Image.Image,
    args: argparse.Namespace,
) -> Tuple[int, int]:
    """
    Process a single album folder (`artists/<artist>/<album>/`):
      - Enforces the permanent `1992-friction` unstamped exemption.
      - Protects covers/banners in `NEEDS_AI_CLEAN_*` until `*-clean.jpg` exists.
      - Preserves unstamped originals as `album-art-clean.jpg` / `social-preview-clean.jpg`.
      - Stamps `*-clean.jpg` -> `album-art.jpg` / `social-preview.jpg` (or writes
        non-destructive previews into `--preview-dir` when specified).
    Returns `(stamped_files_count, skipped_files_count)`.
    """
    album_slug = os.path.basename(album_dir)
    key = (artist_slug, album_slug)

    # 1. Permanent `1992-friction` canon exemption (Cassidy's shuttle re-entry drawing)
    if key in EXEMPT_ALBUMS and not args.force_exempt:
        if not args.preview_dir:
            for base_name, clean_name in (
                ("album-art.jpg", "album-art-clean.jpg"),
                ("social-preview.jpg", "social-preview-clean.jpg"),
            ):
                src_p = os.path.join(album_dir, base_name)
                clean_p = os.path.join(album_dir, clean_name)
                if os.path.isfile(src_p) and not os.path.isfile(clean_p):
                    shutil.copy2(src_p, clean_p)
        print(f"  [exempt — kept unstamped] {artist_slug}/{album_slug} (1992 Friction canon rule)")
        return (0, 2)

    stamped = 0
    skipped = 0
    targets = (
        ("album-art.jpg", "album-art-clean.jpg", NEEDS_AI_CLEAN_ALBUM_ART),
        ("social-preview.jpg", "social-preview-clean.jpg", NEEDS_AI_CLEAN_SOCIAL_PREVIEW),
    )

    for live_name, clean_name, ai_guard_set in targets:
        live_path = os.path.join(album_dir, live_name)
        clean_path = os.path.join(album_dir, clean_name)

        # Determine clean unstamped input source
        if os.path.isfile(clean_path):
            source_path = clean_path
        elif os.path.isfile(live_path):
            if key in ai_guard_set and not args.force_dirty:
                print(
                    f"  [queued for AI clean pass] {artist_slug}/{album_slug}/{live_name} "
                    f"({clean_name} not generated yet)"
                )
                skipped += 1
                continue
            source_path = live_path
        else:
            continue

        # Non-destructive preview mode (`--preview-dir`) leaves live assets untouched
        if args.preview_dir:
            stem = os.path.splitext(live_name)[0]
            out_preview = os.path.join(
                args.preview_dir,
                f"{artist_slug}__{album_slug}__{stem}-stamped.jpg",
            )
            stamp_file(source_path, out_preview, logo_rgba, args.scale, args.shadow, args.quality)
            print(f"  [preview] {artist_slug}/{album_slug}/{live_name} -> {out_preview}")
            stamped += 1
            continue

        # Live album mode: back up unstamped original to `*-clean.jpg` first if needed
        if not os.path.isfile(clean_path):
            shutil.copy2(live_path, clean_path)
            source_path = clean_path

        stamp_file(source_path, live_path, logo_rgba, args.scale, args.shadow, args.quality)
        print(f"  [stamped] {artist_slug}/{album_slug}/{live_name} (clean master: {clean_name})")
        stamped += 1

    return (stamped, skipped)


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    """Parse CLI arguments for single-file, single-album, multi-artist, or RGBA logo cutout modes."""
    parser = argparse.ArgumentParser(
        description=(
            "Stamp an artist's transparent 512x512 RGBA band-logo.png onto the bottom-right "
            "corner of album-art.jpg and social-preview.jpg while preserving unstamped "
            "*-clean.jpg Apple Music / DSP masters."
        )
    )
    parser.add_argument(
        "--artist",
        default="the-stardust-engine",
        help="Artist folder slug in engine-room-records/artists/ (default: the-stardust-engine).",
    )
    parser.add_argument(
        "--logo",
        default=None,
        help="Optional explicit path to a transparent RGBA logo PNG (defaults to artists/<artist>/band-logo.png).",
    )
    parser.add_argument(
        "--album",
        default=None,
        help="Stamp album-art.jpg and social-preview.jpg inside artists/<artist>/<album>/.",
    )
    parser.add_argument(
        "--all-albums",
        action="store_true",
        help="Stamp all ready albums under artists/<artist>/ (respecting 1992-friction exemption & AI clean-pass guards).",
    )
    parser.add_argument(
        "--all-artists",
        action="store_true",
        help="Stamp all ready albums across every artist in engine-room-records/artists/ that has a transparent RGBA band-logo.png.",
    )
    parser.add_argument(
        "--extract-rgba-logos",
        action="store_true",
        help="Convert solid dark-background RGB band-logo.png files (crimson-node, fractured-prisms, mana-canvas, the-arctic-symphony-project, the-paper-wall) into normalized 512x512 transparent RGBA medallions.",
    )
    parser.add_argument(
        "--preview-dir",
        default=None,
        help="Render non-destructive preview outputs into this folder without modifying live raggiesoft-assets files.",
    )
    parser.add_argument("--input", "-i", help="Explicit single input image path.")
    parser.add_argument("--output", "-o", help="Explicit single output image path.")
    parser.add_argument(
        "--scale",
        type=float,
        default=None,
        help="Optional logo box height fraction (defaults to 0.125 on square covers and 0.138 on widescreen banners, matching Electric Color).",
    )
    parser.add_argument(
        "--shadow",
        type=float,
        default=0.42,
        help="Soft drop-shadow halo opacity 0.0..1.0 (default: 0.42).",
    )
    parser.add_argument(
        "--quality",
        type=int,
        default=94,
        help="JPEG/WebP save quality 1-100 (default: 94, 4:4:4 chroma).",
    )
    parser.add_argument(
        "--force-dirty",
        action="store_true",
        help="Override NEEDS_AI_CLEAN_* guard (off by default to prevent double-stamping or text collisions).",
    )
    parser.add_argument(
        "--force-exempt",
        action="store_true",
        help="Override EXEMPT_ALBUMS (off by default; 1992-friction must never be stamped).",
    )
    return parser.parse_args(argv)


def main() -> int:
    """Entrypoint for RGBA logo extraction, single-file stamping, or album/catalog stamping."""
    args = parse_args()

    # Mode 0: Extract normalized `512x512` transparent `RGBA` artist medallions (`0` AI tokens)
    if args.extract_rgba_logos:
        converted = 0
        for slug in RGB_CUTOUT_ARTISTS:
            logo_p = os.path.join(ARTISTS_DIR, slug, "band-logo.png")
            jpg_fallback = os.path.join(ARTISTS_DIR, slug, "band-logo.jpg")
            already_rgba = False
            if os.path.isfile(logo_p):
                with Image.open(logo_p) as cur:
                    already_rgba = is_logo_transparent(cur)
                if already_rgba and not args.preview_dir:
                    print(f"  [already RGBA] {slug}/band-logo.png")
                    continue
            elif not os.path.isfile(jpg_fallback):
                continue

            backup_dir = os.path.join(
                WORKSPACE_ROOT,
                "ai-staging",
                "engine-room-records",
                "logo-backups",
            )
            src_for_cutout = os.path.join(backup_dir, f"{slug}-band-logo-rgb-orig.png")
            if not os.path.isfile(src_for_cutout):
                src_for_cutout = logo_p if os.path.isfile(logo_p) else jpg_fallback
            rgba = extract_emblem_rgba(src_for_cutout, slug)
            if args.preview_dir:
                os.makedirs(args.preview_dir, exist_ok=True)
                out_p = os.path.join(args.preview_dir, f"{slug}-band-logo-rgba.png")
                rgba.save(out_p, format="PNG", optimize=True)
                print(f"  [preview RGBA logo] {slug} -> {out_p}")
            else:
                os.makedirs(backup_dir, exist_ok=True)
                backup_p = os.path.join(backup_dir, f"{slug}-band-logo-rgb-orig.png")
                if not os.path.isfile(backup_p) and not already_rgba and os.path.isfile(logo_p):
                    shutil.copy2(logo_p, backup_p)
                rgba.save(logo_p, format="PNG", optimize=True)
                print(f"  [converted to 512x512 RGBA] {slug}/band-logo.png (backup in ai-staging)")
            converted += 1
        print(f"Processed {converted} artist medallion(s).")
        return 0

    # Mode 1: Explicit `--input` / `--output` single-file stamp
    if args.input or args.output:
        if not (args.input and args.output):
            print("Error: Both --input and --output are required in single-file mode.", file=sys.stderr)
            return 1
        if not os.path.isfile(args.input):
            print(f"Error: Input file not found: {args.input}", file=sys.stderr)
            return 1
        artist_dir = os.path.join(ARTISTS_DIR, args.artist)
        logo_path = args.logo or os.path.join(artist_dir, "band-logo.png")
        if not os.path.isfile(logo_path):
            print(f"Error: Logo file not found: {logo_path}", file=sys.stderr)
            return 1
        with Image.open(logo_path) as raw_logo:
            if not is_logo_transparent(raw_logo):
                print(
                    f"Error: {logo_path} is not a transparent RGBA PNG (run --extract-rgba-logos first).",
                    file=sys.stderr,
                )
                return 1
            logo_rgba = raw_logo.convert("RGBA")
        stamp_file(args.input, args.output, logo_rgba, args.scale, args.shadow, args.quality)
        print(f"Stamped band logo ({args.artist}) -> {args.output}")
        return 0

    # Mode 2: `--album <slug>`, `--all-albums`, or `--all-artists`
    artist_targets: List[str] = []
    if args.all_artists:
        for entry in sorted(glob.glob(os.path.join(ARTISTS_DIR, "*"))):
            if os.path.isdir(entry):
                artist_targets.append(os.path.basename(entry))
    elif args.album or args.all_albums:
        artist_targets.append(args.artist)
    else:
        print(
            "Error: Specify --input/--output, --album <slug>, --all-albums, --all-artists, or --extract-rgba-logos.",
            file=sys.stderr,
        )
        return 1

    total_stamped = 0
    total_skipped = 0
    total_albums = 0

    for artist_slug in artist_targets:
        artist_dir = os.path.join(ARTISTS_DIR, artist_slug)
        logo_path = args.logo if (args.logo and len(artist_targets) == 1) else os.path.join(artist_dir, "band-logo.png")
        if not os.path.isfile(logo_path):
            print(f"  [skipping artist {artist_slug}] Missing band-logo.png")
            continue
        with Image.open(logo_path) as raw_logo:
            if not is_logo_transparent(raw_logo):
                print(
                    f"  [skipping artist {artist_slug}] band-logo.png is opaque RGB "
                    f"(run --extract-rgba-logos first)"
                )
                continue
            logo_rgba = raw_logo.convert("RGBA")

        album_dirs: List[str] = []
        if args.album and not args.all_artists:
            target_dir = os.path.join(artist_dir, args.album)
            if not os.path.isdir(target_dir):
                print(f"Error: Album directory not found: {target_dir}", file=sys.stderr)
                return 1
            album_dirs.append(target_dir)
        else:
            for entry in sorted(glob.glob(os.path.join(artist_dir, "*"))):
                if os.path.isdir(entry) and (
                    os.path.isfile(os.path.join(entry, "album-art.jpg"))
                    or os.path.isfile(os.path.join(entry, "tracks.json"))
                ):
                    album_dirs.append(entry)

        for adir in album_dirs:
            total_albums += 1
            st_cnt, sk_cnt = process_album_dir(artist_slug, adir, logo_rgba, args)
            total_stamped += st_cnt
            total_skipped += sk_cnt

    mode_label = "Previewed" if args.preview_dir else "Stamped"
    print(
        f"{mode_label} {total_stamped} file(s) across {total_albums} album(s) "
        f"({total_skipped} file(s) exempt or queued for metered AI clean pass)."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
