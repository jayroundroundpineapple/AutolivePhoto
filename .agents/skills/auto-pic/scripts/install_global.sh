#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Gemini CLI / Antigravity 的全局技能目录
GEMINI_TARGET_DIR="${HOME}/.gemini/config/skills"
# WorkBuddy 的用户级技能目录（~/.workbuddy/skills/<name>/SKILL.md）
WORKBUDDY_TARGET_DIR="${HOME}/.workbuddy/skills"

for TARGET_DIR in "$GEMINI_TARGET_DIR" "$WORKBUDDY_TARGET_DIR"; do
  mkdir -p "$TARGET_DIR"
  LINK_PATH="$TARGET_DIR/auto-pic"
  ln -sfn "$SKILL_DIR" "$LINK_PATH"
  echo "✅ Linked auto-pic skill: $LINK_PATH -> $SKILL_DIR"
done
