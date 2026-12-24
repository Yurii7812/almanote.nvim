#!/bin/sh
# Vim・Neovim を開いている間だけ、画面版の受け口（almanote-app --sync）が動くか。本物は使わず、偽物を置く
set -eu
cd "$(dirname "$0")/.."
root=$PWD t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/vault"
cat >"$t/bin/almanote-app" <<S
#!/bin/sh
# --sync
echo "start \$*" >>"$t/log"
cat >/dev/null
echo end >>"$t/log"
S
chmod +x "$t/bin/almanote-app"
export HOME="$t" XDG_CONFIG_HOME="$t/c" XDG_STATE_HOME="$t/s" XDG_DATA_HOME="$t/d" XDG_CACHE_HOME="$t/k" ALMANOTE_DIR="$t/vault" ALMANOTE_NO_IME=1 PATH="$t/bin:$PATH" TERM=xterm-256color NVIM_APPNAME=almanote
check() {
  sleep 1
  [ "$(cat "$t/log")" = "start --sync
end" ] || { echo "phone $1: NG"; cat "$t/log"; exit 1; }
  echo "phone $1: ok"
  rm "$t/log"
}
if command -v "${NVIM:-nvim}" >/dev/null 2>&1; then
  (sleep 3; printf '\033:qa!\r'; sleep 2) | script -qec "'${NVIM:-nvim}' -u '$root/init.lua'" /dev/null >/dev/null
  check nvim
fi
if vim --version 2>/dev/null | grep -q '+job'; then
  (sleep 3; printf '\033:qa!\r'; sleep 2) | script -qec "stty rows 40 cols 140; vim -Nu NONE -i NONE -n --cmd 'let &rtp = \"$root,\" .. &rtp' -c 'runtime plugin/almanote.vim' -c Almanote" /dev/null >"$t/screen"
  [ -f "$t/log" ] || cat -v "$t/screen" | tail -c 1500
  check vim
fi
