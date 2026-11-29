# Live Photo Pair Notes

## Pairing Rule

Apple Photos recognizes a Live Photo when the still image and the motion video share the same content identifier.

- Still image: store the identifier in the Apple MakerNote dictionary key `17`; ExifTool commonly exposes this as `Apple:ContentIdentifier` or `MakerNotes:ContentIdentifier`. Use macOS ImageIO/PyObjC to write this value because ExifTool may not create the required Apple MakerNote structure in a generic JPEG.
- MOV video: store the identifier in the QuickTime metadata key `com.apple.quicktime.content.identifier`; ExifTool commonly exposes this as `Keys:ContentIdentifier` or `QuickTime:ContentIdentifier`.
- MOV video: add a timed metadata track with `com.apple.quicktime.still-image-time`, using signed 8-bit value `0`. iOS requires this track to recognize the pair as a Live Photo rather than a separate still and video.

## Import Expectations

Import or transfer the `.jpg` and `.mov` together. If they are imported separately, Photos may keep them as two normal assets.

## Troubleshooting

- If the pair imports as separate assets, verify both files contain the same identifier:

```bash
exiftool -MakerNotes:ContentIdentifier output.jpg
exiftool -Keys:ContentIdentifier -QuickTime:ContentIdentifier output.mov
```

- If the image identifier is missing, rerun the script after installing `exiftool` and `pyobjc-framework-Quartz`.
- If the MOV identifier is missing, avoid converting the `.mov` after stamping metadata; post-processing often strips QuickTime metadata.
- If iPhone receives two ordinary files, make sure the MOV has both `ContentIdentifier` and the `still-image-time` metadata track. Import through Apple Photos or iCloud Photos; copying the two raw files into Files does not create a Live Photo asset.
- Video-based pairs may include AAC audio. The metadata-stamping step must preserve that audio track as well as the H.264 video track.
- If Photos accepts the pair but the result feels too fast, rerun with a longer `--total-duration` or larger `--seconds-per-image`.
