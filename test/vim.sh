#!/bin/sh
# Vim 版を本物の端末の中で動かす試験。書いたもの（vault）は仮の場所。
#   sh test/vim.sh
cd "$(dirname "$0")/.."
out=$(mktemp)
export ALMANOTE_TEST_OUT="$out"
TERM=xterm-256color timeout 120 script -qec 'stty rows 40 cols 140; vim -Nu NONE -i NONE -n -S test/vim.vim' /dev/null </dev/null >/dev/null 2>&1
cat "$out"
grep -q '^Vim passed$' "$out"
code=$?
rm -f "$out"
exit $code
