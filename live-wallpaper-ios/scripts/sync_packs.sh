#!/bin/bash
# 将 wallpaper-pack 产出的编号包同步进 iOS App 资源目录。
# 只复制 manifest.json 与 ios 实况照片对（jpg + mov），并去掉 manifest 里的开发机绝对路径；
# 壁纸包产物仍留在 output/（已被 git 忽略），不进入仓库。
#
# 用法：
#   ./live-wallpaper-ios/scripts/sync_packs.sh
#   ./live-wallpaper-ios/scripts/sync_packs.sh /path/to/wallpaper_packs
#   ./live-wallpaper-ios/scripts/sync_packs.sh /path/to/wallpaper_packs 000001 000252
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="$ROOT/live-wallpaper-ios/LiveWallpaper/Resources/Packs"

if [[ $# -gt 0 && -d "$1" ]]; then
  SRC="$1"
  shift
else
  SRC="${AUTOLIVE_PACKS_DIR:-$ROOT/output/wallpaper_packs}"
fi

python3 - "$SRC" "$DEST" "$@" <<'PY'
import json
import os
import shutil
import sys

src, dest = sys.argv[1], sys.argv[2]
requested = sys.argv[3:]

if not os.path.isdir(src):
    print(f"找不到壁纸包目录：{src}", file=sys.stderr)
    print("请先运行 wallpaper-pack/run_wallpaper_pack.sh 生成编号包，或传入目录：", file=sys.stderr)
    print("  ./live-wallpaper-ios/scripts/sync_packs.sh /path/to/wallpaper_packs", file=sys.stderr)
    sys.exit(1)

if requested:
    skus = requested
else:
    skus = sorted(
        name for name in os.listdir(src)
        if os.path.isfile(os.path.join(src, name, "manifest.json"))
    )

if not skus:
    print(f"在 {src} 中没有找到含 manifest.json 的编号包。", file=sys.stderr)
    sys.exit(1)

os.makedirs(dest, exist_ok=True)
copied = 0

for sku in skus:
    pack = os.path.join(src, sku)
    manifest_path = os.path.join(pack, "manifest.json")
    if not os.path.isfile(manifest_path):
        print(f"跳过 {sku}：缺少 manifest.json", file=sys.stderr)
        continue

    with open(manifest_path, encoding="utf-8") as fh:
        manifest = json.load(fh)

    files = manifest.get("files") or {}
    rels = [files.get("ios_still"), files.get("ios_video")]
    if not all(rels) or not all(os.path.isfile(os.path.join(pack, rel)) for rel in rels):
        print(f"跳过 {sku}：manifest.json 指向的 ios 实况文件不存在", file=sys.stderr)
        continue

    out = os.path.join(dest, sku)
    if os.path.isdir(out):
        shutil.rmtree(out)
    for rel in rels:
        target = os.path.join(out, rel)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy2(os.path.join(pack, rel), target)

    # 不把开发机绝对路径带进 App 包。
    source = manifest.get("source")
    if isinstance(source, dict) and isinstance(source.get("input"), str):
        source["input"] = os.path.basename(source["input"])

    with open(os.path.join(out, "manifest.json"), "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=2)
        fh.write("\n")

    size_mb = sum(os.path.getsize(os.path.join(out, rel)) for rel in rels) / (1024 * 1024)
    print(f"已同步 {sku} · {manifest.get('title', '')} · {size_mb:.1f} MB")
    copied += 1

print(f"完成：{copied} 个编号包 → {dest}")
if copied == 0:
    sys.exit(1)
PY
