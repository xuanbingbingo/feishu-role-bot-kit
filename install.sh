#!/usr/bin/env bash
# ============================================================
# feishu-role-bot-kit 一键装依赖
# 自动补齐可安装的依赖：Homebrew / Node / cc-connect / ffmpeg
# 不能替你装的（账号类）：飞书企业号、Claude Code 登录态 —— 见结尾提示
# 主要面向 macOS；Linux 见 README「Linux 用户」一节
# ============================================================
set -euo pipefail

bold() { printf '\033[1m%s\033[0m\n' "$1"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$1"; }
warn() { printf '\033[33m! %s\033[0m\n' "$1"; }
err()  { printf '\033[31m✗ %s\033[0m\n' "$1"; }

bold "==> feishu-role-bot-kit 依赖检查"

OS="$(uname -s)"

# ---------- Homebrew（仅 macOS） ----------
if [ "$OS" = "Darwin" ]; then
  if ! command -v brew >/dev/null 2>&1; then
    warn "未检测到 Homebrew，开始安装（需要你输入密码）..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
  ok "Homebrew 就绪"
fi

# ---------- Node.js（cc-connect 是 npm 包） ----------
if ! command -v node >/dev/null 2>&1; then
  warn "未检测到 Node.js，安装中..."
  if [ "$OS" = "Darwin" ]; then
    brew install node
  else
    err "请先自行安装 Node.js 18+（https://nodejs.org），再重跑本脚本"; exit 1
  fi
fi
NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
if [ "$NODE_MAJOR" -lt 18 ]; then
  warn "Node 版本偏低（$(node -v)），建议 18+。cc-connect 可能要求更高版本。"
fi
ok "Node $(node -v)"

# ---------- cc-connect（核心引擎，公开 npm 包 by chenhg5） ----------
if ! command -v cc-connect >/dev/null 2>&1; then
  warn "安装 cc-connect（npm 全局包）..."
  # 国内网络可解开下一行换淘宝源：
  # npm config set registry https://registry.npmmirror.com
  npm install -g cc-connect
fi
ok "cc-connect $(cc-connect --version 2>/dev/null || echo '已安装')"

# ---------- ffmpeg（发视频时自动压缩到飞书 30MB 上限内） ----------
if ! command -v ffmpeg >/dev/null 2>&1; then
  warn "安装 ffmpeg（发大视频时压缩用，可选）..."
  if [ "$OS" = "Darwin" ]; then brew install ffmpeg || warn "ffmpeg 安装失败，可跳过（不发视频则不需要）"; fi
fi
command -v ffmpeg >/dev/null 2>&1 && ok "ffmpeg 就绪" || warn "ffmpeg 未装（仅影响发视频）"

# ---------- 不能自动装的前置（账号类） ----------
echo
bold "==> 还需你自己准备（脚本无法代办）"

# Claude Code
if command -v claude >/dev/null 2>&1; then
  CLAUDE_VER="$(claude --version 2>/dev/null || true)"
  ok "Claude Code CLI 已安装（${CLAUDE_VER:-ok}）"
  echo "   确认已登录：跑一次 claude 看能否正常对话。"
else
  warn "未检测到 Claude Code CLI。bot 引擎依赖它。"
  echo "   安装并登录：参见 https://docs.claude.com/claude-code （需 Claude 订阅或 API key）"
fi

# 飞书账号
echo
warn "飞书企业号：你需要一个能登录飞书开放平台的企业（个人可免费注册一个企业）。"
echo "   建 bot 时用手机飞书扫码即可，cc-connect 会自动建应用+配权限，无需手动进开放平台。"

echo
bold "==> 依赖就绪。下一步："
echo "   ./add-bot.sh            # 交互式创建第一个角色 bot"
echo "   详见 README.md"
