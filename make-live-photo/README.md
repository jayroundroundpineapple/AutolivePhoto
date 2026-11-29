# Make Live Photo

[中文说明](README.zh-CN.md)

Create Apple Live Photo-compatible pairs from an ordered image sequence or a single video. The skill produces a cover JPG, a paired MOV, and a manifest that share the metadata Apple Photos needs to recognize one Live Photo.

## Features

- Turn JPG, PNG, HEIC, WebP, and other still-image sequences into a Live Photo.
- Turn one video into a 3-second Live Photo.
- Loop short videos, select the start, middle, or end of long videos, or compress a whole long video into a time-lapse Live Photo.
- Preserve, mute, trim, loop, or accelerate source audio as appropriate.
- Write the Apple content identifier and `still-image-time` metadata track required for reliable pairing.

## Requirements

- macOS with Xcode Command Line Tools (`xcrun` and Swift)
- `ffmpeg` and `exiftool`
- Python 3 with PyObjC Quartz

```bash
brew install ffmpeg exiftool
python3 -m pip install --user pyobjc-framework-Quartz
```

## Install as a Codex Skill

```bash
git clone https://github.com/nicing/make-live-photo.git \
  ~/.codex/skills/make-live-photo
```

Restart Codex after installation. The skill entry point is [`SKILL.md`](SKILL.md).

## Usage

### Image sequence

Pass a folder for natural filename ordering:

```bash
python3 scripts/make_live_photo.py \
  /path/to/images \
  --output-dir /path/to/output \
  --name my-live-photo
```

Pass files explicitly when the order matters:

```bash
python3 scripts/make_live_photo.py \
  001-after.png 001-before.png 002-after.png 002-before.png \
  --output-dir /path/to/output \
  --name ordered-live-photo
```

Useful image options:

```bash
--total-duration 4.5
--seconds-per-image 0.4
--cover middle
--size 1440x1920
--fit contain
```

### Video

Video output is always 3 seconds:

```bash
python3 scripts/make_live_photo.py \
  /path/to/input.mp4 \
  --video-mode start \
  --audio keep \
  --output-dir /path/to/output \
  --name video-live-photo
```

`--video-mode` accepts:

- `auto`: loop a short video; use the centered 3-second portion of a long video.
- `start`, `middle`, `end`: select a 3-second portion of a long video.
- `timelapse`: compress the complete long video into 3 seconds.

Use `--audio mute` to remove source audio.

## Output and Import

Each run creates:

- `<name>.jpg`: the cover image
- `<name>.mov`: the motion resource
- `<name>.manifest.json`: shared identifier and conversion details

The JPG and MOV are a paired asset. Import both together into macOS Photos, then sync with iCloud Photos or AirDrop from the Photos app. Sending the raw files from Finder or the Files app does not create a Live Photo asset on iPhone.

## How It Works

`ffmpeg` creates the still and MOV resources. The included Swift helper uses AVFoundation to preserve H.264 video and optional AAC audio while adding the QuickTime content identifier and the required `com.apple.quicktime.still-image-time` timed metadata track. The JPG receives the matching Apple MakerNote content identifier.

## License

[MIT](LICENSE)
