" almanote の入口（Vim 用）。Neovim では init.lua と lua/ の方を使う
if has('nvim') || exists('g:loaded_almanote') | finish | endif
let g:loaded_almanote = 1
if !has('vim9script') || !has('patch-9.0.1378') || !has('textprop') || !has('conceal') || !has('job') || !has('timers')
  command! Almanote echohl ErrorMsg | echomsg 'almanote: Vim 9.0.1378 以上（機能の揃ったもの。Debian・Ubuntu なら vim-gtk3 か vim-nox）が必要です' | echohl None
  finish
endif
command! Almanote call almanote#Start()
augroup almanote_open
  autocmd!
  " 置き場所の中の md をじかに開いた時も、同じように使える
  autocmd BufReadPost,BufNewFile *.md if expand('<afile>:t:r') =~# '^\%(\d\{4}\%(-\d\d\%(-\d\d\|-w\d\)\?\)\?\|index\)$' | call almanote#Opened() | endif
augroup END
