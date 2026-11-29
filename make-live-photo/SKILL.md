---
name: make-live-photo
description: Create Apple Live Photo import pairs from still-image sequences or one video. Use when Codex needs a Live Photo-compatible JPG plus MOV pair for Apple Photos, iPhone transfer, iCloud import, or wallpaper experiments.
---

# Make Live Photo

## Overview

Create an Apple Live Photo-compatible pair from ordered still images or one video: a cover `.jpg`, a motion `.mov`, and a manifest recording the shared asset identifier.

## Workflow

1. Collect ordered still images, or pass one video file directly. Prefer an image folder with naturally sortable names such as `001.png`, `002.png`, `003.png`.
2. Check dependencies. The script requires `ffmpeg`, `ffprobe`, `exiftool`, Python's PyObjC Quartz bridge, and macOS `xcrun` with Swift/AVFoundation available. On macOS, suggest:

```bash
brew install ffmpeg exiftool
python3 -m pip install --user pyobjc-framework-Quartz
```
3. Run `scripts/make_live_photo.py` from this skill. Use the default 3 second total duration unless the user asks for a different pace.
4. Import the generated `.jpg` and `.mov` together in one Apple Photos import, then use iCloud Photos to sync it to iPhone. Do not copy the raw pair into the iPhone Files app or import the files separately: that leaves them as a JPG and video rather than creating a Live Photo asset.
5. If Photos imports separate items or only a video, read `references/live-photo-pair.md` and inspect the manifest and metadata.

## Quick Start

```bash
python3 ~/.codex/skills/make-live-photo/scripts/make_live_photo.py \
  /path/to/image-folder \
  --output-dir /path/to/output \
  --name my-live-photo
```

Use explicit files when the user gives a hand-picked order:

```bash
python3 ~/.codex/skills/make-live-photo/scripts/make_live_photo.py \
  /path/to/first.png /path/to/second.png /path/to/third.png \
  --output-dir /path/to/output \
  --name my-live-photo
```

Convert a video. The result is always 3 seconds; a short video loops, and a long video defaults to its centered 3-second section:

```bash
python3 ~/.codex/skills/make-live-photo/scripts/make_live_photo.py \
  /path/to/source.mp4 \
  --video-mode timelapse \
  --output-dir /path/to/output \
  --name my-live-photo
```

## Common Options

- Use `--total-duration 4.5` to change an image sequence's full motion length. Video input is always 3 seconds.
- Use `--seconds-per-image 0.4` when each still should hold for a fixed time.
- Use `--cover first`, `--cover middle`, `--cover last`, or `--cover-index 3` to choose the still image.
- Use `--video-mode start`, `middle`, or `end` to pick a 3-second segment from a long video. `auto` defaults to the middle; `timelapse` compresses the entire long video into 3 seconds.
- Use `--audio keep` (default) or `--audio mute` for video input. Kept audio loops, trims, or accelerates with the video.
- Use `--size 1440x1920` to force the output dimensions; otherwise the cover image size is used and rounded to even pixels.
- Use `--fit cover` for crop-to-fill, `--fit contain` for letterboxing, or `--fit stretch` only when distortion is acceptable.
- Use `--recursive` when the input directory contains nested image folders.
- Use `--force` to overwrite an existing output pair with the same name.

## Notes

- Treat the output as a paired asset: `<name>.jpg` and `<name>.mov` must keep the same asset identifier.
- A Live Photo is one asset in the Apple Photos library, backed by two source resources on disk. There is no single transferable JPG file that retains its motion.
- Video input accepts one common video file; do not mix it with image inputs or pass a directory containing videos.
- Video covers always use the first frame of the generated motion so the still image matches the required `still-image-time` marker.
- Do not use `--skip-metadata` for final Live Photo delivery; it is only for previewing the generated still and video when `exiftool` or PyObjC Quartz is unavailable.
- Keep edits surgical when troubleshooting. Re-run the script with `--force` instead of manually renaming one half of the pair.
