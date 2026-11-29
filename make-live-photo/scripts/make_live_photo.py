#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import math
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import uuid
from dataclasses import dataclass
from pathlib import Path


IMAGE_EXTENSIONS = {
    ".jpg",
    ".jpeg",
    ".png",
    ".heic",
    ".heif",
    ".tif",
    ".tiff",
    ".webp",
    ".bmp",
    ".gif",
}

VIDEO_EXTENSIONS = {
    ".mov",
    ".mp4",
    ".m4v",
    ".avi",
    ".mkv",
    ".webm",
    ".3gp",
    ".3g2",
    ".mpg",
    ".mpeg",
}

LIVE_PHOTO_DURATION = 3.0
EPSILON = 0.0001


class LivePhotoError(Exception):
    pass


@dataclass(frozen=True)
class VideoInfo:
    path: Path
    duration: float
    width: int
    height: int
    has_audio: bool


def natural_key(path: Path) -> list[object]:
    parts = re.split(r"(\d+)", str(path).lower())
    return [int(part) if part.isdigit() else part for part in parts]


def command_text(command: list[str]) -> str:
    return " ".join(shlex.quote(part) for part in command)


def run(command: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    if result.returncode != 0:
        message = result.stderr.strip() or result.stdout.strip() or "no output"
        raise LivePhotoError(f"Command failed:\n  {command_text(command)}\n{message}")
    return result


def require_tool(name: str) -> str:
    path = shutil.which(name)
    if not path:
        raise LivePhotoError(
            f"Missing dependency: {name}\n"
            "Install dependencies on macOS with:\n"
            "  brew install ffmpeg exiftool"
        )
    return path


def require_quartz() -> None:
    try:
        import Quartz  # noqa: F401
    except ImportError as error:
        raise LivePhotoError(
            "Missing Python dependency: pyobjc-framework-Quartz\n"
            "Install it with:\n"
            "  python3 -m pip install --user pyobjc-framework-Quartz"
        ) from error


def require_xcrun() -> str:
    path = shutil.which("xcrun")
    if not path:
        raise LivePhotoError("Missing macOS developer tool: xcrun is required to write Live Photo MOV metadata")
    return path


def parse_size(raw: str) -> tuple[int, int]:
    match = re.fullmatch(r"(\d+)x(\d+)", raw.strip().lower())
    if not match:
        raise argparse.ArgumentTypeError("size must look like WIDTHxHEIGHT, for example 1440x1920")
    width, height = int(match.group(1)), int(match.group(2))
    if width < 2 or height < 2:
        raise argparse.ArgumentTypeError("size dimensions must be at least 2 pixels")
    return make_even(width), make_even(height)


def make_even(value: int) -> int:
    return value if value % 2 == 0 else value - 1


def collect_inputs(inputs: list[str], recursive: bool) -> tuple[str, list[Path]]:
    files: list[Path] = []
    for raw in inputs:
        path = Path(raw).expanduser()
        if path.is_dir():
            iterator = path.rglob("*") if recursive else path.iterdir()
            entries = [item for item in iterator if item.is_file()]
            if any(is_video(item) for item in entries):
                raise LivePhotoError(f"Video directories are not supported; pass a single video file: {path}")
            files.extend(sorted((item for item in entries if is_image(item)), key=natural_key))
        elif path.is_file():
            files.append(path)
        elif path.exists():
            raise LivePhotoError(f"Unsupported input file type: {path}")
        else:
            raise LivePhotoError(f"Input does not exist: {path}")

    deduped_files: list[Path] = []
    seen: set[Path] = set()
    for file in files:
        resolved = file.resolve()
        if resolved not in seen:
            seen.add(resolved)
            deduped_files.append(resolved)

    if not deduped_files:
        raise LivePhotoError("No supported image or video files were found")

    videos = [path for path in deduped_files if is_video(path)]
    images = [path for path in deduped_files if is_image(path)]
    unsupported = [path for path in deduped_files if path not in videos and path not in images]
    if unsupported:
        raise LivePhotoError(f"Unsupported input file type: {unsupported[0]}")
    if videos and images:
        raise LivePhotoError("Do not mix image and video inputs; pass either images or one video file")
    if len(videos) > 1:
        raise LivePhotoError("Only one video input is supported")
    if videos:
        return "video", videos
    return "images", images


def is_image(path: Path) -> bool:
    return path.is_file() and path.suffix.lower() in IMAGE_EXTENSIONS


def is_video(path: Path) -> bool:
    return path.is_file() and path.suffix.lower() in VIDEO_EXTENSIONS


def choose_cover(images: list[Path], cover: str, cover_index: int | None) -> Path:
    if cover_index is not None:
        if cover_index < 1 or cover_index > len(images):
            raise LivePhotoError(f"--cover-index must be between 1 and {len(images)}")
        return images[cover_index - 1]
    if cover == "middle":
        return images[(len(images) - 1) // 2]
    if cover == "last":
        return images[-1]
    return images[0]


def probe_size(ffprobe: str, image: Path) -> tuple[int, int]:
    result = run(
        [
            ffprobe,
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_entries",
            "stream=width,height",
            "-of",
            "json",
            str(image),
        ]
    )
    data = json.loads(result.stdout)
    streams = data.get("streams") or []
    if not streams or not streams[0].get("width") or not streams[0].get("height"):
        raise LivePhotoError(f"Could not read image dimensions from {image}")
    return make_even(int(streams[0]["width"])), make_even(int(streams[0]["height"]))


def probe_video_info(ffprobe: str, path: Path) -> VideoInfo:
    result = run(
        [
            ffprobe,
            "-v",
            "error",
            "-show_entries",
            "format=duration:stream=codec_type,width,height",
            "-of",
            "json",
            str(path),
        ]
    )
    data = json.loads(result.stdout)
    duration_raw = (data.get("format") or {}).get("duration")
    try:
        duration = float(duration_raw)
    except (TypeError, ValueError) as error:
        raise LivePhotoError(f"Could not read video duration from {path}") from error
    if not math.isfinite(duration) or duration <= 0:
        raise LivePhotoError(f"Video duration must be positive: {path}")

    streams = data.get("streams") or []
    video_stream = next((stream for stream in streams if stream.get("codec_type") == "video"), None)
    if not video_stream or not video_stream.get("width") or not video_stream.get("height"):
        raise LivePhotoError(f"Input does not contain a video stream: {path}")
    return VideoInfo(
        path=path,
        duration=duration,
        width=make_even(int(video_stream["width"])),
        height=make_even(int(video_stream["height"])),
        has_audio=any(stream.get("codec_type") == "audio" for stream in streams),
    )


def video_filter(width: int, height: int, fit: str) -> str:
    base = image_filter(width, height, fit)
    return f"{base},format=yuv420p"


def image_filter(width: int, height: int, fit: str) -> str:
    if fit == "cover":
        return f"scale={width}:{height}:force_original_aspect_ratio=increase,crop={width}:{height},setsar=1"
    if fit == "contain":
        return (
            f"scale={width}:{height}:force_original_aspect_ratio=decrease,"
            f"pad={width}:{height}:(ow-iw)/2:(oh-ih)/2:black,setsar=1"
        )
    return f"scale={width}:{height},setsar=1"


def ensure_outputs(still: Path, video: Path, manifest: Path, force: bool) -> None:
    existing = [path for path in (still, video, manifest) if path.exists()]
    if existing and not force:
        joined = "\n".join(f"  {path}" for path in existing)
        raise LivePhotoError(f"Output already exists; pass --force to overwrite:\n{joined}")


def make_still(ffmpeg: str, cover: Path, output: Path, width: int, height: int, fit: str) -> None:
    run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(cover),
            "-vf",
            image_filter(width, height, fit),
            "-frames:v",
            "1",
            "-q:v",
            "2",
            str(output),
        ]
    )


def make_video(
    ffmpeg: str,
    images: list[Path],
    output: Path,
    width: int,
    height: int,
    fit: str,
    fps: int,
    crf: int,
    seconds_per_image: float,
) -> None:
    command = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"]
    for image in images:
        command.extend(["-framerate", str(fps), "-loop", "1", "-t", f"{seconds_per_image:.8f}", "-i", str(image)])

    filters = []
    for index in range(len(images)):
        filters.append(f"[{index}:v]{video_filter(width, height, fit)}[v{index}]")
    inputs = "".join(f"[v{index}]" for index in range(len(images)))
    filters.append(f"{inputs}concat=n={len(images)}:v=1:a=0[v]")

    command.extend(
        [
            "-filter_complex",
            ";".join(filters),
            "-map",
            "[v]",
            "-r",
            str(fps),
            "-an",
            "-c:v",
            "libx264",
            "-profile:v",
            "high",
            "-pix_fmt",
            "yuv420p",
            "-crf",
            str(crf),
            "-movflags",
            "+faststart",
            str(output),
        ]
    )
    run(command)


def choose_video_conversion(video: VideoInfo, requested_mode: str) -> tuple[str, float]:
    if video.duration < LIVE_PHOTO_DURATION:
        if requested_mode == "timelapse":
            raise LivePhotoError("--video-mode timelapse requires a video longer than 3 seconds")
        return "loop", 0.0
    if video.duration <= LIVE_PHOTO_DURATION + EPSILON:
        if requested_mode == "timelapse":
            raise LivePhotoError("--video-mode timelapse requires a video longer than 3 seconds")
        return "passthrough", 0.0
    if requested_mode == "timelapse":
        return "timelapse", 0.0

    mode = "middle" if requested_mode == "auto" else requested_mode
    if mode == "start":
        return mode, 0.0
    if mode == "middle":
        return mode, (video.duration - LIVE_PHOTO_DURATION) / 2
    if mode == "end":
        return mode, video.duration - LIVE_PHOTO_DURATION
    raise LivePhotoError(f"Unsupported video mode: {requested_mode}")


def atempo_filters(speed: float) -> str:
    factors: list[float] = []
    remaining = speed
    while remaining > 2.0 + EPSILON:
        factors.append(2.0)
        remaining /= 2.0
    factors.append(remaining)
    return ",".join(f"atempo={factor:.8f}" for factor in factors)


def make_video_cover(
    ffmpeg: str,
    source: Path,
    output: Path,
    source_time: float,
    width: int,
    height: int,
    fit: str,
) -> None:
    run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(source),
            "-ss",
            f"{source_time:.8f}",
            "-vf",
            image_filter(width, height, fit),
            "-frames:v",
            "1",
            "-q:v",
            "2",
            str(output),
        ]
    )


def make_video_from_source(
    ffmpeg: str,
    source: VideoInfo,
    output: Path,
    width: int,
    height: int,
    fit: str,
    fps: int,
    crf: int,
    conversion_mode: str,
    clip_start: float,
    audio_mode: str,
) -> bool:
    include_audio = source.has_audio and audio_mode == "keep"
    command = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"]
    if conversion_mode == "loop":
        command.extend(["-stream_loop", "-1"])
    command.extend(["-i", str(source.path)])

    if conversion_mode == "timelapse":
        speed = source.duration / LIVE_PHOTO_DURATION
        video_chain = (
            f"[0:v]setpts=PTS/{speed:.10f},trim=duration={LIVE_PHOTO_DURATION:.8f},"
            f"setpts=PTS-STARTPTS,{video_filter(width, height, fit)}[v]"
        )
        audio_chain = (
            f"[0:a]{atempo_filters(speed)},apad=whole_dur={LIVE_PHOTO_DURATION:.8f},"
            f"atrim=duration={LIVE_PHOTO_DURATION:.8f},"
            "asetpts=PTS-STARTPTS[a]"
        )
    else:
        if conversion_mode == "loop":
            trim = f"trim=duration={LIVE_PHOTO_DURATION:.8f}"
            audio_trim = f"atrim=duration={LIVE_PHOTO_DURATION:.8f}"
        else:
            trim = f"trim=start={clip_start:.8f}:duration={LIVE_PHOTO_DURATION:.8f}"
            audio_trim = f"atrim=start={clip_start:.8f}:duration={LIVE_PHOTO_DURATION:.8f}"
        video_chain = f"[0:v]{trim},setpts=PTS-STARTPTS,{video_filter(width, height, fit)}[v]"
        audio_chain = (
            f"[0:a]{audio_trim},apad=whole_dur={LIVE_PHOTO_DURATION:.8f},"
            f"atrim=duration={LIVE_PHOTO_DURATION:.8f},asetpts=PTS-STARTPTS[a]"
        )

    filters = [video_chain]
    if include_audio:
        filters.append(audio_chain)

    command.extend(["-filter_complex", ";".join(filters), "-map", "[v]"])
    if include_audio:
        command.extend(["-map", "[a]", "-c:a", "aac", "-b:a", "192k"])
    else:
        command.append("-an")
    command.extend(
        [
            "-r",
            str(fps),
            "-c:v",
            "libx264",
            "-profile:v",
            "high",
            "-pix_fmt",
            "yuv420p",
            "-crf",
            str(crf),
            "-movflags",
            "+faststart",
            "-shortest",
            str(output),
        ]
    )
    run(command)
    return include_audio


def read_identifier(exiftool: str, path: Path, tags: list[str]) -> str | None:
    for tag in tags:
        result = subprocess.run(
            [exiftool, "-s3", f"-{tag}", str(path)],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if result.returncode == 0:
            value = result.stdout.strip().splitlines()
            if value and value[0].strip():
                return value[0].strip()
    return None


def stamp_image_metadata_quartz(path: Path, asset_id: str) -> None:
    import Quartz
    from Foundation import NSMutableData, NSMutableDictionary, NSData, NSURL

    image_url = NSURL.fileURLWithPath_(str(path))
    image_source = Quartz.CGImageSourceCreateWithURL(image_url, None)
    if not image_source:
        raise LivePhotoError(f"Could not open image for metadata writing: {path}")

    image_type = Quartz.CGImageSourceGetType(image_source)
    metadata = Quartz.CGImageSourceCopyPropertiesAtIndex(image_source, 0, None)
    metadata = metadata.mutableCopy() if metadata else NSMutableDictionary.alloc().init()

    maker_apple = metadata.objectForKey_(Quartz.kCGImagePropertyMakerAppleDictionary)
    maker_apple = maker_apple.mutableCopy() if maker_apple else NSMutableDictionary.alloc().init()
    maker_apple.setObject_forKey_(asset_id, "17")
    metadata.setObject_forKey_(maker_apple, Quartz.kCGImagePropertyMakerAppleDictionary)

    destination_data = NSMutableData.data()
    destination = Quartz.CGImageDestinationCreateWithData(destination_data, image_type, 1, None)
    if not destination:
        raise LivePhotoError(f"Could not create image metadata destination: {path}")

    Quartz.CGImageDestinationAddImageFromSource(destination, image_source, 0, metadata)
    if not Quartz.CGImageDestinationFinalize(destination):
        raise LivePhotoError(f"Could not finalize image metadata: {path}")

    new_image_data = NSData.dataWithData_(destination_data)
    if not new_image_data.writeToFile_atomically_(str(path), True):
        raise LivePhotoError(f"Could not write image metadata: {path}")


def stamp_video_metadata(xcrun: str, video: Path, asset_id: str) -> None:
    script = Path(__file__).with_name("stamp_live_photo_video.swift")
    if not script.is_file():
        raise LivePhotoError(f"Missing Live Photo MOV metadata helper: {script}")

    with tempfile.NamedTemporaryFile(
        suffix=".mov", prefix=f".{video.stem}-", dir=video.parent, delete=False
    ) as temporary_file:
        temporary_video = Path(temporary_file.name)
    try:
        temporary_video.unlink()
        swift_cmd = [xcrun, "swift", str(script), str(video), str(temporary_video), asset_id]
        try:
            run(swift_cmd)
        except LivePhotoError:
            default_sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk")
            if "SDKROOT" not in os.environ and default_sdk.exists():
                run(swift_cmd, env={**os.environ, "SDKROOT": str(default_sdk)})
            else:
                raise
        temporary_video.replace(video)
    finally:
        temporary_video.unlink(missing_ok=True)


def stamp_metadata(exiftool: str, xcrun: str, still: Path, video: Path, asset_id: str) -> None:
    stamp_image_metadata_quartz(still, asset_id)
    still_id = read_identifier(
        exiftool,
        still,
        ["Apple:ContentIdentifier", "MakerNotes:ContentIdentifier", "ContentIdentifier"],
    )
    if still_id != asset_id:
        raise LivePhotoError(f"Could not verify image content identifier on {still}")

    stamp_video_metadata(xcrun, video, asset_id)
    video_id = read_identifier(
        exiftool,
        video,
        ["Keys:ContentIdentifier", "QuickTime:ContentIdentifier", "ContentIdentifier"],
    )
    if video_id != asset_id:
        raise LivePhotoError(f"Could not verify MOV content identifier on {video}")


def write_manifest(
    manifest: Path,
    still: Path,
    video: Path,
    cover: Path,
    asset_id: str,
    width: int,
    height: int,
    fps: int,
    duration: float,
    metadata_written: bool,
    input_type: str,
    inputs: list[Path],
    video_details: dict[str, object] | None = None,
) -> None:
    payload = {
        "asset_id": asset_id,
        "still": str(still),
        "video": str(video),
        "cover": str(cover),
        "size": f"{width}x{height}",
        "fps": fps,
        "duration_seconds": round(duration, 4),
        "metadata_written": metadata_written,
        "input_type": input_type,
        "inputs": [str(item) for item in inputs],
    }
    if input_type == "images":
        payload["image_count"] = len(inputs)
    if video_details:
        payload.update(video_details)
    manifest.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Create an Apple Live Photo-compatible JPG + MOV pair from images or one video."
    )
    parser.add_argument("inputs", nargs="+", help="Image files/directories or one video file")
    parser.add_argument("--output-dir", default="live-photo-output", help="Directory for generated files")
    parser.add_argument("--name", default="live-photo", help="Base output name without extension")
    parser.add_argument("--asset-id", help="Content identifier to use; defaults to a new UUID")
    parser.add_argument("--total-duration", type=float, default=3.0, help="Image sequence duration in seconds")
    parser.add_argument("--seconds-per-image", type=float, help="Override per-image hold duration")
    parser.add_argument("--fps", type=int, default=30, help="Output video frame rate")
    parser.add_argument("--crf", type=int, default=18, help="H.264 quality, lower is higher quality")
    parser.add_argument("--size", type=parse_size, help="Output size, for example 1440x1920")
    parser.add_argument("--fit", choices=["cover", "contain", "stretch"], default="cover")
    parser.add_argument("--cover", choices=["first", "middle", "last"], default="first")
    parser.add_argument("--cover-index", type=int, help="1-based cover image index")
    parser.add_argument(
        "--video-mode",
        choices=["auto", "start", "middle", "end", "timelapse"],
        default="auto",
        help="Long-video handling; auto uses a centered 3-second clip",
    )
    parser.add_argument(
        "--audio",
        choices=["keep", "mute"],
        default="keep",
        help="Keep or mute source audio for video input",
    )
    parser.add_argument("--recursive", action="store_true", help="Search directories recursively")
    parser.add_argument("--force", action="store_true", help="Overwrite existing output files")
    parser.add_argument(
        "--skip-metadata",
        action="store_true",
        help="Generate preview files without Live Photo metadata; not suitable for final import",
    )
    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()

    try:
        if args.fps < 1:
            raise LivePhotoError("--fps must be positive")
        if not 0 <= args.crf <= 51:
            raise LivePhotoError("--crf must be between 0 and 51")
        if args.total_duration <= 0:
            raise LivePhotoError("--total-duration must be positive")
        if args.seconds_per_image is not None and args.seconds_per_image <= 0:
            raise LivePhotoError("--seconds-per-image must be positive")

        ffmpeg = require_tool("ffmpeg")
        ffprobe = require_tool("ffprobe")
        exiftool = None if args.skip_metadata else require_tool("exiftool")
        xcrun = None if args.skip_metadata else require_xcrun()
        if not args.skip_metadata:
            require_quartz()

        input_type, input_paths = collect_inputs(args.inputs, args.recursive)
        video_details: dict[str, object] | None = None

        if input_type == "video":
            if not math.isclose(args.total_duration, LIVE_PHOTO_DURATION, abs_tol=EPSILON):
                raise LivePhotoError("Video input always produces a 3-second Live Photo; omit --total-duration")
            if args.seconds_per_image is not None:
                raise LivePhotoError("--seconds-per-image is only valid for image inputs")
            if args.cover != "first" or args.cover_index is not None:
                raise LivePhotoError("Video covers always use the first output frame; omit --cover and --cover-index")

            source = probe_video_info(ffprobe, input_paths[0])
            conversion_mode, clip_start = choose_video_conversion(source, args.video_mode)
            cover = source.path
            width, height = args.size if args.size else (source.width, source.height)
            duration = LIVE_PHOTO_DURATION
        else:
            if args.video_mode != "auto":
                raise LivePhotoError("--video-mode is only valid for video input")
            if args.audio != "keep":
                raise LivePhotoError("--audio is only valid for video input")
            images = input_paths
            cover = choose_cover(images, args.cover, args.cover_index)
            width, height = args.size if args.size else probe_size(ffprobe, cover)
            seconds_per_image = args.seconds_per_image or (args.total_duration / len(images))
            duration = seconds_per_image * len(images)

        output_dir = Path(args.output_dir).expanduser().resolve()
        output_dir.mkdir(parents=True, exist_ok=True)
        base = Path(args.name).stem
        still = output_dir / f"{base}.jpg"
        video = output_dir / f"{base}.mov"
        manifest = output_dir / f"{base}.manifest.json"
        ensure_outputs(still, video, manifest, args.force)

        asset_id = args.asset_id or str(uuid.uuid4()).upper()
        if input_type == "video":
            make_video_cover(ffmpeg, source.path, still, clip_start, width, height, args.fit)
            audio_included = make_video_from_source(
                ffmpeg,
                source,
                video,
                width,
                height,
                args.fit,
                args.fps,
                args.crf,
                conversion_mode,
                clip_start,
                args.audio,
            )
            video_details = {
                "source_duration_seconds": round(source.duration, 4),
                "conversion_mode": conversion_mode,
                "clip_start_seconds": round(clip_start, 4),
                "audio_included": audio_included,
            }
        else:
            make_still(ffmpeg, cover, still, width, height, args.fit)
            make_video(ffmpeg, images, video, width, height, args.fit, args.fps, args.crf, seconds_per_image)

        if exiftool:
            stamp_metadata(exiftool, xcrun, still, video, asset_id)

        write_manifest(
            manifest,
            still,
            video,
            cover,
            asset_id,
            width,
            height,
            args.fps,
            duration,
            metadata_written=bool(exiftool),
            input_type=input_type,
            inputs=input_paths,
            video_details=video_details,
        )

        print("Wrote Live Photo pair:")
        print(f"  Still: {still}")
        print(f"  Video: {video}")
        print(f"  Manifest: {manifest}")
        print(f"  Asset ID: {asset_id}")
        if input_type == "video":
            print(f"  Video mode: {conversion_mode}")
            audio_status = "kept" if audio_included else ("muted" if args.audio == "mute" else "none")
            print(f"  Audio: {audio_status}")
        if not exiftool:
            print("  Metadata: skipped; these files are previews, not a final Live Photo pair")
        return 0
    except LivePhotoError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
