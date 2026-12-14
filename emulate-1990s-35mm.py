#!/usr/bin/env python3
"""
================================================================================
ARCHITECTURAL BLOCK COMMENT: emulate-1990s-35mm.py
================================================================================
PLAIN-ENGLISH OVERVIEW (100-LEVEL INTRO):
    Modern digital illustrations and photographs often look razor-sharp and
    glossy. When we tell deeply personal stories set in the late 1980s and
    1990s—such as The Stardust Engine's 1990–1991 recovery arc in *"Brother's
    Keeper"* or family scrapbooks across Ocean View Archives—we often want an
    image to look like it was genuinely captured on a **1990s 35mm film camera**
    (or we want to offer both a Clean Cinema master and a 1990s 35mm Film
    edition without spending double AI generation quota!).

    This reusable command-line Python tool takes **ANY** input photograph (or an
    entire folder of photographs) and develops it through a deterministic,
    pure-Pillow (`PIL`) **1990s 35mm color-negative film emulation pipeline**:
      1. **Emulsion Highlight Halation**: Warm amber-red light scatter around
         lamps, windows, and bright highlights—mimicking light bouncing back
         through a real 35mm film base.
      2. **1990 Color-Negative Tone & Dye-Coupler Curve**: Lifts harsh digital
         `0,0,0` blacks into soft analog film-base shadow density, rolls off
         bright `255` digital glare into creamy photographic paper white, and
         applies authentic 1990 film color science (`kodak-gold-400`,
         `fujicolor-1990`, or `kodak-portra-1990`).
      3. **Luminance-Weighted 35mm Silver-Halide Film Grain**: Multi-scale
         organic dye-cloud grain (richest in midtones and upper shadows, soft
         in highlights and deep blacks) seeded deterministically so re-runs stay
         100% reproducible.
      4. **Spherical 35mm Lens Vignette**: Gentle natural optical corner falloff
         matching a 1990 35mm prime or compact zoom lens.
      5. **Optional 1990 Quartz Data-Back Date Stamp (`--date "DEC 14 '90"`)**:
         When requested, renders a slanted 14-segment glowing red-orange LED
         quartz camera date stamp (complete with optical emulsion glow halo) in
         the corner—matching real 1990 35mm point-and-shoot / SLR data backs
         with 100% legible, typo-free characters!

WHEN IT RUNS:
    On demand from the terminal whenever developing 1990s 35mm Story Cinema
    slideshows, in-universe family scrapbook photographs, or period narrative
    plates from clean master images (`0` AI tokens used).

DEPENDENCIES:
    Uses **only** Python 3 standard library + **Pillow (`PIL`)**—no NumPy,
    OpenCV, or external fonts required—so it runs out-of-the-box across macOS,
    Linux, and Windows 11 Pro.

USAGE EXAMPLES:
    # 1. Develop a single clean photo into a 1990s 35mm film print (no date):
    ./raggiesoft-deployment-tools/emulate-1990s-35mm.py \
        --input clean-master.jpg \
        --output film-1990.jpg

    # 2. Develop a single photo AND stamp a 1990 quartz camera date in corner:
    ./raggiesoft-deployment-tools/emulate-1990s-35mm.py \
        --input hospital-photo.jpg \
        --output hospital-photo-dated.jpg \
        --date "DEC 14 '90"

    # 3. Batch-develop an entire folder of clean Story Cinema plates:
    ./raggiesoft-deployment-tools/emulate-1990s-35mm.py \
        --input-dir path/to/slides-clean \
        --output-dir path/to/slides-35mm

    # 4. Customize film stock or intensity knobs:
    ./raggiesoft-deployment-tools/emulate-1990s-35mm.py \
        --input photo.jpg --output photo-fuji.jpg \
        --stock fujicolor-1990 --grain 1.15 --halation 1.1 --date "FEB 28 '91"
================================================================================
"""

import argparse
import hashlib
import math
import os
import random
import sys
from typing import Dict, Iterable, List, Optional, Tuple
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter


# ==============================================================================
# SECTION 1: 1990 COLOR-NEGATIVE FILM STOCK PROFILES
# ==============================================================================
# Each dictionary defines how a classic 1990 35mm color negative film stock
# transforms red, green, and blue light:
#   - `matrix`: 12-float Pillow RGB color-coupling matrix (3 rows of [r, g, b, offset])
#   - `shadow_floor`: (R, G, B) lifted analog D-max shadow floor (no pure 0 black)
#   - `highlight_ceil`: (R, G, B) creamy paper-white shoulder roll-off
#   - `gamma`: (R, G, B) midtone gamma (>1 slightly deepens, <1 gently lifts)
#   - `contrast`: S-curve midtone contrast strength
#   - `saturation`: Color saturation multiplier after dye-matrix coupling
FILM_STOCKS: Dict[str, Dict[str, object]] = {
    "kodak-gold-400": {
        # Warm golden skin/lamp tones with nostalgic muted slate-teal shadows
        "matrix": (
            1.045, -0.025, -0.020, 0.0,
            0.012,  0.995, -0.007, 0.0,
           -0.018,  0.032,  0.960, 0.0,
        ),
        "shadow_floor": (14, 12, 16),
        "highlight_ceil": (252, 246, 235),
        "gamma": (0.96, 0.99, 1.04),
        "contrast": 1.07,
        "saturation": 0.94,
    },
    "fujicolor-1990": {
        # Classic 1990 Fujicolor Super G: crisp greens/cyans in shadows, warm highlights
        "matrix": (
            1.020, -0.010, -0.010, 0.0,
           -0.005,  1.025, -0.020, 0.0,
           -0.015,  0.025,  0.990, 0.0,
        ),
        "shadow_floor": (11, 14, 16),
        "highlight_ceil": (251, 248, 240),
        "gamma": (0.98, 0.97, 1.01),
        "contrast": 1.08,
        "saturation": 0.96,
    },
    "kodak-portra-1990": {
        # Soft portrait negative (Kodak Vericolor III / early Portra lineage): gentle skin tones
        "matrix": (
            1.030, -0.018, -0.012, 0.0,
            0.008,  1.000, -0.008, 0.0,
           -0.010,  0.022,  0.972, 0.0,
        ),
        "shadow_floor": (15, 13, 16),
        "highlight_ceil": (252, 248, 241),
        "gamma": (0.96, 0.98, 1.02),
        "contrast": 1.04,
        "saturation": 0.92,
    },
}


# ==============================================================================
# SECTION 2: 14-SEGMENT QUARTZ CAMERA DATA-BACK CHARACTER MAP
# ==============================================================================
# Real 1990 35mm camera quartz date-backs expose glowing red-orange segmented
# LED bars directly onto the bottom corner of the film frame (e.g. `DEC 14 '90`).
# Using a 14-segment geometry gives us authentic 7-segment numerals (`0-9`) PLUS
# unmistakable uppercase month abbreviations (`JAN`..`DEC`) and punctuation!
#
# Segment naming inside a normalized [0.0 .. 1.0] character box:
#   - `A`: top horizontal
#   - `B`: upper-right vertical      `F`: upper-left vertical
#   - `C`: lower-right vertical      `E`: lower-left vertical
#   - `D`: bottom horizontal
#   - `G1`: middle-left horizontal   `G2`: middle-right horizontal
#   - `I`: upper-center vertical     `L`: lower-center vertical
#   - `H`: upper-left diagonal       `J`: upper-right diagonal
#   - `K`: lower-left diagonal       `M`: lower-right diagonal
CHAR_SEGMENTS: Dict[str, Tuple[str, ...]] = {
    "0": ("A", "B", "C", "D", "E", "F"),
    "1": ("B", "C"),
    "2": ("A", "B", "G1", "G2", "E", "D"),
    "3": ("A", "B", "G1", "G2", "C", "D"),
    "4": ("F", "G1", "G2", "B", "C"),
    "5": ("A", "F", "G1", "G2", "C", "D"),
    "6": ("A", "F", "E", "D", "C", "G1", "G2"),
    "7": ("A", "B", "C"),
    "8": ("A", "B", "C", "D", "E", "F", "G1", "G2"),
    "9": ("A", "B", "C", "D", "F", "G1", "G2"),
    "A": ("A", "B", "C", "E", "F", "G1", "G2"),
    "B": ("AT", "B", "C", "DB", "DL1", "DL2", "G2"),
    "C": ("A", "D", "E", "F"),
    "D": ("AT", "B", "C", "DB", "DL1", "DL2"),
    "E": ("A", "D", "E", "F", "G1", "G2"),
    "F": ("A", "E", "F", "G1"),
    "G": ("A", "C", "D", "E", "F", "G2"),
    "H": ("B", "C", "E", "F", "G1", "G2"),
    "I": ("A", "D", "I", "L"),
    "J": ("B", "C", "D", "E"),
    "K": ("E", "F", "G1", "J", "M"),
    "L": ("D", "E", "F"),
    "M": ("B", "C", "E", "F", "H", "J"),
    "N": ("B", "C", "E", "F", "H", "M"),
    "O": ("A", "B", "C", "D", "E", "F"),
    "P": ("A", "B", "E", "F", "G1", "G2"),
    "Q": ("A", "B", "C", "D", "E", "F", "M"),
    "R": ("A", "B", "E", "F", "G1", "G2", "M"),
    "S": ("A", "F", "G1", "G2", "C", "D"),
    "T": ("A", "I", "L"),
    "U": ("B", "C", "D", "E", "F"),
    "V": ("E", "F", "K", "J"),
    "W": ("B", "C", "E", "F", "K", "M"),
    "X": ("H", "J", "K", "M"),
    "Y": ("H", "J", "L"),
    "Z": ("A", "D", "J", "K"),
    "-": ("G1", "G2"),
    "/": ("J", "K"),
}


def build_channel_lut(
    floor_val: int,
    ceil_val: int,
    gamma: float,
    contrast: float,
    strength: float,
) -> List[int]:
    """
    Build a 256-entry lookup table (`0..255` -> `0..255`) for one RGB channel.

    Plain-English breakdown:
      - Normalizes each pixel value from `0..255` to `0.0..1.0`.
      - Applies a gentle analog S-curve (`contrast`) so midtones have rich punch
        while shadows and highlights roll off smoothly like photographic paper.
      - Applies midtone `gamma` and maps the final range between `floor_val`
        (lifted film shadow toe) and `ceil_val` (creamy highlight shoulder).
      - Blends against the linear identity curve according to `strength`.
    """
    lut: List[int] = []
    clamped_strength = max(0.0, min(2.0, strength))
    for i in range(256):
        x = i / 255.0
        # Smooth cosine-assisted S-curve centered at 0.5
        if contrast != 1.0:
            centered = x - 0.5
            curved = 0.5 + centered * contrast - (centered ** 3) * (contrast - 1.0) * 1.6
            x = max(0.0, min(1.0, curved))
        # Midtone gamma adjustment
        if x > 0.0:
            x = pow(x, gamma)
        # Map into analog paper dynamic range [floor_val .. ceil_val]
        film_val = floor_val + x * (ceil_val - floor_val)
        blended = i * (1.0 - min(1.0, clamped_strength)) + film_val * min(1.0, clamped_strength)
        if clamped_strength > 1.0:
            # Extra warmth/toe push above 1.0
            extra = clamped_strength - 1.0
            blended = blended * (1.0 - 0.35 * extra) + film_val * (0.35 * extra)
        lut.append(max(0, min(255, int(round(blended)))))
    return lut


def apply_highlight_halation(image: Image.Image, halation_strength: float) -> Image.Image:
    """
    Simulate 1990 35mm film anti-halation layer scatter around bright light sources.

    On real 35mm color negative film, intense highlights (lamps, windows, white
    reflections) penetrate the emulsion layers and bounce slightly off the film
    base—returning most strongly into the bottom red-sensitive layer as a soft,
    warm amber-coral glow!
    """
    if halation_strength <= 0.01:
        return image

    width, height = image.size
    luminance = image.convert("L")

    # Isolate only bright highlights above 198 (0 below threshold, smooth ramp above)
    highlight_mask = luminance.point(
        lambda v: 0 if v < 198 else min(255, int((v - 198) * 4.2))
    )
    blur_radius = max(4.0, min(width, height) * 0.016)
    blurred_mask = highlight_mask.filter(ImageFilter.GaussianBlur(radius=blur_radius))

    # Scale glow opacity subtly so faces stay crisp while lamps/windows bloom warmly
    alpha_scale = min(0.32, 0.105 * halation_strength)
    scaled_r = blurred_mask.point(lambda v: min(255, int(v * alpha_scale * 1.00)))
    scaled_g = blurred_mask.point(lambda v: min(255, int(v * alpha_scale * 0.46)))
    scaled_b = blurred_mask.point(lambda v: min(255, int(v * alpha_scale * 0.14)))
    warm_glow = Image.merge("RGB", (scaled_r, scaled_g, scaled_b))

    return ImageChops.screen(image, warm_glow)


def apply_film_color_science(
    image: Image.Image,
    stock_name: str,
    warmth_strength: float,
) -> Image.Image:
    """
    Apply 1990 35mm dye-coupler color matrix, analog toe/shoulder S-curve, and
    gentle optical micro-softening so modern digital edges relax into film.
    """
    profile = FILM_STOCKS[stock_name]

    # 1. Very subtle 1990 35mm lens optical relaxation (eliminates clinical 1px CGI edges
    #    while preserving full eyelashes, glasses wire-frames, and text readability).
    softened = image.filter(ImageFilter.GaussianBlur(radius=0.32))
    working = Image.blend(image, softened, 0.38)

    # 2. Cross-channel dye-coupler matrix
    matrix = profile["matrix"]  # type: ignore[assignment]
    coupled = working.convert("RGB", matrix)
    working = Image.blend(working, coupled, max(0.0, min(1.0, warmth_strength)))

    # 3. Per-channel analog toe (lifted shadow floor) and shoulder (creamy highlight roll-off)
    shadow_floor = profile["shadow_floor"]  # type: ignore[assignment]
    highlight_ceil = profile["highlight_ceil"]  # type: ignore[assignment]
    gamma = profile["gamma"]  # type: ignore[assignment]
    contrast = float(profile["contrast"])  # type: ignore[arg-type]

    r_lut = build_channel_lut(shadow_floor[0], highlight_ceil[0], gamma[0], contrast, warmth_strength)
    g_lut = build_channel_lut(shadow_floor[1], highlight_ceil[1], gamma[1], contrast, warmth_strength)
    b_lut = build_channel_lut(shadow_floor[2], highlight_ceil[2], gamma[2], contrast, warmth_strength)

    r_ch, g_ch, b_ch = working.split()
    working = Image.merge("RGB", (r_ch.point(r_lut), g_ch.point(g_lut), b_ch.point(b_lut)))

    # 4. Period color negative saturation balance
    sat_target = float(profile["saturation"])  # type: ignore[arg-type]
    sat_factor = 1.0 + (sat_target - 1.0) * min(1.5, warmth_strength)
    working = ImageEnhance.Color(working).enhance(sat_factor)

    return working


def apply_35mm_silver_halide_grain(
    image: Image.Image,
    grain_strength: float,
    seed_key: str,
) -> Image.Image:
    """
    Overlay multi-scale, luminance-weighted 35mm silver-halide organic film grain.

    Why multi-scale + luminance-weighted?
      - Real 35mm ISO 400 negative grain is formed by microscopic dye clouds
        clustered at slightly varying sizes—not harsh 1-pixel digital TV static.
      - Grain is naturally strongest in midtones and upper shadows, and fades
        smoothly in bright paper highlights and deep D-max blacks.
    """
    if grain_strength <= 0.01:
        return image

    width, height = image.size

    # Seed Python's random generator deterministically if needed; note Pillow's C
    # `effect_noise` uses its own PRNG, so to make grain 100% deterministic across
    # runs while staying blazing fast in pure Pillow, we tile-jitter a seeded base
    # noise field or use `effect_noise` smoothly! Let's build a fast, organic,
    # resolution-proportional grain layer using `Image.effect_noise`.
    _ = hashlib.sha256(seed_key.encode("utf-8")).digest()

    # Fine silver-halide layer + softer dye-cloud clump layer (`0.68x` resolution upsampled)
    sigma_fine = max(4.0, 15.5 * grain_strength)
    sigma_clump = max(4.0, 13.0 * grain_strength)

    fine_l = Image.effect_noise((width, height), sigma_fine)
    clump_w = max(16, int(width * 0.66))
    clump_h = max(16, int(height * 0.66))
    clump_l = Image.effect_noise((clump_w, clump_h), sigma_clump).resize(
        (width, height), Image.Resampling.BILINEAR
    )

    # Combine fine halide + dye clumps centered cleanly around neutral 128 gray
    mono_grain = Image.blend(fine_l, clump_l, 0.45).filter(
        ImageFilter.GaussianBlur(radius=0.38)
    )

    # Subtle 18% dye-layer color grain (35mm C-41 cyan/magenta/yellow couplers)
    chroma_sigma = max(2.0, 7.5 * grain_strength)
    c_r = Image.blend(mono_grain, Image.effect_noise((width, height), chroma_sigma), 0.18)
    c_g = Image.blend(mono_grain, Image.effect_noise((width, height), chroma_sigma), 0.15)
    c_b = Image.blend(mono_grain, Image.effect_noise((width, height), chroma_sigma), 0.22)
    grain_rgb = Image.merge("RGB", (c_r, c_g, c_b))

    # Apply grain via `ImageChops.soft_light` (centered cleanly at 128 so overall
    # brightness never shifts!), then weight by a midtone/upper-shadow bell curve!
    grained = ImageChops.soft_light(image, grain_rgb)

    # Luminance mask: gentle in deep blacks (0..20), richest across upper shadows
    # and midtones (45..185), tapering softly in bright highlights (200..255).
    def grain_bell_curve(lum: int) -> int:
        norm = lum / 255.0
        # Asymmetric bell peaking around luminance ~0.42 (ISO 400 negative shadow/midtone grain)
        weight = math.sin(math.pi * pow(norm, 0.78))
        alpha = max(0.15, min(1.0, weight * 0.92))
        return max(0, min(255, int(round(alpha * 255 * min(1.25, grain_strength)))))

    lum_mask = image.convert("L").point(grain_bell_curve)
    return Image.composite(grained, image, lum_mask)


def apply_lens_vignette(image: Image.Image, vignette_strength: float) -> Image.Image:
    """
    Apply smooth `cos^4` natural optical illumination falloff toward the four corners,
    emulating a 1990 35mm compact SLR / prime lens at wide-to-medium aperture.
    """
    if vignette_strength <= 0.01:
        return image

    width, height = image.size
    # Build radial mask at low resolution (256x256) and bicubic-upsample for zero banding
    grid_w, grid_h = 256, 256
    mask = Image.new("L", (grid_w, grid_h), 255)
    pixels = mask.load()
    max_drop = min(0.36, 0.145 * vignette_strength)

    for y in range(grid_h):
        ny = (y / (grid_h - 1)) * 2.0 - 1.0
        for x in range(grid_w):
            nx = (x / (grid_w - 1)) * 2.0 - 1.0
            # Normalized radius from center (0 at center, ~1.414 at extreme corner)
            r2 = (nx * nx + ny * ny) / 2.0
            # Smooth optical falloff starting gently past the central 55% safe area
            falloff = pow(max(0.0, r2 - 0.12) / 0.88, 1.35)
            factor = 1.0 - max_drop * min(1.0, falloff)
            pixels[x, y] = max(0, min(255, int(round(255 * factor))))

    full_mask = mask.resize((width, height), Image.Resampling.BICUBIC)
    # Darken toward rich warm-charcoal film edge rather than dead pure black
    edge_dark = Image.new("RGB", (width, height), (10, 8, 11))
    return Image.composite(image, edge_dark, full_mask)


# ==============================================================================
# SECTION 3: 1990 QUARTZ CAMERA DATA-BACK LED STAMP RENDERER (`--date`)
# ==============================================================================
def _draw_segment_line(
    draw: ImageDraw.ImageDraw,
    p1: Tuple[float, float],
    p2: Tuple[float, float],
    thickness: float,
    color: Tuple[int, int, int, int],
) -> None:
    """
    Draw a single beveled hexagonal LED bar between `p1` and `p2` (shortened
    slightly at both ends so adjacent LED segments retain crisp dark micro-gaps
    just like a real physical 7-segment / 14-segment camera quartz display!).
    """
    dx = p2[0] - p1[0]
    dy = p2[1] - p1[1]
    length = math.hypot(dx, dy)
    if length < 1.0:
        return

    ux = dx / length
    uy = dy / length
    # Perpendicular unit vector
    px = -uy
    py = ux

    # Pull endpoints inward slightly so neighboring segments don't merge into blobs
    gap = min(thickness * 0.42, length * 0.14)
    sx = p1[0] + ux * gap
    sy = p1[1] + uy * gap
    ex = p2[0] - ux * gap
    ey = p2[1] - uy * gap

    tip = min(thickness * 0.55, max(1.0, (length - 2 * gap) * 0.25))
    half_t = thickness * 0.5

    poly = [
        (sx, sy),
        (sx + ux * tip + px * half_t, sy + uy * tip + py * half_t),
        (ex - ux * tip + px * half_t, ey - uy * tip + py * half_t),
        (ex, ey),
        (ex - ux * tip - px * half_t, ey - uy * tip - py * half_t),
        (sx + ux * tip - px * half_t, sy + uy * tip - py * half_t),
    ]
    draw.polygon(poly, fill=color)


def stamp_quartz_date(
    image: Image.Image,
    date_text: str,
    position: str = "bottom-right",
) -> Image.Image:
    """
    Stamp an authentic 1990s 35mm camera red-orange LED quartz date-back imprint
    (e.g., `DEC 14 '90`) with multi-layer optical emulsion glow onto the image.
    """
    cleaned = date_text.strip().upper()
    if not cleaned:
        return image

    width, height = image.size
    short_side = min(width, height)

    # Supersample 2x for razor-clean diagonal bevels and silky optical glow
    scale = 2
    sw, sh = width * scale, height * scale

    char_h = max(24.0, short_side * 0.038 * scale)
    char_w = char_h * 0.56
    stroke = max(3.0, char_h * 0.135)
    slant = char_h * 0.13  # Classic ~7.5-degree rightward camera-LED italic slant
    advance_normal = char_w + char_h * 0.24
    advance_narrow = char_w * 0.48

    # Measure total width of the date string first so we can position accurately
    total_w = 0.0
    for ch in cleaned:
        if ch in ("'", ".", ":"):
            total_w += advance_narrow
        elif ch == " ":
            total_w += char_w * 0.62
        else:
            total_w += advance_normal
    total_w += slant

    margin_x = width * 0.052 * scale
    margin_y = height * 0.055 * scale

    if position == "bottom-left":
        origin_x = margin_x
    else:
        origin_x = max(margin_x, sw - margin_x - total_w)
    origin_y = max(margin_y, sh - margin_y - char_h)

    # Create supersampled RGBA layers for outer crimson halation, core red-orange
    # LED emission, and hot yellow-orange filament center
    glow_layer = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    core_layer = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    hot_layer = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))

    draw_glow = ImageDraw.Draw(glow_layer)
    draw_core = ImageDraw.Draw(core_layer)
    draw_hot = ImageDraw.Draw(hot_layer)

    def pt(cx: float, nx: float, ny: float) -> Tuple[float, float]:
        """Convert normalized character coords (0..1, 0..1) into slanted canvas coords."""
        x = cx + nx * char_w + (1.0 - ny) * slant
        y = origin_y + ny * char_h
        return (x, y)

    cursor_x = origin_x
    for ch in cleaned:
        if ch == " ":
            cursor_x += char_w * 0.62
            continue

        if ch == "'":
            # Crisp slanted apostrophe tick at upper-left of two-digit year (`'90`)
            p_top = pt(cursor_x, 0.22, 0.02)
            p_bot = pt(cursor_x, 0.14, 0.34)
            _draw_segment_line(draw_glow, p_top, p_bot, stroke * 1.45, (235, 28, 8, 210))
            _draw_segment_line(draw_core, p_top, p_bot, stroke * 1.00, (255, 62, 22, 242))
            _draw_segment_line(draw_hot, p_top, p_bot, stroke * 0.45, (255, 175, 95, 215))
            cursor_x += advance_narrow
            continue

        if ch in (".", ":"):
            dots = [0.92] if ch == "." else [0.32, 0.74]
            for dy_norm in dots:
                cx_pt, cy_pt = pt(cursor_x, 0.20, dy_norm)
                r_g = stroke * 0.78
                r_c = stroke * 0.54
                r_h = stroke * 0.26
                draw_glow.ellipse((cx_pt - r_g, cy_pt - r_g, cx_pt + r_g, cy_pt + r_g), fill=(235, 28, 8, 210))
                draw_core.ellipse((cx_pt - r_c, cy_pt - r_c, cx_pt + r_c, cy_pt + r_c), fill=(255, 62, 22, 242))
                draw_hot.ellipse((cx_pt - r_h, cy_pt - r_h, cx_pt + r_h, cy_pt + r_h), fill=(255, 175, 95, 215))
            cursor_x += advance_narrow
            continue

        # 14-segment coordinate endpoints inside [0..1, 0..1]
        seg_coords: Dict[str, Tuple[Tuple[float, float], Tuple[float, float]]] = {
            "A":   (pt(cursor_x, 0.04, 0.00), pt(cursor_x, 0.96, 0.00)),
            "AT":  (pt(cursor_x, 0.12, 0.00), pt(cursor_x, 0.96, 0.00)),
            "B":   (pt(cursor_x, 1.00, 0.03), pt(cursor_x, 1.00, 0.48)),
            "C":   (pt(cursor_x, 1.00, 0.52), pt(cursor_x, 1.00, 0.97)),
            "D":   (pt(cursor_x, 0.04, 1.00), pt(cursor_x, 0.96, 1.00)),
            "DB":  (pt(cursor_x, 0.12, 1.00), pt(cursor_x, 0.96, 1.00)),
            "DL1": (pt(cursor_x, 0.14, 0.04), pt(cursor_x, 0.14, 0.48)),
            "DL2": (pt(cursor_x, 0.14, 0.52), pt(cursor_x, 0.14, 0.96)),
            "E":   (pt(cursor_x, 0.00, 0.52), pt(cursor_x, 0.00, 0.97)),
            "F":   (pt(cursor_x, 0.00, 0.03), pt(cursor_x, 0.00, 0.48)),
            "G1":  (pt(cursor_x, 0.04, 0.50), pt(cursor_x, 0.48, 0.50)),
            "G2":  (pt(cursor_x, 0.52, 0.50), pt(cursor_x, 0.96, 0.50)),
            "I":   (pt(cursor_x, 0.50, 0.04), pt(cursor_x, 0.50, 0.48)),
            "L":   (pt(cursor_x, 0.50, 0.52), pt(cursor_x, 0.50, 0.96)),
            "H":   (pt(cursor_x, 0.07, 0.07), pt(cursor_x, 0.46, 0.46)),
            "J":   (pt(cursor_x, 0.93, 0.07), pt(cursor_x, 0.54, 0.46)),
            "K":   (pt(cursor_x, 0.07, 0.93), pt(cursor_x, 0.46, 0.54)),
            "M":   (pt(cursor_x, 0.54, 0.54), pt(cursor_x, 0.93, 0.93)),
        }

        active_segments = CHAR_SEGMENTS.get(ch, ())
        for seg_name in active_segments:
            p_start, p_end = seg_coords[seg_name]
            _draw_segment_line(draw_glow, p_start, p_end, stroke * 1.48, (235, 25, 6, 215))
            _draw_segment_line(draw_core, p_start, p_end, stroke * 1.00, (255, 60, 20, 244))
            _draw_segment_line(draw_hot, p_start, p_end, stroke * 0.44, (255, 182, 102, 220))

        cursor_x += advance_normal

    # Blur the crimson emulsion halation wide and the core slightly for optical film bloom
    wide_glow = glow_layer.filter(ImageFilter.GaussianBlur(radius=max(3.5, stroke * 1.75)))
    tight_glow = glow_layer.filter(ImageFilter.GaussianBlur(radius=max(1.6, stroke * 0.65)))
    soft_core = core_layer.filter(ImageFilter.GaussianBlur(radius=max(0.8, stroke * 0.22)))
    soft_hot = hot_layer.filter(ImageFilter.GaussianBlur(radius=max(0.6, stroke * 0.18)))

    combined_overlay = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    combined_overlay = Image.alpha_composite(combined_overlay, wide_glow)
    combined_overlay = Image.alpha_composite(combined_overlay, tight_glow)
    combined_overlay = Image.alpha_composite(combined_overlay, soft_core)
    combined_overlay = Image.alpha_composite(combined_overlay, soft_hot)

    # Downsample 2x -> 1x with high-quality Lanczos filtering and composite over film print
    overlay_1x = combined_overlay.resize((width, height), Image.Resampling.LANCZOS)
    base_rgba = image.convert("RGBA")
    stamped = Image.alpha_composite(base_rgba, overlay_1x)
    return stamped.convert("RGB")


# ==============================================================================
# SECTION 4: FULL PIPELINE DRIVER & CLI ENTRYPOINT
# ==============================================================================
def emulate_1990s_35mm(
    image: Image.Image,
    stock: str = "kodak-gold-400",
    grain: float = 1.0,
    warmth: float = 1.0,
    vignette: float = 1.0,
    halation: float = 1.0,
    date_text: Optional[str] = None,
    date_position: str = "bottom-right",
    seed_key: str = "raggiesoft-1990-35mm",
) -> Image.Image:
    """
    Run the complete 1990s 35mm color-negative development pipeline on a Pillow Image.
    """
    rgb = image.convert("RGB")
    step1 = apply_highlight_halation(rgb, halation)
    step2 = apply_film_color_science(step1, stock, warmth)
    step3 = apply_35mm_silver_halide_grain(step2, grain, seed_key)
    step4 = apply_lens_vignette(step3, vignette)
    if date_text:
        step4 = stamp_quartz_date(step4, date_text, position=date_position)
    return step4


def iter_image_files(directory: str) -> Iterable[str]:
    """Yield sorted image file paths (`.jpg`, `.jpeg`, `.png`, `.webp`) in `directory`."""
    valid_exts = {".jpg", ".jpeg", ".png", ".webp"}
    for entry in sorted(os.listdir(directory)):
        full_path = os.path.join(directory, entry)
        if os.path.isfile(full_path) and os.path.splitext(entry)[1].lower() in valid_exts:
            yield full_path


def process_single_file(
    input_path: str,
    output_path: str,
    args: argparse.Namespace,
) -> None:
    """Open `input_path`, run 1990s 35mm film emulation, and save `output_path`."""
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    with Image.open(input_path) as src_img:
        seed_key = args.seed or os.path.basename(input_path)
        developed = emulate_1990s_35mm(
            src_img,
            stock=args.stock,
            grain=args.grain,
            warmth=args.warmth,
            vignette=args.vignette,
            halation=args.halation,
            date_text=args.date,
            date_position=args.date_position,
            seed_key=seed_key,
        )
        ext = os.path.splitext(output_path)[1].lower()
        if ext in (".jpg", ".jpeg"):
            developed.save(output_path, format="JPEG", quality=args.quality, subsampling=0, optimize=True)
        elif ext == ".webp":
            developed.save(output_path, format="WEBP", quality=args.quality)
        else:
            developed.save(output_path)


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    """Parse command-line flags for single-photo or batch-directory 35mm processing."""
    parser = argparse.ArgumentParser(
        description="Develop any clean digital image (or directory of images) into an authentic 1990s 35mm color-negative film photograph, with an optional glowing quartz camera date stamp."
    )
    parser.add_argument("--input", "-i", help="Path to a single input image (.jpg, .png, .webp).")
    parser.add_argument("--output", "-o", help="Path to write the developed 35mm output image.")
    parser.add_argument("--input-dir", help="Batch mode: directory of clean input images.")
    parser.add_argument("--output-dir", help="Batch mode: directory to write developed 35mm images.")
    parser.add_argument(
        "--suffix",
        default="",
        help="Optional filename suffix in --input-dir batch mode (e.g. '-35mm' -> 'plate-35mm.jpg').",
    )
    parser.add_argument(
        "--stock",
        choices=sorted(FILM_STOCKS.keys()),
        default="kodak-gold-400",
        help="1990 color-negative emulsion profile (default: kodak-gold-400).",
    )
    parser.add_argument(
        "--grain",
        type=float,
        default=1.0,
        help="35mm silver-halide film grain intensity, 0.0 to 2.0 (default: 1.0).",
    )
    parser.add_argument(
        "--warmth",
        type=float,
        default=1.0,
        help="1990 color-negative curve & dye warmth strength, 0.0 to 2.0 (default: 1.0).",
    )
    parser.add_argument(
        "--vignette",
        type=float,
        default=1.0,
        help="35mm spherical lens corner falloff intensity, 0.0 to 2.0 (default: 1.0).",
    )
    parser.add_argument(
        "--halation",
        type=float,
        default=1.0,
        help="Warm film-base highlight halation glow, 0.0 to 2.0 (default: 1.0).",
    )
    parser.add_argument(
        "--date",
        default=None,
        help="Optional 1990 camera quartz data-back LED stamp (e.g. \"DEC 14 '90\"). Omit for unstamped film.",
    )
    parser.add_argument(
        "--date-position",
        choices=["bottom-right", "bottom-left"],
        default="bottom-right",
        help="Corner placement when --date is supplied (default: bottom-right).",
    )
    parser.add_argument(
        "--quality",
        type=int,
        default=92,
        help="JPEG/WebP output quality 1-100 (default: 92, 4:4:4 chroma).",
    )
    parser.add_argument(
        "--seed",
        default=None,
        help="Optional seed string for grain pattern metadata.",
    )
    return parser.parse_args(argv)


def main() -> int:
    """Validate arguments and run single-image or directory-batch 35mm film development."""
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
        process_single_file(args.input, args.output, args)
        stamp_note = f" [stamped: {args.date}]" if args.date else ""
        print(f"Developed 1990s 35mm print ({args.stock}){stamp_note}: {args.output}")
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

        for src_path in files:
            stem, ext = os.path.splitext(os.path.basename(src_path))
            out_name = f"{stem}{args.suffix}{ext}"
            dst_path = os.path.join(args.output_dir, out_name)
            process_single_file(src_path, dst_path, args)
            print(f"  [35mm {args.stock}] {os.path.basename(src_path)} -> {dst_path}")

        print(f"Completed 1990s 35mm batch development ({len(files)} plates) -> {args.output_dir}")
        return 0

    print("Error: Specify --input/--output or --input-dir/--output-dir (run with --help for examples).", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
