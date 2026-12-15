#!/usr/bin/env python3
"""
================================================================================
ARCHITECTURAL BLOCK COMMENT: render-story-cinema-mp4.py
================================================================================
PLAIN-ENGLISH OVERVIEW (100-LEVEL INTRO):
    Renders any **Story Cinema** song slideshow into a YouTube-ready `1920x1080`
    H.264 `.mp4` video paired with `320 kbps` AAC audio sourced directly from
    the lossless Master WAV in `raggiesoft-vaults/` (falling back to `hq-mp3/`)
    using **100% local `ffmpeg` (`0` AI credits!)**.

    KEY YOUTUBE DESIGN DETAILS:
      1. **Zero Burned-In Lyric Captions + Companion `.vtt` Export**:
         The video frame stays 100% free of lyric text overlays, while the
         track's human-verified `lyrics/<fileName>.vtt` is automatically copied
         beside `<output>.mp4` as `<output>.vtt` for upload into YouTube Studio
         -> Subtitles.
      2. **YouTube Branding Watermark vs. Optional `--watermark`**:
         YouTube Studio (`Customization -> Profile -> Video watermark`) natively
         renders a channel's transparent PNG logo in the bottom-right corner and
         slides it above the scrub bar when controls appear. By default,
         `--watermark` is **off** so YouTube's native sliding watermark never
         double-stacks; pass `--watermark` only when exporting for a shared
         multi-artist channel or external social feed that lacks a channel bug.
      3. **`--aspect {16:9,auto,4:3}` Widescreen Override for YouTube**:
         Defaults to `--aspect 16:9` (`1920x1080` full-bleed widescreen) so even
         3-phase 1987 VHS shows (`apex-1987-vhs-4x3` with `PLAY ▶`, lower-third
         music-TV chyron, and `YCbCr` VHS tape filter) fill YouTube's `16:9`
         player edge-to-edge without black pillarbox bars! Pass `--aspect 4:3`
         or `--aspect auto` if `4:3` CRT pillarboxing (`1440x1080` inside
         `1920x1080`) is ever desired.
      4. **Rock-Steady 3-Phase VHS Intro (`phaseGroup`) & True Optical `xfade`**:
         - Inside a shared `phaseGroup` (such as `"vhs-intro"` where `0:00` shows
           `PLAY ▶` + Chyron, `0:04` drops `PLAY ▶`, and `0:11` dissolves off
           the Chyron), `p1` and `p2` hold rock-steady at `zoom = 1.00` (because
           real VCR OSDs and TV broadcast chyrons never zoom with the camera
           lens!), cross-dissolving seamlessly into `p3` before `p3` begins its
           gentle camera push-in.
         - Every transition between plates uses FFmpeg's true optical
           `xfade=transition=fade` cross-dissolve (zero fade-to-black dips!).

USAGE EXAMPLES:
    # 1. Render QZTB52600719 ("Electric Color") 1987 VHS 3-phase edition in full 16:9 for YouTube:
    ./raggiesoft-deployment-tools/render-story-cinema-mp4.py \
        --artist the-stardust-engine \
        --album 1987-electric-color \
        --track QZTB52600719 \
        --show apex-1987-vhs-4x3 \
        --aspect 16:9 \
        --output ~/Developer/ai-staging/youtube-exports/electric-color-1987-vhs-16x9.mp4

    # 2. Render "Brother's Keeper" (1990s 35mm Film edition) to YouTube 1080p MP4 + VTT:
    ./raggiesoft-deployment-tools/render-story-cinema-mp4.py \
        --artist the-stardust-engine \
        --album 2008-our-own-frequency \
        --track 1-05-brother-s-keeper \
        --show 1990-35mm-film \
        --output ~/Developer/ai-staging/youtube-exports/brothers-keeper-35mm.mp4
================================================================================
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
import shutil
import subprocess
import sys
import tempfile
from typing import List, Optional, Tuple


SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
WORKSPACE_ROOT = os.path.dirname(SCRIPT_DIR)
ASSETS_ROOT = os.path.join(WORKSPACE_ROOT, "raggiesoft-servers", "raggiesoft-assets")
ARTISTS_ROOT = os.path.join(ASSETS_ROOT, "engine-room-records", "artists")
VAULTS_ROOT = os.path.join(
    WORKSPACE_ROOT,
    "raggiesoft-servers",
    "raggiesoft-vaults",
    "engine-room-records",
    "artists",
)


def parse_ts(raw) -> float:
    """Convert `'MM:SS'`, `'HH:MM:SS.mmm'`, or numeric seconds into float seconds."""
    if isinstance(raw, (int, float)):
        return max(0.0, float(raw))
    s = str(raw or "").strip()
    if not s:
        return 0.0
    parts = s.split(":")
    try:
        if len(parts) == 3:
            return float(parts[0]) * 3600.0 + float(parts[1]) * 60.0 + float(parts[2])
        if len(parts) == 2:
            return float(parts[0]) * 60.0 + float(parts[1])
        return float(s)
    except ValueError:
        return 0.0


def probe_duration(media_path: str) -> float:
    """Use `ffprobe` to read the exact duration of an audio file in seconds."""
    res = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "default=noprint_wrappers=1:nokey=1",
            media_path,
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    return float(res.stdout.strip())


def resolve_local_image(src: str) -> str:
    """Map a `/raggiesoft-books/...` or `https://assets.raggiesoft.com/...` path to local disk."""
    clean = src.split("?", 1)[0].strip()
    if clean.startswith("https://assets.raggiesoft.com/"):
        clean = clean[len("https://assets.raggiesoft.com/") :]
    clean = clean.lstrip("/")
    full = os.path.join(ASSETS_ROOT, clean)
    if not os.path.isfile(full):
        raise FileNotFoundError(f"Plate image missing on disk: {full}")
    return full


def resolve_audio_path(artist_slug: str, album_slug: str, track_obj: dict) -> str:
    """
    Prefer Harper's mastered lossless album WAV (`<album>/vault/wav/<fileName>.wav`,
    level-matched to -14 LUFS and 1:1 timing-locked to `.vtt` lyrics), falling back
    to album Vault FLAC, raw `master-wav/`, `hq-mp3/`, or `web-mp3/`.
    """
    mwav = (track_obj.get("masterWavPath") or "").strip()
    fn = (track_obj.get("fileName") or "").strip()
    candidates: List[str] = []
    if fn:
        candidates.append(os.path.join(VAULTS_ROOT, artist_slug, album_slug, "vault", "wav", f"{fn}.wav"))
        candidates.append(os.path.join(VAULTS_ROOT, artist_slug, album_slug, "vault", "flac", f"{fn}.flac"))
    if mwav:
        candidates.append(os.path.join(VAULTS_ROOT, artist_slug, "master-wav", f"{mwav}.wav"))
    if fn:
        candidates.append(os.path.join(VAULTS_ROOT, artist_slug, "master-wav", f"{fn}.wav"))
        candidates.append(os.path.join(ARTISTS_ROOT, artist_slug, album_slug, "hq-mp3", f"{fn}.mp3"))
        candidates.append(os.path.join(ARTISTS_ROOT, artist_slug, album_slug, "web-mp3", f"{fn}.mp3"))
    for p in candidates:
        if os.path.isfile(p):
            return p
    raise FileNotFoundError(f"No WAV or MP3 found for {artist_slug}/{album_slug}/{fn}")


def build_segment_filter(
    motion: str,
    aspect: str,
    frames: int,
    fps: int,
    lock_static: bool = False,
) -> str:
    """
    Build a smooth `3x` supersampled (`5760x3240` -> `1920x1080`) FFmpeg `zoompan`
    filter expression matching `ListeningStageModal.svelte` Ken Burns motion.
    When `lock_static=True` (used on `p1` `PLAY ▶` and `p2` `Chyron` phases of a
    3-phase VHS opening), holds `zoom=1.0` so broadcast OSD overlays never zoom
    or crop before dissolving into `p3`!
    """
    prog = f"(on/{max(1, frames - 1)})"

    if lock_static:
        if aspect == "4:3":
            return (
                "scale=1440:1080:force_original_aspect_ratio=increase:flags=lanczos,"
                "crop=1440:1080,pad=1920:1080:240:0:black,format=yuv420p"
            )
        return (
            "scale=1920:1080:force_original_aspect_ratio=increase:flags=lanczos,"
            "crop=1920:1080,format=yuv420p"
        )

    if aspect == "4:3":
        pan_expr = f"(iw-ow)*(1-{prog})" if motion == "pan-left" else f"(iw-ow)*{prog}"
        return (
            f"scale=5760:3240:flags=lanczos,"
            f"zoompan=z=1.0:x='{pan_expr}':y='0':d={frames}:s=1440x1080:fps={fps},"
            f"pad=1920:1080:240:0:black,format=yuv420p"
        )

    if motion == "pull-out":
        z_expr = f"1.08-0.08*{prog}"
        x_expr = "iw/2-(iw/zoom/2)"
        y_expr = "ih/2-(ih/zoom/2)"
    elif motion == "pan-right":
        z_expr = "1.08"
        x_expr = f"(iw-iw/zoom)*{prog}"
        y_expr = "ih/2-(ih/zoom/2)"
    elif motion == "pan-left":
        z_expr = "1.08"
        x_expr = f"(iw-iw/zoom)*(1-{prog})"
        y_expr = "ih/2-(ih/zoom/2)"
    elif motion == "climb":
        z_expr = f"1.03+0.06*{prog}"
        x_expr = "iw/2-(iw/zoom/2)"
        y_expr = f"(ih-ih/zoom)*(1-{prog})"
    elif motion == "descend":
        z_expr = f"1.03+0.06*{prog}"
        x_expr = "iw/2-(iw/zoom/2)"
        y_expr = f"(ih-ih/zoom)*{prog}"
    elif motion == "drift-up-right":
        z_expr = f"1.04+0.05*{prog}"
        x_expr = f"(iw-iw/zoom)*{prog}"
        y_expr = f"(ih-ih/zoom)*(1-{prog})"
    elif motion == "float":
        z_expr = f"1.04+0.04*sin(3.14159*{prog})"
        x_expr = "iw/2-(iw/zoom/2)"
        y_expr = "ih/2-(ih/zoom/2)"
    else:  # default `push-in`
        z_expr = f"1.0+0.08*{prog}"
        x_expr = "iw/2-(iw/zoom/2)"
        y_expr = "ih/2-(ih/zoom/2)"

    return (
        f"scale=5760:3240:force_original_aspect_ratio=increase:flags=lanczos,"
        f"crop=5760:3240,"
        f"zoompan=z='{z_expr}':x='{x_expr}':y='{y_expr}':d={frames}:s=1920x1080:fps={fps},"
        f"format=yuv420p"
    )


def render_single_track_mp4(
    artist_slug: str,
    album_slug: str,
    track_selector: str,
    show_id: Optional[str],
    output_mp4: str,
    aspect_mode: str = "16:9",
    fps: int = 30,
    dissolve_sec: float = 0.70,
    include_watermark: bool = False,
    jobs: int = 6,
) -> Tuple[str, float, Optional[str]]:
    """
    Render one track's Story Cinema slideshow to `output_mp4` with true optical
    `xfade` cross-dissolves and return `(output_mp4, audio_duration_sec, out_vtt_path)`.
    """
    tracks_json_path = os.path.join(ARTISTS_ROOT, artist_slug, album_slug, "tracks.json")
    with open(tracks_json_path, "r", encoding="utf-8") as f:
        tracks = json.load(f).get("tracks", [])

    track_obj = None
    for t in tracks:
        if (
            t.get("fileName") == track_selector
            or t.get("isrc") == track_selector
            or str(t.get("track")) == track_selector
        ):
            track_obj = t
            break
    if not track_obj:
        raise ValueError(f"Track '{track_selector}' not found in {tracks_json_path}")

    cues = track_obj.get("stageMedia") or []
    show_aspect = track_obj.get("stageAspect") or "16:9"
    if show_id and isinstance(track_obj.get("stageShows"), list):
        for sh in track_obj["stageShows"]:
            if sh.get("id") == show_id:
                cues = sh.get("media") or cues
                show_aspect = sh.get("aspect") or show_aspect
                break
    elif isinstance(track_obj.get("stageShows"), list) and track_obj["stageShows"]:
        sh0 = track_obj["stageShows"][0]
        if not cues:
            cues = sh0.get("media") or []
        show_aspect = sh0.get("aspect") or show_aspect

    if not cues:
        raise ValueError(f"Track '{track_selector}' has no stageMedia cues.")

    audio_path = resolve_audio_path(artist_slug, album_slug, track_obj)
    total_dur = probe_duration(audio_path)

    parsed_cues: List[Tuple[float, dict]] = sorted(
        [(parse_ts(c.get("start", c.get("at", 0))), c) for c in cues],
        key=lambda pair: pair[0],
    )

    os.makedirs(os.path.dirname(os.path.abspath(output_mp4)), exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="story-cinema-mp4-") as tmpdir:
        seg_files: List[str] = []
        seg_net_durations: List[float] = []
        xfade_durations: List[float] = []

        # Compute per-boundary cross-dissolve duration (`0.20s` crisp VCR OSD blink on p1->p2,
        # `0.60s` chyron fade-out on p2->p3, `dissolve_sec` optical crossfade between scenes)
        for idx in range(len(parsed_cues) - 1):
            curr_cue = parsed_cues[idx][1]
            next_cue = parsed_cues[idx + 1][1]
            curr_pg = curr_cue.get("phaseGroup")
            next_pg = next_cue.get("phaseGroup")
            span = max(0.5, parsed_cues[idx + 1][0] - parsed_cues[idx][0])
            if curr_pg and curr_pg == next_pg:
                src_name = os.path.basename(curr_cue.get("src", ""))
                d = 0.18 if "-p1-" in src_name else 0.55
            else:
                d = dissolve_sec
            xfade_durations.append(min(d, span * 0.35))

        # Prepare deterministic per-segment specs first, then encode FFmpeg `zoompan`
        # segments concurrently across CPU cores (`zoompan` is single-threaded per process,
        # so multi-core segment rendering speeds up 10–28 plate epics by 5x–7x!).
        segment_specs: List[Tuple[int, str, str, float, str]] = []
        for idx, (start_t, cue) in enumerate(parsed_cues):
            next_t = parsed_cues[idx + 1][0] if idx + 1 < len(parsed_cues) else total_dur
            net_dur = max(0.5, next_t - start_t)
            # Extend segment tail by outgoing `xfade` overlap so cumulative timeline stays locked to VTT!
            tail_overlap = xfade_durations[idx] if idx < len(xfade_durations) else 0.0
            render_dur = net_dur + tail_overlap

            img_path = resolve_local_image(cue["src"])
            motion = cue.get("motion") or "push-in"
            effective_aspect = (
                (cue.get("aspect") or show_aspect or "16:9")
                if aspect_mode == "auto"
                else aspect_mode
            )

            # Hold p1 (`PLAY ▶`) and p2 (`Chyron`) static at 1.0x so OSD/chyron never zoom or crop!
            curr_pg = cue.get("phaseGroup")
            next_pg = parsed_cues[idx + 1][1].get("phaseGroup") if idx + 1 < len(parsed_cues) else None
            lock_static = bool(curr_pg and curr_pg == next_pg)

            frames = max(2, int(round(render_dur * fps)))
            vf = build_segment_filter(motion, effective_aspect, frames, fps, lock_static=lock_static)
            seg_mp4 = os.path.join(tmpdir, f"seg_{idx:03d}.mp4")

            seg_files.append(seg_mp4)
            seg_net_durations.append(net_dur)
            segment_specs.append((idx, img_path, vf, render_dur, seg_mp4))

        def _encode_one_segment(spec_item: Tuple[int, str, str, float, str]) -> None:
            _idx, s_img, s_vf, s_dur, s_out = spec_item
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-loop",
                    "1",
                    "-i",
                    s_img,
                    "-vf",
                    s_vf,
                    "-t",
                    f"{s_dur:.3f}",
                    "-r",
                    str(fps),
                    "-c:v",
                    "libx264",
                    "-preset",
                    "fast",
                    "-crf",
                    "16",
                    "-an",
                    s_out,
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

        worker_count = max(1, min(jobs, len(segment_specs)))
        with ThreadPoolExecutor(max_workers=worker_count) as pool:
            list(pool.map(_encode_one_segment, segment_specs))

        # Chain all segments with exact cue-locked `xfade` offsets + audio mux
        ff_cmd: List[str] = ["ffmpeg", "-y"]
        for sf in seg_files:
            ff_cmd.extend(["-i", sf])
        audio_input_idx = len(seg_files)
        ff_cmd.extend(["-i", audio_path])

        logo_path = os.path.join(ARTISTS_ROOT, artist_slug, "band-logo.png")
        use_wm = include_watermark and os.path.isfile(logo_path)
        wm_input_idx = audio_input_idx + 1
        if use_wm:
            ff_cmd.extend(["-i", logo_path])

        fc_parts: List[str] = []
        if len(seg_files) == 1:
            last_label = "0:v"
        else:
            prev_label = "0:v"
            cum_offset = 0.0
            for idx in range(len(seg_files) - 1):
                cum_offset += seg_net_durations[idx]
                xf_d = xfade_durations[idx]
                # Start crossfade `xf_d` before the cue boundary so the new plate is 100% visible right on the beat!
                xf_offset = max(0.0, cum_offset - xf_d)
                out_lbl = f"vx{idx}"
                fc_parts.append(
                    f"[{prev_label}][{idx + 1}:v]xfade=transition=fade:duration={xf_d:.3f}:offset={xf_offset:.3f}[{out_lbl}]"
                )
                prev_label = out_lbl
            last_label = prev_label

        if use_wm:
            fc_parts.append(f"[{wm_input_idx}:v]scale=136:136[wm]")
            fc_parts.append(f"[{last_label}][wm]overlay=W-w-18:H-h-18[vfinal]")
            last_label = "vfinal"

        if fc_parts:
            ff_cmd.extend(["-filter_complex", ";".join(fc_parts), "-map", f"[{last_label}]"])
        else:
            ff_cmd.extend(["-map", "0:v"])

        ff_cmd.extend(
            [
                "-map",
                f"{audio_input_idx}:a",
                "-c:v",
                "libx264",
                "-preset",
                "medium",
                "-crf",
                "18",
                "-pix_fmt",
                "yuv420p",
                "-c:a",
                "aac",
                "-b:a",
                "320k",
                "-t",
                f"{total_dur:.3f}",
                "-movflags",
                "+faststart",
                output_mp4,
            ]
        )
        subprocess.run(ff_cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    fn = track_obj.get("fileName", "")
    vtt_src = os.path.join(ARTISTS_ROOT, artist_slug, album_slug, "lyrics", f"{fn}.vtt")
    out_vtt = os.path.splitext(output_mp4)[0] + ".vtt"
    if os.path.isfile(vtt_src):
        shutil.copy2(vtt_src, out_vtt)
        return (output_mp4, total_dur, out_vtt)
    return (output_mp4, total_dur, None)


def main() -> int:
    """CLI entrypoint for zero-AI-credit Story Cinema YouTube `.mp4` + `.vtt` rendering."""
    parser = argparse.ArgumentParser(
        description="Render a Story Cinema slideshow to a caption-free YouTube 1080p MP4 + companion WebVTT captions (0 AI tokens)."
    )
    parser.add_argument("--artist", default="the-stardust-engine", help="Artist slug.")
    parser.add_argument("--album", required=True, help="Album folder slug (e.g. 1987-electric-color).")
    parser.add_argument("--track", required=True, help="Track fileName, ISRC, or track number (e.g. QZTB52600719).")
    parser.add_argument("--show", default=None, help="Optional stageShows id (e.g. apex-1987-vhs-4x3 or 1990-35mm-film).")
    parser.add_argument(
        "--aspect",
        choices=["16:9", "auto", "4:3"],
        default="16:9",
        help="Output viewport framing: '16:9' (default full-bleed 1920x1080 for YouTube), 'auto' (follow show's aspect), or '4:3' (pillarboxed CRT).",
    )
    parser.add_argument("--output", "-o", required=True, help="Output .mp4 path.")
    parser.add_argument("--fps", type=int, default=30, help="Frame rate (default: 30).")
    parser.add_argument(
        "--jobs",
        type=int,
        default=min(8, os.cpu_count() or 4),
        help="Parallel FFmpeg zoompan workers per video (default: up to 8 cores).",
    )
    parser.add_argument(
        "--watermark",
        action="store_true",
        help="Optional baked-in bottom-right band-logo.png watermark (leave off when using YouTube Studio's native sliding Video watermark).",
    )
    args = parser.parse_args()

    mp4_p, dur_s, vtt_p = render_single_track_mp4(
        args.artist,
        args.album,
        args.track,
        args.show,
        args.output,
        aspect_mode=args.aspect,
        fps=args.fps,
        include_watermark=args.watermark,
        jobs=args.jobs,
    )
    print(f"Rendered Story Cinema MP4 ({dur_s:.1f}s, {args.aspect}, {args.fps}fps) -> {mp4_p}")
    if vtt_p:
        print(f"Exported YouTube closed-caption VTT -> {vtt_p}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
