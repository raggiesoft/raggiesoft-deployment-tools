#!/usr/bin/env python3
"""
================================================================================
ARCHITECTURAL BLOCK COMMENT: emulate-vhs.py
================================================================================
PLAIN-ENGLISH OVERVIEW (100-LEVEL INTRO):
    In the 1980s and early 1990s, people watched music videos and family home
    movies on **VHS magnetic tape** played over `4:3` NTSC cathode-ray tube
    (CRT) televisions. Real VHS doesn't look like random digital "glitch bars"—
    it has a very specific, nostalgic analog optical signature caused by how
    helical-scan VCR heads record **Luma (`Y`, black-and-white detail)** and
    **Chroma (`Cb/Cr`, color)** separately onto half-inch magnetic oxide tape!

    This reusable, pure-Pillow (`PIL`) command-line utility develops **ANY**
    input image (or batch folder of images) through an authentic **NTSC VHS
    composite signal & optional `4:3` Pan & Scan pipeline** (`0` AI tokens):
      1. **Optional `16:9` / OG -> `4:3` Pan & Scan (`--aspect`)**:
         - `keep` (default): Keeps original `16:9` / input dimensions (ideal when
           The Listening Room's Story Cinema performs live `4:3` telecine
           horizontal panning across a `16:9` VHS frame!).
         - `4:3`: Crops widescreen (`16:9` or `1.91:1` OG) images to true native
           `4:3` (`1.333:1`) using either automatic subject/contrast salience
           detection (`--pan-x auto`) or a manual horizontal anchor
           (`--pan-x 0.0..1.0`).
         - `4:3-pillarbox`: Crops to `4:3` and centers it inside a `16:9` frame
           with `7.5 IRE` dark CRT sidebars.
      2. **Optional Pre-Tape Broadcast Overlays (Burned Into Video Signal!)**:
         - `--osd "PLAY >"` / `"PLAY ▶"` & `--date "OCT 14 1989"`: Built-in
           `5x7` blocky pixel-grid 1980s VCR / camcorder On-Screen Display (OSD)
           character generator (white blocks + black video outline, zero `.ttf`
           font dependency!).
         - `--chyron "Artist|\"Song Title\"|Album|Record Label"`: Copyright-safe
           late-1980s cable music-television 4-line lower-third credit block in
           bold white broadcast typography with crisp black video drop-shadow.
         - `--safe-zone {4:3,16:9}` (default `4:3`): Automatically insets OSD
           and chyron overlays inside the central `4:3` Title-Safe margin even
           on `16:9` images so live `4:3` Pan & Scan viewports don't clip them!
      3. **Separate Luma (`Y`) vs. Color-Under Chroma (`Cb/Cr`) Bandwidth**:
         - Softens Luma to ~180–250 TV lines with classic NTSC horizontal RF
           ringing overshoot halos on high-contrast edges.
         - Horizontally downsamples Chroma `7x–11x` ("color-under" 629 kHz
           subcarrier) and delays color `+2..5 px` to the right so 1980s neon
           pinks, cyans, and reds bleed warmly across edges like real tape!
      4. **NTSC `7.5 IRE` Setup Pedestal, Analog Tape Noise, Scanlines & Wear**:
         - Lifts harsh `0,0,0` digital blacks to North American `7.5 IRE` CRT
           charcoal, adds luminance-weighted analog tape grain, gentle `480i`
           scanlines, and optional magnetic oxide `--dropouts` & bottom rotary
           `--head-switch` skew!

WHEN IT RUNS:
    On demand from the terminal whenever creating 1980s/1990s VHS Story Cinema
    editions (such as The Stardust Engine's 1987 Apex Records music videos),
    camcorder lore stills, or `4:3` Pan & Scan video transfers (`0` AI quota).

DEPENDENCIES:
    Uses **only** Python 3 standard library + **Pillow (`PIL`)**—runs
    out-of-the-box across macOS, Linux, and Windows 11 Pro.

USAGE EXAMPLES:
    # 1. Batch-convert 16:9 music-video slides into 1987 off-air VHS masters
    #    (keeping 16:9 width for Story Cinema's live 4:3 Telecine Pan & Scan):
    ./raggiesoft-deployment-tools/emulate-vhs.py \
        --input-dir path/to/slides-1987-clean \
        --output-dir path/to/slides-1987-vhs \
        --tape broadcast-1987

    # 2. Add a 1987 cable music-TV lower-third chyron on the opening/closing plate:
    ./raggiesoft-deployment-tools/emulate-vhs.py \
        --input plate-01.jpg --output plate-01-vhs.jpg \
        --tape broadcast-1987 \
        --chyron 'The Stardust Engine|"Light Up the Night"|Electric Color|Apex Records'

    # 3. Convert a 16:9 or 1200x630 OG image into a true 4:3 Pan & Scan camcorder
    #    frame with PLAY ▶ and date OSD:
    ./raggiesoft-deployment-tools/emulate-vhs.py \
        --input scene-16x9.jpg --output scene-4x3-vhs.jpg \
        --aspect 4:3 --pan-x auto --tape camcorder-sp \
        --osd "PLAY ▶" --date "DEC 25 1990"
================================================================================
"""

import argparse
import hashlib
import math
import os
import random
import sys
from typing import Dict, Iterable, List, Optional, Tuple
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageFont


# ==============================================================================
# SECTION 1: VHS TAPE DECK & GENERATION PROFILES
# ==============================================================================
# Each profile models a real analog tape recording path:
#   - `luma_tvl_scale`: Horizontal luma bandwidth fraction (1.0 = full digital, 0.42 = ~240 TVL)
#   - `rf_ringing`: Horizontal NTSC composite high-frequency overshoot halo strength
#   - `chroma_down_x`: Horizontal chroma subsampling divisor (VHS color-under is ~7x-11x softer!)
#   - `chroma_down_y`: Vertical chroma comb-filter blur divisor
#   - `chroma_shift_ratio`: Rightward horizontal chroma delay as fraction of frame width
#   - `saturation`: NTSC composite chroma gain
#   - `black_pedestal`: (R, G, B) lifted 7.5 IRE North American NTSC black floor
#   - `white_ceil`: (R, G, B) warm CRT phosphor highlight roll-off
#   - `noise_sigma`: Analog magnetic tape / RF snow amplitude
#   - `scanline_alpha`: 480i CRT horizontal scanline modulation (0.0 .. 0.25)
#   - `default_dropouts`: Number of subtle magnetic oxide dropout ticks per frame
#   - `default_head_switch`: Whether rotary head-switching skew along bottom edge is active
TAPE_PROFILES: Dict[str, Dict[str, object]] = {
    "broadcast-1987": {
        "luma_tvl_scale": 0.48,
        "rf_ringing": 0.34,
        "chroma_down_x": 7.0,
        "chroma_down_y": 2.0,
        "chroma_shift_ratio": 0.0024,
        "saturation": 1.12,
        "black_pedestal": (19, 17, 23),
        "white_ceil": (250, 246, 241),
        "noise_sigma": 10.5,
        "scanline_alpha": 0.075,
        "default_dropouts": 0,
        "default_head_switch": False,
    },
    "camcorder-sp": {
        "luma_tvl_scale": 0.40,
        "rf_ringing": 0.26,
        "chroma_down_x": 8.5,
        "chroma_down_y": 2.4,
        "chroma_shift_ratio": 0.0032,
        "saturation": 1.03,
        "black_pedestal": (21, 19, 23),
        "white_ceil": (249, 244, 236),
        "noise_sigma": 14.0,
        "scanline_alpha": 0.085,
        "default_dropouts": 1,
        "default_head_switch": False,
    },
    "worn-ep": {
        "luma_tvl_scale": 0.32,
        "rf_ringing": 0.40,
        "chroma_down_x": 11.5,
        "chroma_down_y": 3.0,
        "chroma_shift_ratio": 0.0045,
        "saturation": 1.06,
        "black_pedestal": (24, 21, 27),
        "white_ceil": (247, 242, 235),
        "noise_sigma": 19.0,
        "scanline_alpha": 0.105,
        "default_dropouts": 3,
        "default_head_switch": True,
    },
}


# ==============================================================================
# SECTION 2: BUILT-IN 5x7 PIXEL-GRID VCR / CAMCORDER OSD BITMAP FONT
# ==============================================================================
# Authentic 1980s NEC uPD6450 / Mitsubishi VCR On-Screen Display character ROM
# defined as 7 rows of 5-bit strings ('1' = lit white phosphor block). Zero
# external font files needed on any operating system!
VCR_OSD_GLYPHS: Dict[str, Tuple[str, ...]] = {
    "A": ("01110", "10001", "10001", "11111", "10001", "10001", "10001"),
    "B": ("11110", "10001", "10001", "11110", "10001", "10001", "11110"),
    "C": ("01110", "10001", "10000", "10000", "10000", "10001", "01110"),
    "D": ("11110", "10001", "10001", "10001", "10001", "10001", "11110"),
    "E": ("11111", "10000", "10000", "11110", "10000", "10000", "11111"),
    "F": ("11111", "10000", "10000", "11110", "10000", "10000", "10000"),
    "G": ("01110", "10001", "10000", "10111", "10001", "10001", "01110"),
    "H": ("10001", "10001", "10001", "11111", "10001", "10001", "10001"),
    "I": ("01110", "00100", "00100", "00100", "00100", "00100", "01110"),
    "J": ("00111", "00010", "00010", "00010", "10010", "10010", "01100"),
    "K": ("10001", "10010", "10100", "11000", "10100", "10010", "10001"),
    "L": ("10000", "10000", "10000", "10000", "10000", "10000", "11111"),
    "M": ("10001", "11011", "10101", "10101", "10001", "10001", "10001"),
    "N": ("10001", "11001", "10101", "10011", "10001", "10001", "10001"),
    "O": ("01110", "10001", "10001", "10001", "10001", "10001", "01110"),
    "P": ("11110", "10001", "10001", "11110", "10000", "10000", "10000"),
    "Q": ("01110", "10001", "10001", "10001", "10101", "10010", "01101"),
    "R": ("11110", "10001", "10001", "11110", "10100", "10010", "10001"),
    "S": ("01111", "10000", "10000", "01110", "00001", "00001", "11110"),
    "T": ("11111", "00100", "00100", "00100", "00100", "00100", "00100"),
    "U": ("10001", "10001", "10001", "10001", "10001", "10001", "01110"),
    "V": ("10001", "10001", "10001", "10001", "10001", "01010", "00100"),
    "W": ("10001", "10001", "10001", "10101", "10101", "11011", "10001"),
    "X": ("10001", "10001", "01010", "00100", "01010", "10001", "10001"),
    "Y": ("10001", "10001", "01010", "00100", "00100", "00100", "00100"),
    "Z": ("11111", "00001", "00010", "00100", "01000", "10000", "11111"),
    "0": ("01110", "10011", "10101", "10101", "11001", "10001", "01110"),
    "1": ("00100", "01100", "00100", "00100", "00100", "00100", "01110"),
    "2": ("01110", "10001", "00001", "00110", "01000", "10000", "11111"),
    "3": ("11110", "00001", "00001", "01110", "00001", "00001", "11110"),
    "4": ("00010", "00110", "01010", "10010", "11111", "00010", "00010"),
    "5": ("11111", "10000", "11110", "00001", "00001", "10001", "01110"),
    "6": ("01110", "10000", "10000", "11110", "10001", "10001", "01110"),
    "7": ("11111", "00001", "00010", "00100", "01000", "01000", "01000"),
    "8": ("01110", "10001", "10001", "01110", "10001", "10001", "01110"),
    "9": ("01110", "10001", "10001", "01111", "00001", "00001", "01110"),
    ":": ("00000", "00100", "00100", "00000", "00100", "00100", "00000"),
    ".": ("00000", "00000", "00000", "00000", "00000", "00110", "00110"),
    "-": ("00000", "00000", "00000", "11111", "00000", "00000", "00000"),
    "/": ("00001", "00010", "00010", "00100", "01000", "01000", "10000"),
    "'": ("00100", "00100", "01000", "00000", "00000", "00000", "00000"),
    ">": ("10000", "11000", "11100", "11110", "11100", "11000", "10000"),
    "▶": ("10000", "11000", "11100", "11110", "11100", "11000", "10000"),
    "■": ("00000", "11111", "11111", "11111", "11111", "11111", "00000"),
    "●": ("00000", "01110", "11111", "11111", "11111", "01110", "00000"),
    " ": ("00000", "00000", "00000", "00000", "00000", "00000", "00000"),
}


# ==============================================================================
# SECTION 3: OPTIONAL 16:9 / OG -> 4:3 PAN & SCAN GEOMETRY
# ==============================================================================
def detect_smart_pan_x(image: Image.Image) -> float:
    """
    Estimate the best horizontal center (`0.0` = far left, `0.5` = dead center,
    `1.0` = far right) for a `4:3` Pan & Scan window across a wider frame.

    Plain-English logic:
      - Downsamples the image to a compact `96x54` analysis grid.
      - Scores each column by combining local contrast/edge detail (faces,
        instruments, foreground figures) + warm skin/highlight energy, weighted
        by a gentle bell-curve center bias so background wall edges at the far
        border don't pull the camera away from the main subjects.
    """
    small = image.convert("RGB").resize((96, 54), Image.Resampling.BILINEAR)
    edges = small.convert("L").filter(ImageFilter.FIND_EDGES)
    rgb_px = small.load()
    edge_px = edges.load()

    col_scores: List[float] = []
    for x in range(96):
        norm_x = x / 95.0
        # Gentle Gaussian prior centered at 0.5 (sigma ~ 0.36)
        center_prior = math.exp(-((norm_x - 0.5) ** 2) / (2.0 * (0.36 ** 2)))
        energy = 0.0
        # Focus vertically on the upper-middle 12%..82% band where heads & instruments live
        for y in range(6, 45):
            r, g, b = rgb_px[x, y]
            e = edge_px[x, y]
            # Warm human skin-tone / spotlight heuristic bonus
            warm_bonus = 18.0 if (r > 95 and g > 55 and r > g > b and (r - b) > 22) else 0.0
            energy += float(e) + warm_bonus
        col_scores.append(energy * (0.55 + 0.45 * center_prior))

    # Slide a 4:3 window across the 96-column width and pick the highest-energy window
    src_w, src_h = image.size
    src_aspect = src_w / max(1.0, float(src_h))
    win_cols = max(12, min(96, int(round(96 * ((4.0 / 3.0) / max(4.0 / 3.0, src_aspect))))))
    if win_cols >= 96:
        return 0.5

    best_sum = -1.0
    best_start = (96 - win_cols) // 2
    for start in range(0, 96 - win_cols + 1):
        window_sum = sum(col_scores[start : start + win_cols])
        if window_sum > best_sum:
            best_sum = window_sum
            best_start = start

    max_travel = max(1, 96 - win_cols)
    return max(0.0, min(1.0, best_start / float(max_travel)))


def apply_aspect_pan_and_scan(
    image: Image.Image,
    aspect_mode: str,
    pan_x_arg: str,
    pedestal_rgb: Tuple[int, int, int],
) -> Image.Image:
    """
    Optionally convert `16:9` / `1.91:1` OG (or any aspect) into `4:3` Pan & Scan
    (`4:3` native crop or `4:3-pillarbox` inside a `16:9` frame).
    """
    if aspect_mode == "keep":
        return image

    width, height = image.size
    target_ratio = 4.0 / 3.0
    current_ratio = width / max(1.0, float(height))

    if pan_x_arg.strip().lower() == "auto":
        pan_anchor = detect_smart_pan_x(image)
    else:
        try:
            pan_anchor = max(0.0, min(1.0, float(pan_x_arg)))
        except ValueError:
            pan_anchor = 0.5

    if current_ratio > target_ratio + 0.01:
        # Wider than 4:3 (e.g. 16:9 or 1200x630 OG) -> horizontal Pan & Scan crop!
        crop_w = int(round(height * target_ratio))
        crop_w = max(2, min(width, crop_w - (crop_w % 2)))
        max_left = max(0, width - crop_w)
        left = int(round(max_left * pan_anchor))
        cropped = image.crop((left, 0, left + crop_w, height))
    elif current_ratio < target_ratio - 0.01:
        # Taller than 4:3 -> vertical upper-center crop
        crop_h = int(round(width / target_ratio))
        crop_h = max(2, min(height, crop_h - (crop_h % 2)))
        top = int(round(max(0, height - crop_h) * 0.35))
        cropped = image.crop((0, top, width, top + crop_h))
    else:
        cropped = image

    if aspect_mode == "4:3":
        return cropped

    # `4:3-pillarbox`: Center the 4:3 image inside a 16:9 CRT bezel canvas
    cw, ch = cropped.size
    canvas_w = int(round(ch * (16.0 / 9.0)))
    canvas_w += canvas_w % 2
    pillar_color = (
        max(0, pedestal_rgb[0] - 6),
        max(0, pedestal_rgb[1] - 6),
        max(0, pedestal_rgb[2] - 7),
    )
    canvas = Image.new("RGB", (canvas_w, ch), pillar_color)
    paste_x = (canvas_w - cw) // 2
    canvas.paste(cropped, (paste_x, 0))
    return canvas


# ==============================================================================
# SECTION 4: PRE-TAPE BROADCAST OVERLAYS (`--osd`, `--date`, `--chyron`)
# ==============================================================================
def _compute_safe_margins(width: int, height: int, safe_zone: str) -> Tuple[int, int, int, int]:
    """
    Compute `(left, top, right, bottom)` Title-Safe pixel bounds.
    When `safe_zone == '4:3'` on a `16:9` image, insets left/right into the
    central `4:3` broadcast window so live `4:3` Pan & Scan never clips text!
    """
    current_ratio = width / max(1.0, float(height))
    if safe_zone == "4:3" and current_ratio > (4.0 / 3.0) + 0.02:
        inner_4x3_w = height * (4.0 / 3.0)
        wing = (width - inner_4x3_w) * 0.5
        pad_x = int(round(wing + inner_4x3_w * 0.065))
    else:
        pad_x = int(round(width * 0.058))
    pad_y = int(round(height * 0.065))
    return (pad_x, pad_y, width - pad_x, height - pad_y)


def draw_vcr_block_osd(
    image: Image.Image,
    text: str,
    position: str,
    safe_zone: str,
) -> Image.Image:
    """
    Render authentic blocky white 5x7 VCR/camcorder On-Screen Display characters
    with a solid 1-block dark video border directly into the image before VHS
    chroma/luma filtering so it blends organically into the analog signal.
    """
    cleaned = text.strip().upper()
    if not cleaned:
        return image

    width, height = image.size
    left_safe, top_safe, right_safe, bottom_safe = _compute_safe_margins(width, height, safe_zone)

    # Pixel block size scales cleanly with vertical TV resolution (~480i feel)
    cell = max(2, int(round(height / 155.0)))
    glyph_w = 5 * cell
    glyph_h = 7 * cell
    advance = 6 * cell
    total_w = max(glyph_w, len(cleaned) * advance - cell)

    if "right" in position:
        origin_x = max(left_safe, right_safe - total_w)
    else:
        origin_x = left_safe

    if "bottom" in position:
        origin_y = max(top_safe, bottom_safe - glyph_h)
    else:
        origin_y = top_safe

    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    outline_pad = max(1, cell // 2)

    # Pass 1: Hard dark NTSC video keyer border around every lit phosphor cell
    cursor_x = origin_x
    for ch in cleaned:
        rows = VCR_OSD_GLYPHS.get(ch, VCR_OSD_GLYPHS[" "])
        for r_idx, row_bits in enumerate(rows):
            for c_idx, bit in enumerate(row_bits):
                if bit == "1":
                    x0 = cursor_x + c_idx * cell
                    y0 = origin_y + r_idx * cell
                    draw.rectangle(
                        (
                            x0 - outline_pad,
                            y0 - outline_pad,
                            x0 + cell + outline_pad - 1,
                            y0 + cell + outline_pad - 1,
                        ),
                        fill=(10, 10, 14, 225),
                    )
        cursor_x += advance

    # Pass 2: Crisp warm-white OSD character phosphor blocks
    cursor_x = origin_x
    for ch in cleaned:
        rows = VCR_OSD_GLYPHS.get(ch, VCR_OSD_GLYPHS[" "])
        for r_idx, row_bits in enumerate(rows):
            for c_idx, bit in enumerate(row_bits):
                if bit == "1":
                    x0 = cursor_x + c_idx * cell
                    y0 = origin_y + r_idx * cell
                    draw.rectangle(
                        (x0, y0, x0 + cell - 1, y0 + cell - 1),
                        fill=(244, 246, 248, 245),
                    )
        cursor_x += advance

    return Image.alpha_composite(image.convert("RGBA"), overlay).convert("RGB")


def _load_broadcast_chyron_font(pixel_size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    """
    Load a clean bold sans-serif broadcast font (Helvetica Bold / Arial Bold /
    DejaVu Sans Bold) across macOS, Linux, and Windows, falling back gracefully.
    """
    candidates = [
        "/System/Library/Fonts/Helvetica.ttc",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/Library/Fonts/Arial Bold.ttf",
        "C:\\Windows\\Fonts\\arialbd.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    ]
    for path in candidates:
        if os.path.isfile(path):
            try:
                # Index 1 in Helvetica.ttc is Helvetica Bold on macOS; fallback to index 0
                if path.endswith(".ttc"):
                    try:
                        return ImageFont.truetype(path, pixel_size, index=1)
                    except Exception:
                        return ImageFont.truetype(path, pixel_size, index=0)
                return ImageFont.truetype(path, pixel_size)
            except Exception:
                continue
    return ImageFont.load_default()


def draw_music_video_chyron(
    image: Image.Image,
    chyron_spec: str,
    safe_zone: str,
) -> Image.Image:
    """
    Render a classic 1987 cable music-television lower-third credit block
    (`Artist|"Song Title"|Album|Record Label`, separated by `|`) in the
    bottom-left Title-Safe corner—100% copyright-safe with zero TV network logos.
    """
    lines = [part.strip() for part in chyron_spec.split("|") if part.strip()]
    if not lines:
        return image

    width, height = image.size
    left_safe, _, _, bottom_safe = _compute_safe_margins(width, height, safe_zone)

    font_px = max(15, int(round(height * 0.031)))
    font = _load_broadcast_chyron_font(font_px)
    line_step = int(round(font_px * 1.24))
    block_h = line_step * len(lines)
    start_y = max(font_px, bottom_safe - block_h)

    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    shadow_off = max(2, int(round(font_px * 0.09)))

    for idx, line in enumerate(lines):
        y = start_y + idx * line_step
        # Classic analog broadcast character-generator hard drop shadow + thin outline
        for ox, oy in (
            (-1, 0),
            (1, 0),
            (0, -1),
            (0, 1),
            (shadow_off, shadow_off),
            (shadow_off + 1, shadow_off + 1),
        ):
            draw.text((left_safe + ox, y + oy), line, font=font, fill=(8, 8, 12, 232))
        draw.text((left_safe, y), line, font=font, fill=(246, 246, 242, 246))

    return Image.alpha_composite(image.convert("RGBA"), overlay).convert("RGB")


# ==============================================================================
# SECTION 5: HELICAL-SCAN NTSC VHS SIGNAL PIPELINE (`YCbCr`)
# ==============================================================================
def build_vhs_noise_fields(
    width: int,
    height: int,
    tape_name: str,
    noise_mult: float,
) -> Optional[Tuple[Image.Image, Image.Image, Image.Image]]:
    """
    Precompute one shared `(luma_snow, chroma_snow_cb, chroma_snow_cr)` noise
    tuple so multi-phase frames (`--three-phase`) share bit-identical analog
    tape grain across Phase 1 (`PLAY ▶` + Chyron), Phase 2 (Chyron only), and
    Phase 3 (Clean VHS) with zero background flicker during crossfades!
    """
    prof = TAPE_PROFILES[tape_name]
    base_sigma = float(prof["noise_sigma"]) * max(0.0, noise_mult)  # type: ignore[arg-type]
    if base_sigma <= 0.5:
        return None
    nw = max(48, int(width * 0.42))
    nh = max(48, int(height * 0.88))
    luma_snow = Image.effect_noise((nw, nh), base_sigma).resize(
        (width, height), Image.Resampling.BILINEAR
    )
    chroma_snow_cb = Image.effect_noise(
        (max(32, nw // 3), max(32, nh // 2)), base_sigma * 0.85
    ).resize((width, height), Image.Resampling.BILINEAR)
    chroma_snow_cr = Image.effect_noise(
        (max(32, nw // 3), max(32, nh // 2)), base_sigma * 0.85
    ).resize((width, height), Image.Resampling.BILINEAR)
    return (luma_snow, chroma_snow_cb, chroma_snow_cr)


def apply_vhs_signal_pipeline(
    image: Image.Image,
    tape_name: str,
    chroma_bleed: float,
    scanlines_mult: float,
    noise_mult: float,
    dropouts_override: Optional[int],
    head_switch_override: Optional[bool],
    seed_key: str,
    shared_noise: Optional[Tuple[Image.Image, Image.Image, Image.Image]] = None,
) -> Image.Image:
    """
    Process an RGB frame through authentic NTSC helical-scan VHS composite
    physics using separate `Y` (Luma) and `Cb/Cr` (Color-Under Chroma) paths.
    """
    prof = TAPE_PROFILES[tape_name]
    width, height = image.size

    # Pre-boost composite chroma gain slightly before tape subsampling
    sat_gain = float(prof["saturation"])  # type: ignore[arg-type]
    pre_rgb = ImageEnhance.Color(image.convert("RGB")).enhance(sat_gain)

    # Split into NTSC/Rec.601 YCbCr channels!
    y_ch, cb_ch, cr_ch = pre_rgb.convert("YCbCr").split()

    # 1. LUMA (`Y`) BANDWIDTH & HORIZONTAL COMPOSITE RF RINGING HALO:
    #    Downsample horizontally to ~180-250 TV lines and restore, then add a
    #    slight horizontal high-pass overshoot shifted +2px right (classic VHS edge halo!).
    tvl_scale = float(prof["luma_tvl_scale"])  # type: ignore[arg-type]
    luma_w = max(64, int(round(width * tvl_scale)))
    y_bandlimited = y_ch.resize((luma_w, height), Image.Resampling.BILINEAR).resize(
        (width, height), Image.Resampling.BICUBIC
    )

    rf_ringing = float(prof["rf_ringing"])  # type: ignore[arg-type]
    if rf_ringing > 0.01:
        # Horizontal edge detail = y_bandlimited minus a wider horizontal blur
        wide_blur = y_bandlimited.resize(
            (max(32, int(luma_w * 0.55)), height), Image.Resampling.BILINEAR
        ).resize((width, height), Image.Resampling.BILINEAR)
        ring_shift = max(1, int(round(width * 0.0018)))
        shifted_blur = ImageChops.offset(wide_blur, ring_shift, 0)
        # Unsharp composite overshoot blend
        y_sharpened = ImageChops.add(
            y_bandlimited,
            ImageChops.subtract(y_bandlimited, shifted_blur),
            scale=1.0 / max(0.15, rf_ringing),
            offset=0,
        )
        y_final = Image.blend(y_bandlimited, y_sharpened, min(0.65, rf_ringing))
    else:
        y_final = y_bandlimited

    # 2. COLOR-UNDER CHROMA (`Cb` & `Cr`) LOW-BANDWIDTH SMEAR & DELAY:
    #    VHS records color at 629 kHz (~40 TV lines horizontally vs ~240 TVL luma!).
    eff_bleed = max(0.0, chroma_bleed)
    if eff_bleed > 0.01:
        down_x = max(1.5, float(prof["chroma_down_x"]) * eff_bleed)  # type: ignore[arg-type]
        down_y = max(1.0, float(prof["chroma_down_y"]) * (0.65 + 0.35 * eff_bleed))  # type: ignore[arg-type]
        cw = max(24, int(round(width / down_x)))
        ch = max(24, int(round(height / down_y)))
        shift_px = int(round(width * float(prof["chroma_shift_ratio"]) * eff_bleed))  # type: ignore[arg-type]

        cb_low = cb_ch.resize((cw, ch), Image.Resampling.BILINEAR).resize(
            (width, height), Image.Resampling.BICUBIC
        )
        cr_low = cr_ch.resize((cw, ch), Image.Resampling.BILINEAR).resize(
            (width, height), Image.Resampling.BICUBIC
        )
        if shift_px != 0:
            cb_low = ImageChops.offset(cb_low, shift_px, 0)
            cr_low = ImageChops.offset(cr_low, shift_px, 0)
            # Clamp wrapped left edge cleanly from original edge pixel
            cb_low.paste(cb_ch.crop((0, 0, abs(shift_px) + 1, height)), (0, 0))
            cr_low.paste(cr_ch.crop((0, 0, abs(shift_px) + 1, height)), (0, 0))
    else:
        cb_low, cr_low = cb_ch, cr_ch

    # 3. ANALOG MAGNETIC TAPE LUMA + CHROMA NOISE:
    noise_pack = (
        shared_noise
        if shared_noise is not None
        else build_vhs_noise_fields(width, height, tape_name, noise_mult)
    )
    if noise_pack is not None:
        luma_snow, chroma_snow_cb, chroma_snow_cr = noise_pack
        y_final = Image.blend(y_final, ImageChops.soft_light(y_final, luma_snow), 0.52)
        cb_low = Image.blend(cb_low, ImageChops.soft_light(cb_low, chroma_snow_cb), 0.35)
        cr_low = Image.blend(cr_low, ImageChops.soft_light(cr_low, chroma_snow_cr), 0.35)

    # Recombine YCbCr -> RGB!
    rgb = Image.merge("YCbCr", (y_final, cb_low, cr_low)).convert("RGB")

    # 4. NORTH AMERICAN NTSC 7.5 IRE BLACK PEDESTAL & CRT PHOSPHOR ROLL-OFF:
    ped = prof["black_pedestal"]  # type: ignore[assignment]
    ceil = prof["white_ceil"]  # type: ignore[assignment]
    r_c, g_c, b_c = rgb.split()
    r_c = r_c.point(lambda v: int(round(ped[0] + (v / 255.0) * (ceil[0] - ped[0]))))
    g_c = g_c.point(lambda v: int(round(ped[1] + (v / 255.0) * (ceil[1] - ped[1]))))
    b_c = b_c.point(lambda v: int(round(ped[2] + (v / 255.0) * (ceil[2] - ped[2]))))
    rgb = Image.merge("RGB", (r_c, g_c, b_c))

    # 5. DETERMINISTIC MAGNETIC OXIDE DROPOUTS & HEAD-SWITCHING BAND:
    seed_int = int(hashlib.sha256(seed_key.encode("utf-8")).hexdigest()[:12], 16)
    rng = random.Random(seed_int)

    num_dropouts = (
        dropouts_override
        if dropouts_override is not None
        else int(prof["default_dropouts"])  # type: ignore[arg-type]
    )
    if num_dropouts > 0:
        drop_layer = Image.new("RGBA", (width, height), (0, 0, 0, 0))
        d_draw = ImageDraw.Draw(drop_layer)
        line_h = max(1, int(round(height / 480.0)))
        for _ in range(num_dropouts):
            # Real VHS edge-track oxide wear clusters near top (5..22%) and bottom (75..93%)
            # of the helical track—keeping dropouts clear of characters' eyes and mouths!
            if rng.random() < 0.45:
                dy = rng.randint(int(height * 0.05), int(height * 0.22))
            else:
                dy = rng.randint(int(height * 0.75), int(height * 0.93))
            dx = rng.randint(int(width * 0.04), int(width * 0.78))
            dw = rng.randint(int(width * 0.025), int(width * 0.14))
            alpha = rng.randint(95, 175)
            # Bright RF dropout flash followed immediately on the right by dark compensator shadow
            d_draw.rectangle((dx, dy, dx + dw, dy + line_h), fill=(242, 240, 246, alpha))
            d_draw.rectangle(
                (dx + dw + 1, dy, min(width - 1, dx + int(dw * 1.45)), dy + line_h),
                fill=(18, 16, 22, int(alpha * 0.7)),
            )
        drop_layer = drop_layer.filter(ImageFilter.GaussianBlur(radius=0.55))
        rgb = Image.alpha_composite(rgb.convert("RGBA"), drop_layer).convert("RGB")

    use_head_switch = (
        head_switch_override
        if head_switch_override is not None
        else bool(prof["default_head_switch"])
    )
    if use_head_switch:
        # Bottom ~1.6% rotary drum head-switching horizontal skew & RF static line
        band_h = max(6, int(round(height * 0.016)))
        y_start = height - band_h
        for row_idx in range(band_h):
            y_pos = y_start + row_idx
            frac = 1.0 - (row_idx / max(1.0, float(band_h)))
            skew = int(round((width * 0.009) * frac * (1 if row_idx % 2 == 0 else 0.6)))
            strip = rgb.crop((0, y_pos, width, y_pos + 1))
            strip = ImageChops.offset(strip, skew, 0)
            rgb.paste(strip, (0, y_pos))
        hs_overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
        hs_draw = ImageDraw.Draw(hs_overlay)
        hs_draw.line((0, y_start, width, y_start), fill=(235, 232, 242, 115), width=max(1, height // 540))
        rgb = Image.alpha_composite(rgb.convert("RGBA"), hs_overlay).convert("RGB")

    # 6. SUBTLE 480i CRT SCANLINE APERTURE MODULATION:
    scan_alpha = float(prof["scanline_alpha"]) * max(0.0, scanlines_mult)  # type: ignore[arg-type]
    if scan_alpha > 0.005:
        # Scale scanline pitch nicely so 1080p frames simulate ~480 visible CRT lines (~2.25px pair)
        pair_h = max(2, int(round(height / 360.0)))
        stripe = Image.new("L", (1, height), 255)
        s_px = stripe.load()
        dark_val = max(140, min(254, int(round(255 * (1.0 - min(0.32, scan_alpha))))))
        for y in range(height):
            if (y // max(1, pair_h // 2)) % 2 == 1:
                s_px[0, y] = dark_val
        scan_mask = stripe.resize((width, height), Image.Resampling.NEAREST).filter(
            ImageFilter.GaussianBlur(radius=0.35)
        )
        scan_rgb = Image.merge("RGB", (scan_mask, scan_mask, scan_mask))
        rgb = ImageChops.multiply(rgb, scan_rgb)

    return rgb


# ==============================================================================
# SECTION 6: CLI DRIVER (SINGLE PHOTO OR BATCH DIRECTORY)
# ==============================================================================
def iter_image_files(directory: str) -> Iterable[str]:
    """Yield sorted image file paths (`.jpg`, `.jpeg`, `.png`, `.webp`) in `directory`."""
    valid_exts = {".jpg", ".jpeg", ".png", ".webp"}
    for entry in sorted(os.listdir(directory)):
        full_path = os.path.join(directory, entry)
        if os.path.isfile(full_path) and os.path.splitext(entry)[1].lower() in valid_exts:
            yield full_path


def _save_developed_image(developed: Image.Image, output_path: str, quality: int) -> None:
    """Write a developed RGB Pillow image to JPEG, WebP, or PNG."""
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    ext = os.path.splitext(output_path)[1].lower()
    if ext in (".jpg", ".jpeg"):
        developed.save(output_path, format="JPEG", quality=quality, subsampling=0, optimize=True)
    elif ext == ".webp":
        developed.save(output_path, format="WEBP", quality=quality)
    else:
        developed.save(output_path)


def process_single_file(
    input_path: str,
    output_path: str,
    args: argparse.Namespace,
    three_phase: bool = False,
) -> List[str]:
    """
    Open `input_path`, run Pan & Scan + pre-tape OSD/chyron + VHS pipeline, and save.

    When `three_phase=True` (our canonical Story Cinema VHS opening standard!):
      1. `<stem>-p1-play-chyron<ext>`: Phase 1 — `PLAY ▶` OSD + Lower-Third Chyron
      2. `<stem>-p2-chyron<ext>`:      Phase 2 — Lose `PLAY ▶`, keep Lower-Third Chyron
      3. `<stem><ext>` (`output_path`): Phase 3 — Lose both `PLAY ▶` and Chyron (clean VHS)
    All 3 phases share the exact same precomputed analog noise fields so background
    pixels stay bit-for-bit stable as overlays wink off!
    """
    prof = TAPE_PROFILES[args.tape]
    pedestal = prof["black_pedestal"]  # type: ignore[assignment]
    seed_key = args.seed or os.path.basename(input_path)

    with Image.open(input_path) as src_img:
        base_cropped = apply_aspect_pan_and_scan(
            src_img.convert("RGB"),
            aspect_mode=args.aspect,
            pan_x_arg=args.pan_x,
            pedestal_rgb=pedestal,
        )

    effective_safe = "16:9" if args.aspect == "4:3" else args.safe_zone
    w, h = base_cropped.size
    shared_noise = build_vhs_noise_fields(w, h, args.tape, args.noise)

    if three_phase:
        osd_label = args.osd or "PLAY ▶"
        stem, ext = os.path.splitext(output_path)
        p1_path = f"{stem}-p1-play-chyron{ext}"
        p2_path = f"{stem}-p2-chyron{ext}"
        p3_path = output_path

        # Phase 1: PLAY ▶ + (optional date) + Chyron
        w1 = draw_vcr_block_osd(base_cropped, osd_label, args.osd_position, effective_safe)
        if args.date:
            w1 = draw_vcr_block_osd(w1, args.date, args.date_position, effective_safe)
        if args.chyron:
            w1 = draw_music_video_chyron(w1, args.chyron, effective_safe)
        d1 = apply_vhs_signal_pipeline(
            w1, args.tape, args.chroma_bleed, args.scanlines, args.noise,
            args.dropouts, args.head_switch, seed_key, shared_noise=shared_noise,
        )
        _save_developed_image(d1, p1_path, args.quality)

        # Phase 2: Lose PLAY ▶, keep Chyron (+ optional date)
        w2 = base_cropped.copy()
        if args.date:
            w2 = draw_vcr_block_osd(w2, args.date, args.date_position, effective_safe)
        if args.chyron:
            w2 = draw_music_video_chyron(w2, args.chyron, effective_safe)
        d2 = apply_vhs_signal_pipeline(
            w2, args.tape, args.chroma_bleed, args.scanlines, args.noise,
            args.dropouts, args.head_switch, seed_key, shared_noise=shared_noise,
        )
        _save_developed_image(d2, p2_path, args.quality)

        # Phase 3: Lose both PLAY ▶ and Chyron (clean VHS base)
        w3 = base_cropped.copy()
        if args.date:
            w3 = draw_vcr_block_osd(w3, args.date, args.date_position, effective_safe)
        d3 = apply_vhs_signal_pipeline(
            w3, args.tape, args.chroma_bleed, args.scanlines, args.noise,
            args.dropouts, args.head_switch, seed_key, shared_noise=shared_noise,
        )
        _save_developed_image(d3, p3_path, args.quality)
        return [p1_path, p2_path, p3_path]

    working = base_cropped
    if args.osd:
        working = draw_vcr_block_osd(working, args.osd, args.osd_position, effective_safe)
    if args.date:
        working = draw_vcr_block_osd(working, args.date, args.date_position, effective_safe)
    if args.chyron:
        working = draw_music_video_chyron(working, args.chyron, effective_safe)

    developed = apply_vhs_signal_pipeline(
        working,
        tape_name=args.tape,
        chroma_bleed=args.chroma_bleed,
        scanlines_mult=args.scanlines,
        noise_mult=args.noise,
        dropouts_override=args.dropouts,
        head_switch_override=args.head_switch,
        seed_key=seed_key,
        shared_noise=shared_noise,
    )
    _save_developed_image(developed, output_path, args.quality)
    return [output_path]


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    """Parse CLI arguments for single-photo or batch-directory VHS emulation."""
    parser = argparse.ArgumentParser(
        description="Develop any image (or directory of images) through an authentic 1980s/1990s NTSC VHS helical-scan composite pipeline, with optional 4:3 Pan & Scan, VCR OSD, and music-TV lower-third chyrons."
    )
    parser.add_argument("--input", "-i", help="Single input image path (.jpg, .png, .webp).")
    parser.add_argument("--output", "-o", help="Single output image path.")
    parser.add_argument("--input-dir", help="Batch mode: directory of input images.")
    parser.add_argument("--output-dir", help="Batch mode: directory for VHS output images.")
    parser.add_argument("--suffix", default="", help="Optional filename suffix in batch mode.")
    parser.add_argument(
        "--tape",
        choices=sorted(TAPE_PROFILES.keys()),
        default="broadcast-1987",
        help="Analog tape generation preset (default: broadcast-1987).",
    )
    parser.add_argument(
        "--aspect",
        choices=["keep", "4:3", "4:3-pillarbox"],
        default="keep",
        help="Optional 4:3 Pan & Scan conversion (default: keep).",
    )
    parser.add_argument(
        "--pan-x",
        default="auto",
        help="Horizontal Pan & Scan anchor when --aspect is 4:3: 'auto' or 0.0..1.0 (default: auto).",
    )
    parser.add_argument(
        "--safe-zone",
        choices=["4:3", "16:9"],
        default="4:3",
        help="Title-safe margin for OSD/chyron overlays on widescreen frames (default: 4:3).",
    )
    parser.add_argument(
        "--osd",
        default=None,
        help="Optional blocky white 5x7 VCR On-Screen Display text (e.g. 'PLAY ▶' or 'SP').",
    )
    parser.add_argument(
        "--osd-position",
        choices=["top-left", "top-right", "bottom-left", "bottom-right"],
        default="top-left",
        help="Corner placement for --osd (default: top-left).",
    )
    parser.add_argument(
        "--date",
        default=None,
        help="Optional blocky white VCR/camcorder date OSD (e.g. 'DEC 25 1990').",
    )
    parser.add_argument(
        "--date-position",
        choices=["top-left", "top-right", "bottom-left", "bottom-right"],
        default="bottom-right",
        help="Corner placement for --date (default: bottom-right).",
    )
    parser.add_argument(
        "--chyron",
        default=None,
        help="Optional 1980s cable music-video lower-third credit block separated by '|' (e.g. 'Artist|\"Song\"|Album|Label').",
    )
    parser.add_argument(
        "--three-phase",
        action="store_true",
        help="Canonical 3-phase VHS intro: emits Phase 1 (-p1-play-chyron: PLAY ▶ + Chyron), Phase 2 (-p2-chyron: Chyron only), and Phase 3 (base filename: clean VHS) with shared grain. In --input-dir batch mode, applies 3-phase intro to the first plate and clean VHS to remaining plates.",
    )
    parser.add_argument("--chroma-bleed", type=float, default=1.0, help="Color-under bleed multiplier 0.0..2.0.")
    parser.add_argument("--scanlines", type=float, default=1.0, help="480i CRT scanline multiplier 0.0..2.0.")
    parser.add_argument("--noise", type=float, default=1.0, help="Magnetic tape noise multiplier 0.0..2.0.")
    parser.add_argument("--dropouts", type=int, default=None, help="Override magnetic oxide dropout count.")
    hs_group = parser.add_mutually_exclusive_group()
    hs_group.add_argument("--head-switch", dest="head_switch", action="store_true", help="Enable bottom rotary head-switching band.")
    hs_group.add_argument("--no-head-switch", dest="head_switch", action="store_false", help="Disable bottom rotary head-switching band.")
    parser.set_defaults(head_switch=None)
    parser.add_argument("--quality", type=int, default=92, help="JPEG/WebP quality 1-100 (default: 92).")
    parser.add_argument("--seed", default=None, help="Optional deterministic seed string.")
    return parser.parse_args(argv)


def main() -> int:
    """Validate CLI options and execute single-image or directory-batch VHS emulation."""
    args = parse_args()
    single_mode = bool(args.input or args.output)
    batch_mode = bool(args.input_dir or args.output_dir)

    if single_mode and batch_mode:
        print("Error: Use either --input/--output OR --input-dir/--output-dir, not both.", file=sys.stderr)
        return 1

    if single_mode:
        if not (args.input and args.output):
            print("Error: Both --input and --output are required in single-photo mode.", file=sys.stderr)
            return 1
        if not os.path.isfile(args.input):
            print(f"Error: Input file not found: {args.input}", file=sys.stderr)
            return 1
        written = process_single_file(args.input, args.output, args, three_phase=args.three_phase)
        for p in written:
            print(f"Developed VHS frame ({args.tape}, aspect={args.aspect}): {p}")
        return 0

    if batch_mode:
        if not (args.input_dir and args.output_dir):
            print("Error: Both --input-dir and --output-dir are required in batch mode.", file=sys.stderr)
            return 1
        if not os.path.isdir(args.input_dir):
            print(f"Error: Input directory not found: {args.input_dir}", file=sys.stderr)
            return 1

        files = list(iter_image_files(args.input_dir))
        if not files:
            print(f"Error: No .jpg/.png/.webp images found in: {args.input_dir}", file=sys.stderr)
            return 1

        total_written = 0
        for idx, src_path in enumerate(files):
            stem, ext = os.path.splitext(os.path.basename(src_path))
            dst_path = os.path.join(args.output_dir, f"{stem}{args.suffix}{ext}")
            if args.three_phase and idx == 0:
                written = process_single_file(src_path, dst_path, args, three_phase=True)
            elif args.three_phase and idx > 0:
                # Subsequent plates in --three-phase batch mode stay clean VHS (no PLAY ▶ or chyron)
                clean_args = argparse.Namespace(**vars(args))
                clean_args.osd = None
                clean_args.chyron = None
                written = process_single_file(src_path, dst_path, clean_args, three_phase=False)
            else:
                written = process_single_file(src_path, dst_path, args, three_phase=False)
            total_written += len(written)
            for p in written:
                print(f"  [VHS {args.tape} {args.aspect}] {os.path.basename(src_path)} -> {p}")

        print(f"Completed VHS batch development ({total_written} frames) -> {args.output_dir}")
        return 0

    print("Error: Specify --input/--output or --input-dir/--output-dir (run with --help for examples).", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
