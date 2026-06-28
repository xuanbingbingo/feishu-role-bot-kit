#!/usr/bin/env bash
# ============================================================
# add-bot.sh —— 往飞书加一个独立角色 bot（cc-connect 底座）
# 全流程：建角色目录(人设+记忆纪律) → 扫码 onboarding 自动建飞书应用
#         → patch config.toml → 重启 cc-connect → 验收
#
# 环境变量（可选）：
#   CC_BOTS_DIR        角色根目录       默认 ~/cc-bots
#   CC_CONFIG          cc-connect 配置  默认 ~/.cc-connect/config.toml
#   CC_LAUNCHD_LABEL   launchd 标签     有则用 launchctl 重启；否则用 start 脚本
# ============================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# install.sh 把 node/cc-connect/ffmpeg 装进 ~/.local/bin；若当前 shell 还没把它加进
# PATH（如刚装完没 reload），这里兜底补上，否则下面的 cc-connect 检测会误报未安装。
export PATH="$HOME/.local/bin:$PATH"
CC_BOTS_DIR="${CC_BOTS_DIR:-$HOME/cc-bots}"
CC_CONFIG="${CC_CONFIG:-$HOME/.cc-connect/config.toml}"

bold() { printf '\033[1m%s\033[0m\n' "$1"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$1"; }
warn() { printf '\033[33m! %s\033[0m\n' "$1"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$1"; exit 1; }

command -v cc-connect >/dev/null 2>&1 || die "未安装 cc-connect，请先跑 ./install.sh"
[ -f "$CC_CONFIG" ] || warn "未找到 ${CC_CONFIG}（首次用 cc-connect 时它会生成；onboarding 也会创建）"

bold "==> 新增飞书角色 bot"

# ---------- 1. 三要素 ----------
read -rp "角色名（中文显示名，如 B站专家）: " ROLE_NAME
[ -n "$ROLE_NAME" ] || die "角色名不能为空"

read -rp "目录 slug（英文小写，如 bilibili）: " SLUG
[[ "$SLUG" =~ ^[a-z0-9_-]+$ ]] || die "slug 只能是小写字母/数字/-/_"

BOT_DIR="$CC_BOTS_DIR/$SLUG"
[ -d "$BOT_DIR" ] && die "角色目录已存在：${BOT_DIR}（换个 slug，或先删除）"

echo
bold "可选示例人设（personas/）："
PERSONAS=(); while IFS= read -r _p; do PERSONAS+=("$_p"); done < <(ls "$HERE/personas/"*.md 2>/dev/null | xargs -n1 basename)
i=1; for p in "${PERSONAS[@]}"; do echo "  $i) $p"; i=$((i+1)); done
echo "  c) 自定义：手动填一个人设文件的绝对路径"
read -rp "选人设 [1-${#PERSONAS[@]}/c]: " PCHOICE

if [ "$PCHOICE" = "c" ]; then
  read -rp "人设文件绝对路径: " CUSTOM_PERSONA
  [ -f "$CUSTOM_PERSONA" ] || die "找不到文件：$CUSTOM_PERSONA"
  PERSONA_SRC="$CUSTOM_PERSONA"
else
  idx=$((PCHOICE-1))
  [ "$idx" -ge 0 ] && [ "$idx" -lt "${#PERSONAS[@]}" ] || die "选择无效"
  PERSONA_SRC="$HERE/personas/${PERSONAS[$idx]}"
fi

read -rp "模型 [sonnet]: " MODEL; MODEL="${MODEL:-sonnet}"
read -rp "管理员标识 admin_from（飞书里你的名字，可留空）: " ADMIN

# ---------- 2. 建目录骨架 ----------
bold "==> 建角色目录：$BOT_DIR"
mkdir -p "$BOT_DIR/.claude"
mkdir -p "$CC_BOTS_DIR/_shared"

PERSONA_DST="$BOT_DIR/persona.md"
cp "$PERSONA_SRC" "$PERSONA_DST"
ok "人设已复制到 $PERSONA_DST"

SHARED_MEM="$CC_BOTS_DIR/_shared/memory.md"
PRIVATE_MEM="$BOT_DIR/memory.md"

# 公共记忆（不存在才建）
if [ ! -f "$SHARED_MEM" ]; then
  cp "$HERE/templates/shared-memory.md.tpl" "$SHARED_MEM"
  ok "已建公共记忆 $SHARED_MEM"
fi

# 私有记忆
sed "s|{{ROLE_NAME}}|$ROLE_NAME|g" "$HERE/templates/memory.md.tpl" > "$PRIVATE_MEM"

# 角色 CLAUDE.md（绝对路径最稳，用 | 作分隔避免路径斜杠冲突）
sed -e "s|{{ROLE_NAME}}|$ROLE_NAME|g" \
    -e "s|{{PERSONA_IMPORT}}|$PERSONA_DST|g" \
    -e "s|{{SHARED_MEMORY}}|$SHARED_MEM|g" \
    -e "s|{{PRIVATE_MEMORY}}|$PRIVATE_MEM|g" \
    "$HERE/templates/CLAUDE.md.tpl" > "$BOT_DIR/.claude/CLAUDE.md"
ok "已生成 $BOT_DIR/.claude/CLAUDE.md"

# ---------- 3. 扫码 onboarding（建应用 + 拿凭据；不依赖 cc-connect 写 config）----------
PROJECT="$SLUG-feishu"
QR="$HERE/qr-$SLUG.png"
ONBOARD_LOG="/tmp/feishu-$SLUG-onboard.log"
mkdir -p "$(dirname "$CC_CONFIG")"
echo
bold "==> 扫码 onboarding：在你的飞书企业里自动建应用"
echo "即将生成二维码，请用【手机飞书】扫码授权（自动建应用+配权限+订阅长连接事件）。"
read -rp "回车开始（Ctrl-C 取消）..." _

rm -f "$QR"
cd "$(dirname "$CC_CONFIG")" 2>/dev/null || cd "$HOME"
set +e
cc-connect feishu new --project "$PROJECT" --qr-image "$QR" --timeout 600 --debug 2>&1 | tee "$ONBOARD_LOG" &
ONBOARD_PID=$!
# 等二维码生成后弹出
for _ in $(seq 1 30); do [ -f "$QR" ] && break; sleep 1; done
[ -f "$QR" ] && { command -v open >/dev/null && open "$QR" || echo "二维码已存到 ${QR}，请手动打开扫码"; }
wait "$ONBOARD_PID"
set -e

# cc-connect 部分版本对空/缺失的 config.toml 写入会失败甚至 panic（index out of range），
# 所以这里不依赖它写 config，改为从 onboarding 日志抠出应用凭据，由本脚本按模板落地——最稳。
CREDS_LINE="$(grep -oE '"client_id":"[^"]+","client_secret":"[^"]+"' "$ONBOARD_LOG" 2>/dev/null | tail -1)"
APP_ID="$(printf '%s' "$CREDS_LINE" | sed -E 's/.*"client_id":"([^"]+)".*/\1/')"
APP_SECRET="$(printf '%s' "$CREDS_LINE" | sed -E 's/.*"client_secret":"([^"]+)".*/\1/')"
if [ -z "$APP_ID" ] || [ -z "$APP_SECRET" ]; then
  warn "onboarding 没拿到应用凭据（client_id/client_secret），可能是没扫码或超时。"
  warn "若你已有飞书应用凭据，可手动落地：把 templates/project-block.toml.tpl 填好追加到 ${CC_CONFIG} 再重启。"
  die "onboarding 未成功，已建好的目录保留在 ${BOT_DIR}。"
fi
ok "onboarding 成功，已获取应用凭据（app_id=${APP_ID}）"

# ---------- 4. 落地 config.toml（按模板渲染完整角色块，无需再 patch）----------
bold "==> 写入 config.toml：$CC_CONFIG"
if [ -f "$CC_CONFIG" ] && grep -qE "^[[:space:]]*name[[:space:]]*=[[:space:]]*\"$PROJECT\"[[:space:]]*$" "$CC_CONFIG"; then
  warn "config 里已存在 project \"${PROJECT}\"，跳过写入（如需重配请先手动删除该块）。"
else
  [ -f "$CC_CONFIG" ] && cp "$CC_CONFIG" "$CC_CONFIG.bak.$(date +%s)"
  # 模板已是最终形态（work_dir / model / 流式三项 / reply_to_trigger），直接渲染追加
  BLOCK="$(sed \
      -e "s|{{SLUG}}|$SLUG|g" \
      -e "s|{{ADMIN}}|$ADMIN|g" \
      -e "s|{{MODEL}}|$MODEL|g" \
      -e "s|{{BOT_DIR}}|$BOT_DIR|g" \
      -e "s|{{APP_ID}}|$APP_ID|g" \
      -e "s|{{APP_SECRET}}|$APP_SECRET|g" \
      "$HERE/templates/project-block.toml.tpl")"
  { [ -f "$CC_CONFIG" ] && printf '\n'; printf '%s\n' "$BLOCK"; } >> "$CC_CONFIG"
  ok "已写入角色块到 ${CC_CONFIG}"
fi

# ---------- 5. 启动 / 重启 cc-connect 使新角色生效 ----------
echo
bold "==> 启动/重启 cc-connect"
if cc-connect daemon status 2>/dev/null | grep -qi running; then
  cc-connect daemon restart >/dev/null 2>&1 \
    && ok "已重启 cc-connect（launchd 守护）" \
    || warn "重启失败，请手动：cc-connect daemon restart"
else
  cc-connect daemon install --config "$CC_CONFIG" >/dev/null 2>&1 \
    && ok "已安装并启动 cc-connect（launchd 守护，开机自启）" \
    || warn "自动启动失败，请手动：cc-connect daemon install --config ${CC_CONFIG}"
fi

# ---------- 6. 收尾 ----------
rm -f "$QR"
echo
bold "==> 完成 🎉"
echo "  角色：$ROLE_NAME   project：$PROJECT   目录：$BOT_DIR"
echo "  在飞书里搜「${ROLE_NAME}」即可对话。搜不到 → 去飞书工作台确认该应用对你可见。"
echo "  验收日志：grep -E \"platform ready.*$PROJECT\" ~/.cc-connect/logs/cc-connect.log"
