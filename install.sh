#!/bin/sh
# almalog のインストールと更新（Linux / macOS）。
#   curl -fsSL https://raw.githubusercontent.com/Yurii7812/almalog/main/install.sh | sh
# ・動作を確かめた版の Neovim を ~/.local/share/almalog/nvim/ に置く（管理者権限は不要。普段の Neovim には混ざらない）
# ・本体を ~/.local/share/almalog/app/ に、起動コマンドを ~/.local/bin/almalog に置く
# もう一度動かすと更新する。ジャーナル（~/almalog/）には触らない。
set -eu

NVIM_VERSION=v0.12.7
# 公式の配布物の sha256
sha_for() {
  case "$1" in
    nvim-linux-x86_64.tar.gz) echo bb488a65a18b75c4bf35f128ac91b962eab845ba0e89685f33609b70f6090a12 ;;
    nvim-linux-arm64.tar.gz) echo 30a7b798b35426f6d3197c6b780f6f3860125c14f8cc12d10df1d43e60aee4eb ;;
    nvim-macos-arm64.tar.gz) echo 465d836c7a5bf950f026c4f2debc4764f5699a26e56f431da098bcbbfeab2c70 ;;
    nvim-macos-x86_64.tar.gz) echo 1a50e1483158dd5a12e7ebdbdef194848950e25589e948ddfa00ec02fd49c7b5 ;;
  esac
}
die() { printf 'almalog: %s\n' "$*" >&2; exit 1; }

case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=macos ;;
  *) die "この OS には対応していません。" ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x86_64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) die "この CPU（$(uname -m)）には対応していません。" ;;
esac
for c in curl tar; do command -v "$c" >/dev/null 2>&1 || die "$c が必要です。"; done
if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | cut -d' ' -f1; }
else
  sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
fi

data=${XDG_DATA_HOME:-$HOME/.local/share}
base=$data/almalog
bindir=$HOME/.local/bin
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM
mkdir -p "$base/nvim" "$bindir"

# 1. Neovim
nvim_dir=$base/nvim/$NVIM_VERSION
ylog_nvim=$data/ordoch/nvim/$NVIM_VERSION
if [ ! -x "$nvim_dir/bin/nvim" ]; then
  if [ -x "$ylog_nvim/bin/nvim" ]; then
    echo "ylog と同じ版の Neovim を写しています…"
    cp -R "$ylog_nvim" "$tmp/nvim"
  else
    echo "Neovim $NVIM_VERSION を入れています…"
    tarball=nvim-$os-$arch.tar.gz
    curl -fsSL "https://github.com/neovim/neovim/releases/download/$NVIM_VERSION/$tarball" -o "$tmp/$tarball"
    [ "$(sha256 "$tmp/$tarball")" = "$(sha_for "$tarball")" ] || die "Neovim のファイルが壊れています（sha256 が合いません）。"
    mkdir "$tmp/nvim"
    tar -xzf "$tmp/$tarball" -C "$tmp/nvim" --strip-components=1
  fi
  rm -rf "$nvim_dir"
  mv "$tmp/nvim" "$nvim_dir"
fi

# 2. 本体（ALMALOG_SRC があれば、そのフォルダから。試験用）
echo "almalog を入れています…"
mkdir "$tmp/app"
if [ -n "${ALMALOG_SRC:-}" ]; then
  cp -R "$ALMALOG_SRC/init.lua" "$ALMALOG_SRC/lua" "$ALMALOG_SRC/bin" "$tmp/app/"
else
  curl -fsSL https://codeload.github.com/Yurii7812/almalog/tar.gz/refs/heads/main -o "$tmp/app.tar.gz"
  tar -xzf "$tmp/app.tar.gz" -C "$tmp/app" --strip-components=1
fi
[ -f "$tmp/app/init.lua" ] && [ -f "$tmp/app/bin/almalog" ] || die "本体の取得に失敗しました。"
chmod +x "$tmp/app/bin/almalog"
rm -rf "$base/app"
mv "$tmp/app" "$base/app"
ln -sf "$base/app/bin/almalog" "$bindir/almalog"

# 3. PATH
echo
echo "できました。"
case ":$PATH:" in
  *":$bindir:"*) echo "  almalog と打つと始まります。" ;;
  *)
    line='export PATH="$HOME/.local/bin:$PATH"'
    for rc in "$HOME/.profile" "$HOME/.bashrc" "$HOME/.zprofile" "$HOME/.zshrc"; do
      if [ -f "$rc" ] || [ "$rc" = "$HOME/.profile" ] || { [ "$os" = macos ] && [ "$rc" = "$HOME/.zprofile" ]; }; then
        grep -qF "$line" "$rc" 2>/dev/null || printf '\n# almalog\n%s\n' "$line" >>"$rc"
      fi
    done
    echo "  ターミナルを開き直してから、almalog と打つと始まります。"
    ;;
esac
