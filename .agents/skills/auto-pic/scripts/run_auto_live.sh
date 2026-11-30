#!/usr/bin/env bash
set -euo pipefail

REAL_SCRIPT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$0")"
SCRIPT_DIR="$(cd -P "$(dirname "$REAL_SCRIPT")" && pwd)"
REPO_ROOT="$(cd -P "$SCRIPT_DIR/../../../.." && pwd)"
LPM_DIR="$REPO_ROOT/live-photo-maker/LivePhotoMaker"
CACHE_DIR="${HOME}/.cache/autolivephoto"
BIN_PATH="$CACHE_DIR/autolive_cli"

CLI_SRC="$SCRIPT_DIR/auto_live_cli.swift"
CORE_SRCS=(
  "$LPM_DIR/Support/L10n.swift"
  "$LPM_DIR/Models/ColorGrade.swift"
  "$LPM_DIR/Models/ExportSettings.swift"
  "$LPM_DIR/Models/ImageMotionTemplate.swift"
  "$LPM_DIR/Services/VideoProcessor.swift"
  "$LPM_DIR/Services/LivePhotoCreator.swift"
  "$LPM_DIR/Services/ImageLiveRenderer.swift"
)

if [ ! -d "$LPM_DIR" ]; then
  echo "error: Could not find LivePhotoMaker sources at $LPM_DIR" >&2
  exit 1
fi

mkdir -p "$CACHE_DIR"

needs_rebuild=0
if [ ! -x "$BIN_PATH" ]; then
  needs_rebuild=1
else
  for src in "$CLI_SRC" "${CORE_SRCS[@]}"; do
    if [ "$src" -nt "$BIN_PATH" ]; then
      needs_rebuild=1
      break
    fi
  done
fi

if [ "$needs_rebuild" -eq 1 ]; then
  SDK=$(xcrun --show-sdk-path 2>/dev/null || echo "/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk")
  ARCH=$(uname -m)
  swiftc \
    -sdk "$SDK" \
    -target "${ARCH}-apple-macos13.0" \
    -swift-version 5 \
    -parse-as-library \
    -O \
    -framework AVFoundation \
    -framework Photos \
    -framework CoreGraphics \
    -framework CoreImage \
    -framework ImageIO \
    -framework AppKit \
    -framework UniformTypeIdentifiers \
    "${CORE_SRCS[@]}" \
    "$CLI_SRC" \
    -o "$BIN_PATH" >/dev/null
fi

exec "$BIN_PATH" "$@"
