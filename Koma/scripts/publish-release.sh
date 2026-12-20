#!/usr/bin/env bash
set -euo pipefail

# Koma 一键本地构建并上传 GitHub Release（macOS DMG + iOS unsigned IPA + 可选额外文件如 .mobileconfig）
# 用法：
#   ./scripts/publish-release.sh v1.0.0
#   ./scripts/publish-release.sh v1.0.0 /path/to/extra.mobileconfig

TAG="${1:-v1.0.0}"
shift || true
EXTRA_FILES=("$@")

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST_DIR="${SHELL_DIR}/dist"
DMG_PATH="${DIST_DIR}/Koma-macOS-arm64.dmg"
IPA_PATH="${DIST_DIR}/Koma-iOS-unsigned.ipa"

cd "${SHELL_DIR}"

if ! command -v gh >/dev/null 2>&1; then
  echo "❌ 未检测到 GitHub CLI (gh)，请先运行：brew install gh && gh auth login"
  exit 1
fi

# 清空上次的产物，避免编译失败时把旧文件当成新构建上传
rm -rf "${DIST_DIR}"
mkdir -p "${DIST_DIR}"

echo "▸ [1/3] 构建 macOS Apple Silicon DMG..."
./scripts/build-mac-dmg.sh

echo "▸ [2/3] 构建 iOS unsigned IPA..."
rm -rf "${SHELL_DIR}/build/ios-release" "${IPA_PATH}"
mkdir -p "${SHELL_DIR}/build/ios-release/Payload" "${DIST_DIR}"

xcodebuild \
  -project Koma.xcodeproj \
  -scheme Koma \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "${SHELL_DIR}/build/ios-release/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build

APP_PATH="$(find "${SHELL_DIR}/build/ios-release/DerivedData/Build/Products/Release-iphoneos" -maxdepth 1 -name '*.app' -print -quit)"
if [[ -z "${APP_PATH}" ]]; then
  echo "❌ 未找到编译产物 .app"
  exit 1
fi
cp -R "${APP_PATH}" "${SHELL_DIR}/build/ios-release/Payload/"
(cd "${SHELL_DIR}/build/ios-release" && zip -qry "${IPA_PATH}" Payload)

ASSETS=("${DMG_PATH}" "${IPA_PATH}")
for f in "${EXTRA_FILES[@]+"${EXTRA_FILES[@]}"}"; do
  if [[ -f "$f" ]]; then
    ASSETS+=("$f")
  fi
done

echo "▸ [3/3] 上传到 GitHub Release (${TAG})..."
NOTES="## Koma ${TAG}

### 下载说明
- **macOS (Apple Silicon)**：下载 \`Koma-macOS-arm64.dmg\`，双击打开后运行「双击安装 Koma」即可安装（本地签名永不过期）。首次打开若提示无法验证开发者，请在「系统设置 → 隐私与安全性」中点击「仍要打开」。
- **iOS (iPhone / iPad)**：下载 \`Koma-iOS-unsigned.ipa\`，通过 AltStore / SideStore / Sideloadly / TrollStore 或个人自签证书安装。
"

if gh release view "${TAG}" >/dev/null 2>&1; then
  gh release upload "${TAG}" "${ASSETS[@]}" --clobber
else
  gh release create "${TAG}" "${ASSETS[@]}" --title "Koma ${TAG}" --notes "${NOTES}"
fi

echo "✅ 已发布至 GitHub Release：${TAG}"
gh release view "${TAG}" --json url -q .url
