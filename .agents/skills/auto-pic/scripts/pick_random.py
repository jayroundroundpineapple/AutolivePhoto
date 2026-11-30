#!/usr/bin/env python3
"""
Dynamically scans `<repo>/templates/` (categories, templates, and per-category idea pools)
and prepares ready-to-use image-generation + Live-Photo jobs for the auto-pic Skill.
"""
from __future__ import annotations

import argparse
import json
import random
import sys
from datetime import datetime
from pathlib import Path
from typing import Any

MOTION_ROTATION = [
    "handheld",
    "focus_pull",
    "zoom_in",
    "sunlight",
    "dolly_hold",
]


def find_templates_root() -> Path:
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "templates"
        if (candidate / "categories.json").is_file():
            return candidate
    raise FileNotFoundError("Could not locate templates/categories.json above pick_random.py")


def load_json(path: Path, default: Any) -> Any:
    if not path.is_file():
        return default
    with path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def scan_catalog(templates_root: Path) -> dict[str, Any]:
    categories = load_json(templates_root / "categories.json", [])
    global_recipes = load_json(templates_root / "recipes_pool.json", [])

    category_pools: dict[str, list[dict[str, Any]]] = {}
    all_templates: list[dict[str, Any]] = []

    for cat in sorted(categories, key=lambda c: c.get("sortOrder", 0)):
        cat_id = cat["id"]
        cat_dir = templates_root / cat_id
        pool_path = cat_dir / "pool.json"
        if pool_path.is_file():
            category_pools[cat_id] = load_json(pool_path, [])
        elif cat_id == "dining":
            category_pools[cat_id] = global_recipes
        else:
            category_pools[cat_id] = []

        if not cat_dir.is_dir():
            continue
        for sub in sorted(cat_dir.iterdir()):
            if not sub.is_dir():
                continue
            tpl_path = sub / "template.json"
            if not tpl_path.is_file():
                continue
            tpl = load_json(tpl_path, {})
            ref_files = tpl.get("referenceImages") or ["reference.jpg"]
            ref_path = sub / ref_files[0]
            tpl["_category_name"] = cat.get("nameZh") or cat_id
            tpl["_dir"] = str(sub)
            tpl["_reference_path"] = str(ref_path) if ref_path.is_file() else ""
            all_templates.append(tpl)

    return {
        "templates_root": str(templates_root),
        "categories": categories,
        "templates": all_templates,
        "pools": category_pools,
    }


def match_template(templates: list[dict[str, Any]], query: str) -> dict[str, Any] | None:
    q = query.strip().lower()
    for tpl in templates:
        if tpl.get("id", "").lower() == q or tpl.get("name", "").lower() == q:
            return tpl
    for tpl in templates:
        if q in tpl.get("id", "").lower() or q in tpl.get("name", "").lower() or q in tpl.get("sceneTag", "").lower():
            return tpl
    return None


def pick_ideas(pool: list[dict[str, Any]], count: int, tag_hints: list[str]) -> list[dict[str, Any]]:
    if not pool:
        return []
    hints = [h.strip().lower() for h in tag_hints if h and h.strip()]
    if hints:
        matched = [
            item for item in pool
            if any(h in str(t).lower() for t in item.get("tags", []) for h in hints)
        ]
        others = [item for item in pool if item not in matched]
    else:
        matched = list(pool)
        others = []

    random.shuffle(matched)
    random.shuffle(others)
    combined = matched + others
    if len(combined) >= count:
        return combined[:count]
    out = list(combined)
    while len(out) < count:
        out.append(pool[len(out) % len(pool)])
    return out


def build_brief(tpl: dict[str, Any], target_subject: str) -> str:
    ref_path = tpl.get("_reference_path", "")
    locked = tpl.get("lockedElements", "")
    variable = tpl.get("variableRules", "")
    container = tpl.get("containerRule", "")
    ratio = tpl.get("aspectRatio", "3:4")

    flex_note = ""
    if tpl.get("allowMultiContainer"):
        lo = tpl.get("minContainers", 1)
        hi = tpl.get("maxContainers", 2)
        flex_note = f" Container count can flexibly range from {lo} to {hi} vessels as requested (e.g., 1 bowl only if asked)."

    return (
        f"Edit the reference photo at `{ref_path}` into a realistic, everyday iPhone smartphone photo "
        f"(aspect ratio {ratio}, candid casual snapshot, natural indoor daylight, realistic textures, "
        f"NO glossy studio lighting, NO text overlays, NO watermarks, NO brand logos).\n\n"
        f"LOCKED ELEMENTS (keep consistent with the reference image):\n{locked}\n\n"
        f"VARIABLE RULES:\n{variable}\n{container}{flex_note}\n\n"
        f"NEW CONTENT TO GENERATE:\n{target_subject}"
    )


def choose_motion(tpl: dict[str, Any], idea: dict[str, Any] | None, custom_prompt: str, idx: int, forced: str) -> str:
    if forced != "smart":
        return forced
    text_blob = f"{idea.get('title', '') if idea else ''} {idea.get('promptText', '') if idea else ''} {custom_prompt}"
    if (idea and idea.get("suggestSteaming")) or any(k in text_blob for k in ("汤", "热", "锅", "炖", "煮", "蒸汽", "馄饨", "面")):
        return "steaming"
    if idx == 0 and tpl.get("preferredMotionTemplate"):
        return tpl["preferredMotionTemplate"]
    return MOTION_ROTATION[idx % len(MOTION_ROTATION)]


def main() -> int:
    parser = argparse.ArgumentParser(description="Pick templates and random meal/outfit ideas from templates/")
    parser.add_argument("--list", action="store_true", help="List discovered categories, templates, and pool counts")
    parser.add_argument("--category", default="any", help="Category id (e.g. dining, mirror_selfie, or any)")
    parser.add_argument("--template", default="", help="Optional template id, name, or tag match")
    parser.add_argument("--tag", default="", help="Optional tag filter for templates and idea pool")
    parser.add_argument("--count", type=int, default=1, help="Number of jobs to prepare (1-12)")
    parser.add_argument("--custom-prompt", default="", help="Explicit meal/outfit description override")
    parser.add_argument("--motion", default="smart", help="smart or explicit motion id")
    args = parser.parse_args()

    templates_root = find_templates_root()
    catalog = scan_catalog(templates_root)

    if args.list:
        summary = {
            "templates_root": catalog["templates_root"],
            "categories": [
                {
                    "id": c["id"],
                    "name": c.get("nameZh"),
                    "pool_size": len(catalog["pools"].get(c["id"], [])),
                    "templates": [
                        {
                            "id": t["id"],
                            "name": t["name"],
                            "sceneTag": t.get("sceneTag", ""),
                            "preferredMotion": t.get("preferredMotionTemplate", "handheld"),
                            "allowMultiContainer": t.get("allowMultiContainer", False),
                            "reference_image_path": t.get("_reference_path", ""),
                        }
                        for t in catalog["templates"] if t.get("categoryId") == c["id"]
                    ],
                }
                for c in catalog["categories"]
            ],
        }
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return 0

    count = max(1, min(12, args.count))
    pool_templates = catalog["templates"]
    if args.category != "any":
        pool_templates = [t for t in pool_templates if t.get("categoryId") == args.category]
    if args.tag and not args.template:
        tagged = [t for t in pool_templates if args.tag.lower() in t.get("sceneTag", "").lower()]
        if tagged:
            pool_templates = tagged

    if not pool_templates:
        print(json.dumps({"error": f"No templates found for category='{args.category}'"}, ensure_ascii=False), file=sys.stderr)
        return 1

    chosen_templates: list[dict[str, Any]] = []
    if args.template:
        matched = match_template(pool_templates, args.template) or match_template(catalog["templates"], args.template)
        if not matched:
            print(json.dumps({"error": f"Template '{args.template}' not found"}, ensure_ascii=False), file=sys.stderr)
            return 1
        chosen_templates = [matched] * count
    else:
        shuffled = list(pool_templates)
        random.shuffle(shuffled)
        while len(chosen_templates) < count:
            chosen_templates.extend(shuffled)
        chosen_templates = chosen_templates[:count]

    stamp = datetime.now().strftime("%H%M%S")
    jobs: list[dict[str, Any]] = []
    used_idea_ids: set[str] = set()

    for idx, tpl in enumerate(chosen_templates):
        cat_id = tpl.get("categoryId", "dining")
        cat_pool = [item for item in catalog["pools"].get(cat_id, []) if item.get("id") not in used_idea_ids]
        if not cat_pool:
            cat_pool = catalog["pools"].get(cat_id, [])

        idea = None
        if not (args.custom_prompt.strip() and count == 1):
            picks = pick_ideas(cat_pool, 1, [args.tag, tpl.get("sceneTag", "")])
            if picks:
                idea = picks[0]
                if idea.get("id"):
                    used_idea_ids.add(idea["id"])

        if args.custom_prompt.strip():
            subject = (
                args.custom_prompt.strip()
                if (count == 1 or idea is None)
                else f"{idea['promptText']}（额外要求：{args.custom_prompt.strip()}）"
            )
            idea_title = idea["title"] if idea else args.custom_prompt.strip()[:16]
        elif idea:
            subject = idea["promptText"]
            idea_title = idea["title"]
        else:
            subject = f"Realistic everyday variation for {tpl['name']}"
            idea_title = tpl["name"]

        motion = choose_motion(tpl, idea, args.custom_prompt, idx, args.motion)
        out_name = f"{tpl['id']}_{motion}_{stamp}_{idx + 1:02d}"

        jobs.append({
            "index": idx + 1,
            "category_id": cat_id,
            "template_id": tpl["id"],
            "template_name": tpl["name"],
            "scene_tag": tpl.get("sceneTag", ""),
            "reference_image_path": tpl.get("_reference_path", ""),
            "aspect_ratio": tpl.get("aspectRatio", "3:4"),
            "idea_title": idea_title,
            "idea_prompt": subject,
            "image_generator_brief": build_brief(tpl, subject),
            "recommended_motion": motion,
            "suggested_output_name": out_name,
        })

    print(json.dumps({"jobs": jobs}, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
