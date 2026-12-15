#!/usr/bin/env python3
"""
================================================================================
ARCHITECTURAL BLOCK COMMENT: stamp-band-logo.py
================================================================================
PLAIN-ENGLISH OVERVIEW (100-LEVEL INTRO):
    Every album cover (`album-art.jpg`) and album social preview banner
    (`social-preview.jpg`) by **The Stardust Engine** (and any other Engine Room
    Records artist with a transparent `band-logo.png` medallion) carries the
    band's circular emblem in the bottom-right corner—matching the canonical
    sizing established on 1987's *Electric Color* (`album-art.jpg`).

    Meanwhile, Story Cinema slideshow plates stay clean on disk because The
    Listening Room (`ListeningStageModal.svelte`) renders `band-logo.png` as a
    live YouTube-style sliding bottom-right watermark bug that glides cleanly
    above the player controls when visible and slides down into the true
    bottom-right corner when controls auto-hide!

    This pure-Pillow (`PIL`) CLI utility stamps `band-logo.png` deterministically
    onto the bottom-right corner of regenerated `album-art.jpg` sleeves,
    `social-preview.jpg` banners, or any explicit `--input` / `--output` image
    for **`0` AI tokens**:
      - **Square / Portrait Sleeves (`w <= h * 1.15`, e.g. `1024x1024` `album-art.jpg`)**:
        Scales the `512x512` `band-logo.png` canvas to **`12.5%` (`1/8th`) of
        image height** (`128x128 px` on `1024x1024`, `256x256 px` on `2048x2048`)
        and places it flush in `(W - S, H - S)`, where `band-logo.png`'s built-in
        transparent margin automatically provides the exact *Electric Color*
        `~0.75%` corner breathing room!
      - **Widescreen Banners (`w > h * 1.15`, e.g. `1200x630` or `1920x1080` `social-preview.jpg`)**:
        Scales `band-logo.png` to **`14.5%` of image height** (`91x91 px` on
        `1200x630`, `157x157 px` on `1920x1080`) with a subtle `1.2%` extra
        right/bottom widescreen inset so social cards have balanced framing.
      - **Subtle Elevation Drop-Shadow Halo**:
        Adds a soft Gaussian-blurred dark alpha halo behind the emblem so its
        deep-indigo outer ring pops clearly over both dark space and bright
        daylight album covers.

WHEN IT RUNS:
    Immediately after regenerating `album-art.jpg` and/or `social-preview.jpg`
    for an album (or `--all-albums` after a full discography art refresh).

USAGE EXAMPLES:
    # 1. Stamp both album-art.jpg and social-preview.jpg for one Stardust Engine album:
    ./raggiesoft-deployment-tools/stamp-band-logo.py \
        --artist the-stardust-engine \
        --album 2016-live-at-the-crucible

    # 2. Batch-stamp album-art.jpg + social-preview.jpg across ALL albums of an artist:
    ./raggiesoft-deployment-tools/stamp-band-logo.py \
        --artist the-stardust-engine \
        --all-albums

    # 3. Stamp an explicit raw image into a target file:
    ./raggiesoft-deployment-tools/stamp-band-logo.py \
        --input raw-cover.jpg \
        --output album-art.jpg
================================================================================
"""

import argparse
import glob
import os
import sys
from typing import List, Optional
from PIL import Image, ImageFilter


SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
WORKSPACE_ROOT = os.path.dirname(SCRIPT_DIR)
ARTISTS_DIR = os.path.join(
    WORKSPACE_ROOT,
    "raggiesoft-servers",
    "raggiesoft-assets",
    "engine-room-records",
    "artists",
)


def stamp_logo_onto_image(
    base_img: Image.Image,
    logo_rgba: Image.Image,
    scale_override: Optional[float] = None,
    shadow_opacity: float = 0.42,
) -> Image.Image:
    """
    Composite `logo_rgba` onto the bottom-right corner of `base_img` using the
    canonical *Electric Color* `12.5%` (`1/8th`) square-sleeve proportion (or
    `14.5%` height proportion on widescreen banners).
    """
    canvas = base_img.convert("RGBA")
    width, height = canvas.size
    is_widescreen = width > int(height * 1.15)

    ratio = (
        scale_override
        if (scale_override is not None and scale_override > 0.01)
        else (0.145 if is_widescreen else 0.125)
    )
    box_size = max(32, int(round(height * ratio)))
    resized_logo = logo_rgba.resize((box_size, box_size), Image.Resampling.LANCZOS)

    # Flush `(W - box_size, H - box_size)` on 1:1 sleeves reproduces Electric Color
    # down to 2 pixels because band-logo.png carries its own ~4.3% alpha padding;
    # on 16:9 widescreen banners, add a tiny 1.0% horizontal/vertical margin.
    extra_x = int(round(width * 0.008)) if is_widescreen else 0
    extra_y = int(round(height * 0.008)) if is_widescreen else 0
    pos_x = max(0, width - box_size - extra_x)
    pos_y = max(0, height - box_size - extra_y)

    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))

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


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    """Parse CLI arguments for single-file, single-album, or all-albums logo stamping."""
    parser = argparse.ArgumentParser(
        description="Stamp an artist's transparent band-logo.png onto the bottom-right corner of album-art.jpg, social-preview.jpg, or any custom image."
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
        help="Stamp album-art.jpg and social-preview.jpg across every album folder under artists/<artist>/.",
    )
    parser.add_argument("--input", "-i", help="Explicit single input image path.")
    parser.add_argument("--output", "-o", help="Explicit single output image path.")
    parser.add_argument(
        "--scale",
        type=float,
        default=None,
        help="Optional logo box height fraction (defaults to 0.125 on square covers matching Electric Color, 0.145 on widescreen banners).",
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
    return parser.parse_args(argv)


def main() -> int:
    """Load the artist's transparent `band-logo.png` and stamp requested targets."""
    args = parse_args()
    artist_dir = os.path.join(ARTISTS_DIR, args.artist)
    logo_path = args.logo or os.path.join(artist_dir, "band-logo.png")

    if not os.path.isfile(logo_path):
        print(f"Error: Logo file not found: {logo_path}", file=sys.stderr)
        return 1

    with Image.open(logo_path) as raw_logo:
        logo_rgba = raw_logo.convert("RGBA")

    # Mode 1: Explicit --input / --output file
    if args.input or args.output:
        if not (args.input and args.output):
            print("Error: Both --input and --output are required in single-file mode.", file=sys.stderr)
            return 1
        if not os.path.isfile(args.input):
            print(f"Error: Input file not found: {args.input}", file=sys.stderr)
            return 1
        stamp_file(args.input, args.output, logo_rgba, args.scale, args.shadow, args.quality)
        print(f"Stamped band logo ({args.artist}) -> {args.output}")
        return 0

    # Mode 2: --album <slug> or --all-albums
    album_dirs: List[str] = []
    if args.album:
        target_dir = os.path.join(artist_dir, args.album)
        if not os.path.isdir(target_dir):
            print(f"Error: Album directory not found: {target_dir}", file=sys.stderr)
            return 1
        album_dirs.append(target_dir)
    elif args.all_albums:
        for entry in sorted(glob.glob(os.path.join(artist_dir, "*"))):
            if os.path.isdir(entry) and (
                os.path.isfile(os.path.join(entry, "album-art.jpg"))
                or os.path.isfile(os.path.join(entry, "tracks.json"))
            ):
                album_dirs.append(entry)
    else:
        print(
            "Error: Specify --input/--output, --album <slug>, or --all-albums (run with --help for examples).",
            file=sys.stderr,
        )
        return 1

    stamped_count = 0
    for adir in album_dirs:
        aslug = os.path.basename(adir)
        for fname in ("album-art.jpg", "social-preview.jpg"):
            fpath = os.path.join(adir, fname)
            if os.path.isfile(fpath):
                stamp_file(fpath, fpath, logo_rgba, args.scale, args.shadow, args.quality)
                stamped_count += 1
                print(f"  [stamped {args.artist}] {aslug}/{fname}")

    print(f"Completed stamping {stamped_count} file(s) across {len(album_dirs)} album(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
