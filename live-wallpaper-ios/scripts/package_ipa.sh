#!/bin/bash
# 打包未签名 IPA（真机 arm64 · Release），并把本地已同步的壁纸包一起打进 App。
# 用法：
#   ./scripts/package_ipa.sh                 # 输出到 <repo>/output/ipa/LiveWallpaper-unsigned.ipa
#   ./scripts/package_ipa.sh -o /path/app.ipa
# 注意：未签名 IPA 不能直接安装，需要用 Sideloadly / AltStore / Apple Configurator + 自己的
# Apple ID 重新签名，或在 Xcode 里用开发者账号 Archive 导出已签名 IPA。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_DIR="$(cd "$PROJECT_DIR/.." && pwd)"
PROJECT="$PROJECT_DIR/LiveWallpaper.xcodeproj"
SCHEME="LiveWallpaper"
CONFIGURATION="Release"
BUNDLE_ID="com.livephotomaker.wallpaper"

OUTPUT="$REPO_DIR/output/ipa/LiveWallpaper-unsigned.ipa"
BUILD_DIR="${TMPDIR:-/tmp}/livewallpaper-ipa-build"

usage() {
  cat <<'EOF'
用法: ./scripts/package_ipa.sh [选项]

选项:
  -o, --output <path>     输出的 IPA 路径（默认: <repo>/output/ipa/LiveWallpaper-unsigned.ipa）
  -b, --build-dir <path>  构建缓存目录（默认: $TMPDIR/livewallpaper-ipa-build）
  -h, --help              显示这份帮助

行为:
  - 以 Release + generic/platform=iOS + CODE_SIGNING_ALLOWED=NO 构建 arm64 真机 App
  - 自动打入 LiveWallpaper/Resources/Packs/ 下已同步的壁纸包（先跑 scripts/sync_packs.sh）
  - 封装为 Payload/LiveWallpaper.app 的标准 IPA 结构并做完整性校验
  - 构建完成后打印 IPA 路径、体积、bundle id、版本、架构和包内素材数量
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--output)
      [[ $# -ge 2 ]] || { echo "错误: $1 需要一个路径参数" >&2; exit 2; }
      OUTPUT="$2"; shift 2 ;;
    -b|--build-dir)
      [[ $# -ge 2 ]] || { echo "错误: $1 需要一个目录参数" >&2; exit 2; }
      BUILD_DIR="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "错误: 未知参数 $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$OUTPUT" in
  /*) ;;
  *) OUTPUT="$PWD/$OUTPUT" ;;
esac

mkdir -p "$BUILD_DIR" "$(dirname "$OUTPUT")"
LOG="$BUILD_DIR/xcodebuild.log"
PACKS_DIR="$PROJECT_DIR/LiveWallpaper/Resources/Packs"
PACK_COUNT="$(find "$PACKS_DIR" -mindepth 2 -maxdepth 2 -name manifest.json 2>/dev/null | wc -l | tr -d ' ')"
if [[ "$PACK_COUNT" == "0" ]]; then
  echo "提示: $PACKS_DIR 下没有壁纸包，App 将只显示空状态。可先运行 scripts/sync_packs.sh 再重新打包。" >&2
fi

echo "==> 编译 Release (arm64, 未签名)…"
if ! xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR/derived" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build >"$LOG" 2>&1; then
  echo "错误: 编译失败，日志末尾如下：" >&2
  grep -E "error:|BUILD FAILED|fatal" "$LOG" | head -20 >&2 || tail -30 "$LOG" >&2
  exit 1
fi
SWIFT_WARNINGS="$(grep -c "warning: .*\.swift" "$LOG" || true)"

APP="$BUILD_DIR/derived/Build/Products/$CONFIGURATION-iphoneos/$SCHEME.app"
[[ -x "$APP/$SCHEME" ]] || { echo "错误: 没找到构建产物 $APP" >&2; exit 1; }

echo "==> 封装 IPA…"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/livewallpaper-ipa.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"
# 清理不应随包分发的杂项文件
find "$STAGE/Payload" \( -name '.DS_Store' -o -name '.gitignore' \) -delete 2>/dev/null >/dev/null || true

rm -f "$OUTPUT"
(cd "$STAGE" && COPYFILE_DISABLE=1 zip -qry -X "$OUTPUT" Payload)

echo "==> 校验…"
unzip -tq "$OUTPUT" >/dev/null
unzip -l "$OUTPUT" | grep -q "Payload/$SCHEME.app/$SCHEME$" || { echo "错误: IPA 内缺少可执行文件 $SCHEME" >&2; exit 1; }

BUNDLE_ID_IN_IPA="$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Info.plist")"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw "$APP/Info.plist")"
MIN_OS="$(plutil -extract MinimumOSVersion raw "$APP/Info.plist")"
ARCHS="$(lipo -info "$APP/$SCHEME" 2>/dev/null | sed -E 's/.*: //')"
IPA_SIZE="$(du -h "$OUTPUT" | awk '{print $1}')"
PACKS_IN_IPA="$(unzip -l "$OUTPUT" | grep -c "Payload/$SCHEME.app/Packs/.*/manifest.json" || true)"
if [[ -n "$(find "$STAGE/Payload/$SCHEME.app" -name 'embedded.mobileprovision' 2>/dev/null || true)" ]]; then
  echo "错误: 产物意外包含描述文件，不是未签名构建" >&2; exit 1
fi

# 去除构建过程残留的签名属性：确认未签名状态（codesign 应报 not signed）
if codesign -dv "$APP" >/dev/null 2>&1; then
  SIGN_STATE="可能带签名（请用 Xcode 重签前检查）"
else
  SIGN_STATE="未签名"
fi

echo ""
echo "IPA:        $OUTPUT"
echo "体积:       $IPA_SIZE"
echo "Bundle ID:  $BUNDLE_ID_IN_IPA"
echo "版本:       $VERSION ($BUILD_NUMBER)"
echo "最低系统:   iOS $MIN_OS"
echo "架构:       $ARCHS"
echo "签名状态:   $SIGN_STATE"
echo "包内素材:   $PACKS_IN_IPA 个壁纸包"
echo "Swift 告警: $SWIFT_WARNINGS"
echo ""
echo "提示: 需要重新签名后才能装到非越狱 iPhone（任选其一）："
echo "  1) Sideloadly: 用 Apple ID 重签 IPA 并通过数据线安装（免费账号每 7 天续签）"
echo "  2) AltStore:   电脑端 AltServer 安装后，手机端续签"
echo "  3) Xcode:      打开 live-wallpaper-ios/LiveWallpaper.xcodeproj，选择 Team 后真机运行或 Archive 导出"
