#!/usr/bin/env bash
set -euo pipefail

# Koma Mac Catalyst (Apple Silicon arm64) 一键构建与自定义背景双击安装 .dmg 打包脚本
# 用法：
#   ./scripts/build-mac-dmg.sh           # 默认本地 ad-hoc 签名（永不过期）
#   ./scripts/build-mac-dmg.sh --team    # 使用 project.yml 中的 Apple ID Team 自动签名

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${SHELL_DIR}/build/mac-catalyst"
STAGE_DIR="${BUILD_DIR}/dmg-stage"
DIST_DIR="${SHELL_DIR}/dist"
APP_DISPLAY_NAME="Koma"
INSTALLER_APP_NAME="双击安装 Koma.app"
DMG_NAME="Koma-macOS-arm64.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"
RW_DMG_PATH="${BUILD_DIR}/Koma-rw.dmg"

BG_SRC="${SHELL_DIR}/Resources/mac-dmg-bg.png"
ICON_SRC="${SHELL_DIR}/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

SIGN_MODE="adhoc"
if [[ "${1:-}" == "--team" ]]; then
  SIGN_MODE="team"
fi

cd "${SHELL_DIR}"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "❌ 未检测到 xcodebuild，请在已安装 Xcode 的 Mac 上运行此脚本。"
  exit 1
fi

if [[ ! -f "${BG_SRC}" ]]; then
  echo "❌ 缺少安装页面背景图：${BG_SRC}"
  exit 1
fi

if command -v xcodegen >/dev/null 2>&1; then
  echo "▸ [1/5] 重新生成 Xcode 工程 (xcodegen generate)..."
  xcodegen generate
else
  echo "⚠️ 未安装 xcodegen，跳过生成步骤（直接使用现有 Koma.xcodeproj）。"
fi

echo "▸ [2/5] 编译 Apple Silicon Mac Catalyst Release 包 (${SIGN_MODE})..."
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}" "${DIST_DIR}"

XCODEBUILD_ARGS=(
  -project Koma.xcodeproj
  -scheme Koma
  -configuration Release
  -destination "generic/platform=macOS,variant=Mac Catalyst"
  -derivedDataPath "${BUILD_DIR}/DerivedData"
  ARCHS=arm64
  ONLY_ACTIVE_ARCH=NO
  SUPPORTS_MACCATALYST=YES
)

if [[ "${SIGN_MODE}" == "adhoc" ]]; then
  XCODEBUILD_ARGS+=(
    CODE_SIGN_STYLE=Manual
    CODE_SIGN_IDENTITY="-"
    CODE_SIGNING_REQUIRED=NO
    CODE_SIGNING_ALLOWED=YES
    DEVELOPMENT_TEAM=""
    PROVISIONING_PROFILE_SPECIFIER=""
  )
else
  XCODEBUILD_ARGS+=(-allowProvisioningUpdates)
fi

xcodebuild "${XCODEBUILD_ARGS[@]}" build

BUILT_APP="${BUILD_DIR}/DerivedData/Build/Products/Release-maccatalyst/Koma.app"
if [[ ! -d "${BUILT_APP}" ]]; then
  echo "❌ 未找到编译产物：${BUILT_APP}"
  exit 1
fi

echo "▸ [3/5] 组装隐藏载体 .payload/${APP_DISPLAY_NAME}.app 与双击安装器「${INSTALLER_APP_NAME}」..."
rm -rf "${STAGE_DIR}"
mkdir -p "${STAGE_DIR}/.payload" "${STAGE_DIR}/.background"

cp -R "${BUILT_APP}" "${STAGE_DIR}/.payload/${APP_DISPLAY_NAME}.app"
if [[ "${SIGN_MODE}" == "adhoc" ]]; then
  codesign --force --deep --sign - "${STAGE_DIR}/.payload/${APP_DISPLAY_NAME}.app"
fi

# 准备 Retina 背景图（1320×880 @144DPI → Finder 660×440 pt 清晰渲染）
cp "${BG_SRC}" "${STAGE_DIR}/.background/bg.png"
sips -s dpiWidth 144 -s dpiHeight 144 "${STAGE_DIR}/.background/bg.png" >/dev/null 2>&1 || true

# 生成 Koma .icns 图标供双击安装器使用
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
ICNS_PATH="${BUILD_DIR}/AppIcon.icns"
mkdir -p "${ICONSET_DIR}"
if [[ -f "${ICON_SRC}" ]]; then
  for sz in 16 32 128 256 512; do
    sips -z "${sz}" "${sz}" "${ICON_SRC}" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "${sz2}" "${sz2}" "${ICON_SRC}" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "${ICONSET_DIR}" -o "${ICNS_PATH}"
fi

# 创建双击安装器 App 包（放在 DMG 窗口正中央）
INSTALLER_DIR="${STAGE_DIR}/${INSTALLER_APP_NAME}"
mkdir -p "${INSTALLER_DIR}/Contents/MacOS" "${INSTALLER_DIR}/Contents/Resources"

if [[ -f "${ICNS_PATH}" ]]; then
  cp "${ICNS_PATH}" "${INSTALLER_DIR}/Contents/Resources/AppIcon.icns"
fi

cat > "${INSTALLER_DIR}/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>双击安装 Koma</string>
  <key>CFBundleDisplayName</key>
  <string>双击安装 Koma</string>
  <key>CFBundleIdentifier</key>
  <string>com.selfuse.koma.installer</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleExecutable</key>
  <string>install-koma</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST

cat > "${INSTALLER_DIR}/Contents/MacOS/install-koma" << 'INSTALLER_SH'
#!/usr/bin/env bash
set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
SRC_APP="${SELF_DIR}/.payload/Koma.app"
DST_APP="/Applications/Koma.app"

if [[ ! -d "${SRC_APP}" ]]; then
  osascript -e 'display dialog "未找到 Koma 安装包内容，请重新挂载 DMG 后再试。" with title "安装失败" buttons {"好"} default button "好" with icon stop'
  exit 1
fi

# 若 Koma 正在运行，先安全退出（避免用 AppleScript 查找 application "Koma" 弹出「Koma 在哪里？」）
pkill -x "Koma" >/dev/null 2>&1 || true
pkill -f "/Applications/Koma.app/Contents/MacOS/" >/dev/null 2>&1 || true
sleep 0.3

install_ok=false
if [[ -w "/Applications" ]]; then
  rm -rf "${DST_APP}"
  if ditto "${SRC_APP}" "${DST_APP}"; then
    xattr -dr com.apple.quarantine "${DST_APP}" >/dev/null 2>&1 || true
    install_ok=true
  fi
fi

if [[ "${install_ok}" != "true" ]]; then
  if osascript -e "do shell script \"rm -rf '/Applications/Koma.app' && ditto '${SRC_APP}' '/Applications/Koma.app' && xattr -dr com.apple.quarantine '/Applications/Koma.app' || true\" with administrator privileges"; then
    install_ok=true
  fi
fi

if [[ "${install_ok}" != "true" ]]; then
  osascript -e 'display dialog "安装已取消或没有权限写入「应用程序」目录。" with title "安装 Koma" buttons {"好"} default button "好" with icon caution'
  exit 1
fi

CHOICE="$(osascript -e 'button returned of (display dialog "Koma 已成功安装到「应用程序」！\n\n若首次打开提示无法验证开发者，请在「系统设置 → 隐私与安全性」中点击「仍要打开」。" with title "安装完成" buttons {"完成", "立即打开"} default button "立即打开")' 2>/dev/null || echo "完成")"

if [[ "${CHOICE}" == "立即打开" ]]; then
  open "${DST_APP}"
fi
INSTALLER_SH

chmod +x "${INSTALLER_DIR}/Contents/MacOS/install-koma"
codesign --force --deep --sign - "${INSTALLER_DIR}" >/dev/null 2>&1 || true

echo "▸ [4/5] 写入 DMG 背景图与 Finder 居中图标布局..."
# 先卸载之前可能仍挂载着的旧 Koma 卷，避免 Finder 命中旧只读卷报 -10006 错误
for vol in /Volumes/"${APP_DISPLAY_NAME}"*; do
  if [[ -d "${vol}" ]]; then
    hdiutil detach "${vol}" -quiet 2>/dev/null || hdiutil detach "${vol}" -force 2>/dev/null || true
  fi
done

rm -f "${RW_DMG_PATH}" "${DMG_PATH}"
hdiutil create \
  -volname "${APP_DISPLAY_NAME}" \
  -srcfolder "${STAGE_DIR}" \
  -ov \
  -format UDRW \
  "${RW_DMG_PATH}"

MOUNT_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "${RW_DMG_PATH}")"
MOUNT_DEV="$(echo "${MOUNT_OUT}" | awk '/\/Volumes\//{print $1; exit}')"
MOUNT_DIR="$(echo "${MOUNT_OUT}" | awk -F'\t' '/\/Volumes\//{print $NF; exit}')"

if [[ -n "${MOUNT_DIR}" ]]; then
  chflags hidden "${MOUNT_DIR}/.payload" "${MOUNT_DIR}/.background" 2>/dev/null || true
  VOL_NAME="$(basename "${MOUNT_DIR}")"

  # 配置 Finder 窗口尺寸（660×440 内容区）、Retina 背景图与居中图标坐标
  osascript << APPLESCRIPT
tell application "Finder"
  tell disk "${VOL_NAME}"
    open
    delay 0.8
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 140, 860, 608}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 108
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:bg.png"
    set position of item "${INSTALLER_APP_NAME}" of container window to {328, 198}
    try
      set position of item ".background" of container window to {100, 820}
    end try
    try
      set position of item ".payload" of container window to {260, 820}
    end try
    try
      set position of item ".fseventsd" of container window to {420, 820}
    end try
    update without registering applications
    delay 1
    close
    open
    delay 0.8
    close
  end tell
end tell
APPLESCRIPT

  sync
  sleep 1
  hdiutil detach "${MOUNT_DEV}" -quiet || hdiutil detach "${MOUNT_DEV}" -force
fi

echo "▸ [5/5] 压缩生成最终安装包 ${DMG_PATH}..."
hdiutil convert "${RW_DMG_PATH}" -format UDZO -imagekey zlib-level=9 -o "${DMG_PATH}"
rm -f "${RW_DMG_PATH}"

echo ""
echo "✅ 打包完成：${DMG_PATH}"
echo "   双击打开 DMG 后，直接双击居中图标「安装 Koma」即可自动安装到应用程序。"
echo "   若首次打开提示无法验证开发者，在「系统设置 → 隐私与安全性」中点击「仍要打开」即可。"
