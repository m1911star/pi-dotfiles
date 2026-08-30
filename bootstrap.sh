#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# pi-dotfiles 新机引导脚本
#
#   curl -fsSL https://raw.githubusercontent.com/m1911star/pi-dotfiles/main/bootstrap.sh | bash
#
# 或者手动:
#   git clone https://github.com/m1911star/pi-dotfiles.git ~/pi-dotfiles
#   ~/pi-dotfiles/bootstrap.sh
# ─────────────────────────────────────────────────────────────
set -euo pipefail

REPO_URL="${PI_DOTFILES_REPO:-https://github.com/m1911star/pi-dotfiles.git}"
REPO_DIR="${PI_DOTFILES_DIR:-$HOME/pi-dotfiles}"

bold() { printf '\033[1m%s\033[0m\n' "$1"; }
info() { printf '  \033[2m·\033[0m %s\n' "$1"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$1"; }
die()  { printf '\n\033[31m错误\033[0m: %s\n\n' "$1" >&2; exit 1; }

echo
bold "pi-dotfiles 引导"

# ── 1. 依赖检查 ──────────────────────────────────────────────
bold $'\n检查依赖'
command -v git  >/dev/null || die "git 未安装"
ok "git $(git --version | awk '{print $3}')"

command -v node >/dev/null || die "node 未安装。建议先装 fnm/nvm 再装 node >= 20"
NODE_MAJOR=$(node -p 'process.versions.node.split(".")[0]')
[ "$NODE_MAJOR" -ge 20 ] || die "node 版本过低 ($(node -v))，需要 >= 20"
ok "node $(node -v)"

command -v npm >/dev/null || die "npm 未安装"
ok "npm $(npm -v)"

# ── 2. 拉取仓库 ──────────────────────────────────────────────
bold $'\n获取仓库'
if [ -d "$REPO_DIR/.git" ]; then
  info "已存在，拉取更新: $REPO_DIR"
  git -C "$REPO_DIR" pull --ff-only || warn "pull 失败，继续使用本地版本"
else
  info "clone → $REPO_DIR"
  git clone --depth 1 "$REPO_URL" "$REPO_DIR"
fi
ok "$REPO_DIR"
chmod +x "$REPO_DIR/bin/pi-sync" 2>/dev/null || true

# ── 3. 安装 pi 本体 ──────────────────────────────────────────
bold $'\n安装 pi'
PI_PKG="@earendil-works/pi-coding-agent"
WANT_VERSION=$(node -e "try{console.log(require('$REPO_DIR/manifest.json').pi.version)}catch(e){console.log('')}" 2>/dev/null || echo '')

if command -v pi >/dev/null; then
  CUR=$(pi --version 2>/dev/null || echo unknown)
  ok "pi 已安装 ($CUR)"
  if [ -n "$WANT_VERSION" ] && [ "$CUR" != "$WANT_VERSION" ]; then
    warn "仓库记录版本为 $WANT_VERSION，如需对齐: npm i -g ${PI_PKG}@${WANT_VERSION}"
  fi
else
  if [ -n "$WANT_VERSION" ]; then
    info "npm i -g ${PI_PKG}@${WANT_VERSION}"
    npm i -g "${PI_PKG}@${WANT_VERSION}"
  else
    info "npm i -g ${PI_PKG}"
    npm i -g "${PI_PKG}"
  fi
  ok "pi $(pi --version 2>/dev/null || echo installed)"
fi

# ── 4. 本机专属配置 ──────────────────────────────────────────
bold $'\n本机专属配置'
if [ -f "$REPO_DIR/local.overrides.json" ]; then
  ok "local.overrides.json 已存在"
else
  cp "$REPO_DIR/local.overrides.example.json" "$REPO_DIR/local.overrides.json"
  ok "已生成空的 local.overrides.json（无任何本机覆盖）"
  info "本机如需代理等专属配置，编辑后重跑 apply："
  info "  \$EDITOR $REPO_DIR/local.overrides.json"
  info "  node $REPO_DIR/bin/pi-sync apply"
  info "写法见 README「机器专属配置怎么办」一节"
fi

# ── 5. 还原 ──────────────────────────────────────────────────
bold $'\n还原配置'
node "$REPO_DIR/bin/pi-sync" apply "$@"

# ── 6. 便捷入口 ──────────────────────────────────────────────
bold $'\n可选: 加个 shell 别名'
echo "  alias pi-sync='node $REPO_DIR/bin/pi-sync'"
echo
