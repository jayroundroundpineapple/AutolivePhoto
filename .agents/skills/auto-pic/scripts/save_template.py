#!/usr/bin/env python3
"""
Persists a new scene category and/or scene template (reference image + template.json)
into `<repo>/templates/` so both the auto-pic Skill and LivePhotoMaker.app pick it up.
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import time
from datetime import datetime, timezone
from pathlib import Path


def find_templates_root() -> Path:
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "templates"
        if (candidate / "categories.json").is_file():
            return candidate
    raise FileNotFoundError("Could not locate templates/categories.json above save_template.py")


def slugify(text: str, fallback: str) -> str:
    cleaned = re.sub(r"[^a-z0-9]+", "_", text.lower()).strip("_")
    return cleaned or f"{fallback}_{int(time.time()) % 100000}"


def main() -> int:
    parser = argparse.ArgumentParser(description="Save a new scene template (and optional category) into templates/")
    parser.add_argument("--image", required=True, help="Path to the reference photo")
    parser.add_argument("--name", required=True, help="Display name of the template (e.g. 卧室穿衣镜自拍)")
    parser.add_argument("--category-id", required=True, help="Category id (e.g. dining, mirror_selfie, or custom)")
    parser.add_argument("--category-name", default="", help="Display name if creating a brand new category")
    parser.add_argument("--category-icon", default="sparkles", help="SF Symbol name for new category")
    parser.add_argument("--template-id", default="", help="Optional explicit folder id")
    parser.add_argument("--scene-tag", default="", help="Short scene tag (e.g. 食堂, 居家, 自拍)")
    parser.add_argument("--locked", required=True, help="Locked background/props/lighting rules in English")
    parser.add_argument("--variable", required=True, help="Variable subject/dishes/outfit rules in English")
    parser.add_argument("--container-rule", default="", help="Container or framing rule")
    parser.add_argument("--motion", default="handheld", choices=["handheld", "focus_pull", "steaming", "zoom_in", "sunlight", "dolly_hold"])
    parser.add_argument("--aspect-ratio", default="3:4")
    parser.add_argument("--allow-multi-container", action="store_true")
    parser.add_argument("--min-containers", type=int, default=1)
    parser.add_argument("--max-containers", type=int, default=1)
    args = parser.parse_args()

    src_img = Path(args.image).expanduser().resolve()
    if not src_img.is_file():
        raise FileNotFoundError(f"Reference image does not exist: {src_img}")

    root = find_templates_root()
    cat_file = root / "categories.json"
    categories = json.loads(cat_file.read_text(encoding="utf-8"))

    cat_id = slugify(args.category_id, "cat")
    if not any(c["id"] == cat_id for c in categories):
        cat_name = args.category_name.strip() or args.category_id
        categories.append({
            "id": cat_id,
            "nameZh": cat_name,
            "nameEn": cat_name,
            "iconName": args.category_icon,
            "sortOrder": max((c.get("sortOrder", 0) for c in categories), default=0) + 1,
        })
        cat_file.write_text(json.dumps(categories, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    tpl_id = slugify(args.template_id or args.name, "tpl")
    tpl_dir = root / cat_id / tpl_id
    tpl_dir.mkdir(parents=True, exist_ok=True)

    ext = src_img.suffix.lower() or ".jpg"
    ref_filename = f"reference{ext}"
    shutil.copy2(src_img, tpl_dir / ref_filename)

    payload = {
        "id": tpl_id,
        "name": args.name,
        "categoryId": cat_id,
        "sceneTag": args.scene_tag or args.name,
        "referenceImages": [ref_filename],
        "lockedElements": args.locked,
        "variableRules": args.variable,
        "containerRule": args.container_rule or "Keep natural composition and realistic object proportions.",
        "preferredMotionTemplate": args.motion,
        "aspectRatio": args.aspect_ratio,
        "allowMultiContainer": bool(args.allow_multi_container),
        "minContainers": args.min_containers,
        "maxContainers": max(args.min_containers, args.max_containers),
        "createdAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    tpl_json_path = tpl_dir / "template.json"
    tpl_json_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({
        "status": "saved",
        "category_id": cat_id,
        "template_id": tpl_id,
        "template_json": str(tpl_json_path),
        "reference_image": str(tpl_dir / ref_filename),
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
