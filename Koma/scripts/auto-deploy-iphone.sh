#!/usr/bin/env bash
# 自动监听 GitHub origin/main 新提交 → 拉取 → Xcode 编译 → 无线安装并启动到 Wi-Fi 下的 iPhone
#
# 用法（在 Mac 终端运行）：
#   ./deliverables/04-shell/scripts/auto-deploy-iphone.sh            # 持续监听（默认每 8 秒检查一次）
#   ./deliverables/04-shell/scripts/auto-deploy-iphone.sh --once     # 立即编译并部署一次当前代码
#
# 可选环境变量：
#   DEVICE_MATCH="李攀"          # 匹配设备名称关键词（留空则自动选第一台可用的 iPhone）
#   POLL_INTERVAL=8             # 轮询间隔秒数
#   BUNDLE_ID="com.selfuse.koma"
#   BRANCH=main                 # 监听的目标分支（默认 main，可设为任意分支名）
#   FETCH_TIMEOUT=45            # 单次 git fetch 超时秒数（防止半开连接永久阻塞）
#   LOCK_FILE=/tmp/...          # 防重复实例锁，两个实例同时 xcodebuild 会互相破坏产物

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_DIR="$(cd "$SHELL_DIR/../.." && pwd)"

# 若本机 xcode-select 指向 Command Line Tools（常见情况），xcrun/xcodebuild 会直接报
# "unable to find utility devicectl"，脚本便误判为「未找到 iPhone」。这里优先选用 Xcode。
if ! xcodebuild -version >/dev/null 2>&1 && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

DEVICE_MATCH="${DEVICE_MATCH:-李攀}"
POLL_INTERVAL="${POLL_INTERVAL:-8}"
BUNDLE_ID="${BUNDLE_ID:-com.selfuse.koma}"
DERIVED_DATA="${DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Koma-AutoDeploy}"
RUN_ONCE=0
BRANCH="${BRANCH:-main}"
FETCH_TIMEOUT="${FETCH_TIMEOUT:-45}"
LOCK_FILE="${LOCK_FILE:-/tmp/koma-auto-deploy.${BRANCH//\//-}.lock}"
export GIT_TERMINAL_PROMPT=0
export GIT_HTTP_LOW_SPEED_LIMIT="${GIT_HTTP_LOW_SPEED_LIMIT:-1000}"
export GIT_HTTP_LOW_SPEED_TIME="${GIT_HTTP_LOW_SPEED_TIME:-30}"

for arg in "$@"; do
  case "$arg" in
    --once) RUN_ONCE=1 ;;
    -h|--help)
      sed -n '2,18p' "$0"
      exit 0
      ;;
  esac
done

# 单实例锁（macOS 无 flock，用 mkdir 的原子性实现）
PID_LOCK_DIR="${LOCK_FILE}.d"
if ! mkdir "$PID_LOCK_DIR" 2>/dev/null; then
  holder="$(cat "$PID_LOCK_DIR/pid" 2>/dev/null || true)"
  if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
    echo "已有监听实例在运行（PID ${holder}），本次退出。" >&2
    exit 1
  fi
  rm -rf "$PID_LOCK_DIR"
  mkdir "$PID_LOCK_DIR" 2>/dev/null || { echo "无法获取锁 $PID_LOCK_DIR" >&2; exit 1; }
fi
echo $$ > "$PID_LOCK_DIR/pid"
trap 'rm -rf "$PID_LOCK_DIR"' EXIT INT TERM
trap '' HUP

log() {
  printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"
}

notify() {
  local title="$1"
  local msg="$2"
  osascript -e "display notification \"${msg//\"/\\\"}\" with title \"${title//\"/\\\"}\"" >/dev/null 2>&1 || true
}

# 通过 Xcode 15+ 自带的 devicectl 查找同一 Wi-Fi / USB 下的目标 iPhone
resolve_device() {
  local tmp_json
  tmp_json="$(mktemp /tmp/koma-devices.XXXXXX.json)"

  if ! xcrun devicectl list devices --json-output "$tmp_json" >/dev/null 2>&1; then
    echo "devicectl 无法枚举设备：$(xcrun devicectl list devices 2>&1 | head -n 3 | tr '\n' ' ')" >&2
    rm -f "$tmp_json"
    return 1
  fi

  local parsed
  parsed="$(python3 - "$tmp_json" "$DEVICE_MATCH" <<'PY'
import json, sys

path, keyword = sys.argv[1], sys.argv[2].strip().lower()
data = json.load(open(path, encoding="utf-8"))
devices = data.get("result", {}).get("devices", [])

candidates = []
for d in devices:
    # Xcode 16+ 的 "properties" 字典优先；旧版回退到已弃用的三段式字段
    p = d.get("properties", {}) or {}
    hw = p.get("hardware") or d.get("hardwareProperties", {}) or {}
    props = p.get("software") or d.get("deviceProperties", {}) or {}
    old_props = d.get("deviceProperties", {}) or {}
    conn = p.get("connection") or d.get("connectionProperties", {}) or {}
    if hw.get("platform", hw.get("osPlatform")) != "iOS":
        continue
    if hw.get("fidelity", hw.get("reality")) != "physical":
        continue
    name = old_props.get("name") or hw.get("marketingName", "")
    udid = hw.get("udid", "")
    core_id = d.get("identifier", "")
    pairing = conn.get("pairingState", "")
    tunnel = conn.get("tunnelState") or conn.get("state", "")
    if not udid or not core_id:
        continue
    score = 0
    if keyword and keyword in name.lower():
        score += 100
    if "17" in name.lower() or "pro" in name.lower():
        score += 10
    if pairing == "paired":
        score += 20
    if tunnel in ("connected", "available"):
        score += 15
    candidates.append((score, name, udid, core_id))

if not candidates:
    sys.exit(1)

candidates.sort(key=lambda x: x[0], reverse=True)
_, name, udid, core_id = candidates[0]
print(f"{name}\t{udid}\t{core_id}")
PY
)"
  rm -f "$tmp_json"
  [ -n "$parsed" ] || return 1
  printf '%s\n' "$parsed"
}

deploy_now() {
  local commit_short
  commit_short="$(git -C "$REPO_DIR" rev-parse --short HEAD)"
  local commit_msg
  commit_msg="$(git -C "$REPO_DIR" log -1 --pretty='%s')"

  log "开始部署 $commit_short ($commit_msg)"

  local dev_line
  if ! dev_line="$(resolve_device)"; then
    log "✗ 未找到可用的 iPhone：$(xcodebuild -version 2>&1 | head -n 1)"
    log "  排查：xcode-select -p 需指向 Xcode.app；手机需同一 Wi-Fi、已配对且解锁"
    notify "Koma 部署失败" "未找到目标 iPhone"
    return 1
  fi

  local dev_name dev_udid dev_core_id
  IFS=$'\t' read -r dev_name dev_udid dev_core_id <<< "$dev_line"
  log "目标设备：$dev_name (UDID: $dev_udid)"

  # 工程文件（Koma.xcodeproj）已不入库，只由 project.yml 生成。
  # 每次部署前都重新生成，保证 pbxproj 与磁盘源码始终同步，不会出现源码漏编译。
  if ! command -v xcodegen >/dev/null 2>&1; then
    log "✗ 未安装 xcodegen（brew install xcodegen），无法生成 Xcode 工程"
    notify "Koma 部署失败" "缺少 xcodegen"
    return 1
  fi
  log "生成 Xcode 工程（xcodegen generate）..."
  if ! (cd "$SHELL_DIR" && xcodegen generate >/dev/null); then
    log "✗ xcodegen generate 失败"
    notify "Koma 编译失败" "xcodegen 生成工程失败"
    return 1
  fi

  log "正在编译 Koma（Debug / 真机签名）..."
  if ! xcodebuild \
    -project "$SHELL_DIR/Koma.xcodeproj" \
    -scheme Koma \
    -configuration Debug \
    -destination "id=$dev_udid" \
    -derivedDataPath "$DERIVED_DATA" \
    -allowProvisioningUpdates \
    CODE_SIGN_STYLE=Automatic \
    build 2>&1 | tail -n 25; then
    log "✗ xcodebuild 编译失败"
    notify "Koma 编译失败" "$commit_short 编译出错，请查看终端日志"
    return 1
  fi

  local app_path="$DERIVED_DATA/Build/Products/Debug-iphoneos/Koma.app"
  if [ ! -d "$app_path" ]; then
    log "✗ 未找到编译产物：$app_path"
    notify "Koma 部署失败" "未找到 Koma.app"
    return 1
  fi

  log "正在无线安装到 $dev_name..."
  if ! xcrun devicectl device install app --device "$dev_core_id" "$app_path"; then
    log "✗ 无线安装失败"
    notify "Koma 安装失败" "无法安装到 $dev_name"
    return 1
  fi

  log "正在启动 App ($BUNDLE_ID)..."
  xcrun devicectl device process launch \
    --device "$dev_core_id" \
    --terminate-existing \
    "$BUNDLE_ID" >/dev/null 2>&1 || log "  (启动命令返回非 0，App 可能需手动点开)"

  log "✓ 部署完成：$commit_short 已运行在 $dev_name"
  notify "Koma 已更新并运行" "$commit_short → $dev_name"
}

if [ "$RUN_ONCE" -eq 1 ]; then
  deploy_now
  exit $?
fi

log "启动自动监听：$REPO_DIR (分支 ${BRANCH}，每 ${POLL_INTERVAL}s 检查一次，匹配设备关键词：$DEVICE_MATCH)"
log "按 Ctrl+C 停止（PID $$，锁目录 ${PID_LOCK_DIR}）"

# timeout 命令：macOS 自带 coreutils 时才存在，否则用 perl 兜底
run_with_timeout() {
  local secs="$1"; shift
  if command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$secs" "$@"
  elif command -v timeout >/dev/null 2>&1; then
    timeout "$secs" "$@"
  else
    perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
  fi
}

while true; do
  local_head="$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)"

  cur_branch="$(git -C "$REPO_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  if [ "$cur_branch" != "$BRANCH" ]; then
    if [ "$BRANCH_WARNED" != "$cur_branch" ]; then
      log "当前检出分支为 ${cur_branch}，与监听目标 ${BRANCH} 不一致，跳过本轮（未做任何 pull）"
      BRANCH_WARNED="$cur_branch"
    fi
    sleep "$POLL_INTERVAL"
    continue
  fi
  BRANCH_WARNED=""

  if run_with_timeout "$FETCH_TIMEOUT" git -C "$REPO_DIR" fetch origin "$BRANCH" --quiet 2>/dev/null; then
    remote_head="$(git -C "$REPO_DIR" rev-parse "origin/$BRANCH" 2>/dev/null || true)"
    if [ -n "$remote_head" ] && [ "$local_head" != "$remote_head" ]; then
      log "检测到远端新提交：${local_head:0:7} → ${remote_head:0:7}，开始拉取..."
      if run_with_timeout 90 git -C "$REPO_DIR" pull --ff-only origin "$BRANCH"; then
        deploy_now || log "✗ 部署失败，等待下一轮重试"
      else
        log "✗ git pull --ff-only 失败（超时或本地有未提交修改），跳过本次部署"
        notify "Koma 拉取失败" "pull 超时或本地有冲突"
      fi
    fi
  else
    log "git fetch 超时(${FETCH_TIMEOUT}s)或失败，本轮跳过"
  fi

  sleep "$POLL_INTERVAL"
done
