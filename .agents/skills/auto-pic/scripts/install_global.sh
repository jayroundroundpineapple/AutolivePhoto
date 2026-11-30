#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TARGET_DIR="${HOME}/.gemini/config/skills"
LINK_PATH="$TARGET_DIR/auto-pic"

mkdir -p "$TARGET_DIR"
ln -sfn "$SKILL_DIR" "$LINK_PATH"
echo "✅ Linked auto-pic skill: $LINK_PATH -> $SKILL_DIR"
