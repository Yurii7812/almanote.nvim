" sh test/vim.sh から。端末の中で Vim 版にキーを送り、画面とファイルを見る
set nocp enc=utf-8 lines=40 columns=140 ambiwidth=single
let s:out = []
let s:root = getcwd()
let s:home = tempname()
let s:dir = s:home . '/v'
call mkdir(s:dir, 'p')
call mkdir(s:home . '/c/almanote', 'p')
call writefile(['{"lang":"en"}'], s:home . '/c/almanote/settings.json')
let s:day = strftime('%Y-%m-%d')
let s:buf = 0
func s:Start()
  let env = {'HOME': s:home, 'XDG_CONFIG_HOME': s:home . '/c', 'XDG_STATE_HOME': s:home . '/s', 'ALMANOTE_DIR': s:dir, 'ALMANOTE_NO_IME': '1', 'ALMANOTE_CLIPBOARD': '0', 'LANG': 'C.UTF-8', 'LC_ALL': 'C.UTF-8'}
  let s:buf = term_start(['sh', '-c', 'stty -ixon; exec vim -i NONE --cmd "set t_TI= t_TE= nomore" --cmd "let &rtp = \"' . s:root . ',\" .. &rtp" -c Almanote'], {'hidden': 1, 'term_rows': 30, 'term_cols': 120, 'env': env})
endfunc
func s:Screen()
  return join(map(range(1, 30), {_, r -> substitute(join(map(term_scrape(s:buf, r), {_, c -> c.chars ==# '' ? ' ' : c.chars}), ''), '\s\+$', '', '')}), "\n")
endfunc
func s:Wait(F, what)
  for _ in range(300)
    call term_wait(s:buf, 20)
    if a:F() | return | endif
  endfor
  throw a:what . "\n" . s:Screen()
endfunc
func s:See(pat)
  call s:Wait({-> s:Screen() =~# a:pat}, '出ない: ' . a:pat)
endfunc
func s:Gone(pat)
  call s:Wait({-> s:Screen() !~# a:pat}, '残っている: ' . a:pat)
endfunc
" スマホ（USB）の道具は偽物を置く
let s:bin = tempname()
call mkdir(s:bin, 'p')
call writefile(['#!/bin/sh', 'echo "fake ${1:-sync}"'], s:bin . '/almanote-usb')
call setfperm(s:bin . '/almanote-usb', 'rwxr-xr-x')
let $PATH = s:bin . ':' . $PATH

func s:Key(...)
  for k in a:000
    call term_sendkeys(s:buf, k)
    call term_wait(s:buf, 150)
  endfor
endfunc
func s:File(name)
  let f = s:dir . '/' . a:name . '.md'
  return filereadable(f) ? substitute(join(readfile(f), "\n"), '<time datetime="[^"]*"></time>', '', 'g') : ''
endfunc
func s:Has(name, pat)
  call s:Wait({-> s:File(a:name) =~# a:pat}, a:name . ' に無い: ' . a:pat . "\n" . s:File(a:name))
endfunc
func s:Run()
  " この流れは「---」の日のもの（「##」の日は test/head.lua と test/check.vim）
  call writefile(['# ジャーナル', '', '---', '', ''], s:dir . '/' . s:day . '.md')
  call s:Start()
  call s:See('gj today')
  " 書く・区切る・自動で保存
  call s:Key('かさどうしよう。', "\<C-l>", 'りんごが安かった。')
  call s:Has(s:day, "# ジャーナル\n\n---\n\nかさどうしよう。\n\n---\n\nりんごが安かった。")
  " まとめがまだ無ければ、すぐ書ける
  call s:Key("\<Esc>", 'gm')
  call s:See('--- Block 1')
  call s:Gone(' 1/1')
  call s:Key('傘は持たない')
  call s:Has(s:day, "\n- \\[傘は持たない\\](#1)\n")
  call s:Key("\<C-q>")
  call s:Gone('Block 1')
  " もうあれば、書き込みにならない
  call s:Key('gm')
  call s:See('--- Block 1')
  call s:Gone(' 1/1')
  call s:Gone('-- INSERT --')
  call s:Key('A', 'です', "\<Esc>")
  call s:Has(s:day, "- \\[傘は持たないです\\](#1)\n\n# ")
  " Enter で左の本文へ、もう一度で右へ
  call s:Key("\<CR>", 'j', "\<CR>", 'o', 'もう一つ', "\<Esc>")
  call s:Has(s:day, "- \\[傘は持たないです\\](#1)\n- \\[もう一つ\\](#1)\n")
  call s:Key('gm')
  call s:Gone('Block 1')
  " gm で書いたので、2つとも目次に入った（----）。新しく足した話はまだ（---）
  call s:Has(s:day, "\n----\n\n<a id=\"1\"></a>\nかさどうしよう。\n\n----\n\nりんご")
  call s:Key("\<C-j>", "\<C-j>", '- 三つ目の話', "\<C-j>", '四つ目の話', "\<Esc>")
  call s:Has(s:day, "\n---\n\n- 三つ目の話\n\n---\n\n四つ目の話")
  call s:Key('gg', '}')
  call s:Key('gA')
  call s:Has(s:day, "\n- \\[三つ目の話\\](#1)\n")
  call s:Has(s:day, "\n----\n\n- 三つ目の話\n\n---\n\n四つ目の話")
  call s:Key('gA')
  call s:See('Already in the contents')
  call s:Key('}', 'ga')
  call s:See('Names in contents')
  call s:Key("自分の題\r")
  call s:Has(s:day, "三つ目の話\\](#1)\n- \\[自分の題\\](#1)\n")
  call s:Key('{')
  call s:See('Everything is in the contents')
  call s:Key('ga')
  call s:See('Names in contents')
  call s:Key("\<Esc>", 'kA！', "\r")
  call s:Has(s:day, "自分の題！\\](#1)\n")
  " 目次の行を消すと、その話だけまだに戻る。u で両方戻る
  call s:Key("/(#1) 自分\r", 'dd')
  call s:Has(s:day, "\n---\n\n四つ目の話")
  call s:Key('u')
  call s:Has(s:day, "\n----\n\n四つ目の話")
  " 選んでいる時は、その話の終わりまで
  call s:Key("/^かさ\r", 'v}d')
  call s:Has(s:day, "\n\n\\(<a[^\n]*\n\\)\\?\n*----\n\nりんご")
  call s:Key('u')
  call s:Has(s:day, 'かさどうしよう。')
  " 外で書かれた分を取り込む
  let f = s:dir . '/' . s:day . '.md'
  call writefile(readfile(f) + ['外から足した文。'], f)
  call term_wait(s:buf, 2500)
  call s:Key('G')
  call s:See('外から足した文。')
  " 探す。続きから選べて、打てば新しい言葉になる
  call s:Key('gs', '安かった')
  call s:See(' 1/\d')
  call s:See('# Journal')
  call s:Key("\<CR>")
  call s:Gone('Esc close')
  call s:Key('x', 'u', 'gs')
  call s:See('search  1/\d')
  call s:Key('外から')
  call s:See("\n外から")
  " Ctrl+↑↓ で、前に探した言葉を呼び出す
  call s:Key("\<Esc>[1;5A")
  call s:See("\n安かった")
  call s:Key("\<Esc>[1;5B")
  call s:See("\n外から")
  call s:Key("\<Esc>")
  call s:Gone('Esc close')
  " 上へ。リンクを入れる
  call s:Key('gu')
  call s:See('Week 4 (\|week \|Weeks\? ')
  call s:Key('gr')
  call s:See('かさどうしよう')
  call s:Key('かさ', "\<CR>", "\<Esc>")
  call s:Has(fnamemodify(glob(s:dir . '/*-w*.md'), ':t:r'), '- \[' . s:day . '(\d\+)\](' . s:day . '\.md#r\d\+)')
  " gr → Tab で目次を引用。目次の文がそのまま表示名になる
  call s:Key('j', 'G')
  call s:Key('gr')
  call s:Key("\<Tab>")
  call s:See('Quote contents  \d')
  call s:Key('傘')
  call s:See('Quote contents  1/')
  call s:Key("\<CR>", "\<Esc>")
  let week = fnamemodify(glob(s:dir . '/*-w*.md'), ':t:r')
  call s:Has(week, '- \[傘は持たないです[^\]]*\](' . s:day . '\.md#1)')
  " gy：引用した所の名前だけを付け直す
  call s:Key('gy', "\<C-u>雨の日\<CR>")
  call s:Has(week, '- \[雨の日\](' . s:day . '\.md#1)')
  call s:Has(s:day, '- \[傘は持たないです[^\]]*\](#1)')
  " 目次の文を直すと、名前を変えていない引用も直る。gy で変えた所はそのまま
  " 前に Tab で選んだ方（目次）で開く
  call s:Key('gr', '傘', "\<CR>", "\<Esc>")
  call s:Has(week, '- \[傘は持たないです\](' . s:day . '\.md#1)')
  call s:Key('gj', "\<Esc>", 'gg', "/傘は持たないです\r", 'gy', "よ\<CR>")
  call s:Has(s:day, '- \[傘は持たないですよ\](#1)')
  call s:Has(week, '- \[傘は持たないですよ\](' . s:day . '\.md#1)')
  call s:Has(week, '- \[雨の日\](' . s:day . '\.md#1)')
  call s:Key('gu')
  " gn：日時の名前のファイルを作って、リンクを入れる。gy はそこの表示名、gY は元の「# 名前」も
  call s:Key('j', 'G', 'gn')
  let s:stamp = repeat('[0-9]', 14) . '*.md'
  call s:Wait({-> !empty(glob(s:dir . '/' . s:stamp))}, '日時の名前のファイルができない')
  let s:note = fnamemodify(glob(s:dir . '/' . s:stamp), ':t:r')
  call s:Key('gy', "DJ一覧\<CR>")
  call s:Has(week, '\[DJ一覧\](' . s:note . '\.md)')
  call s:Has(s:note, '# ' . s:note)
  " 名前をつけたファイルの中の gA と、gY
  call s:Key("\<CR>")
  call s:See('# ' . s:note)
  call s:Key('G', 'o', '中の考え', "\<Esc>", 'gA')
  call s:Has(s:note, "# 目次\n- \\[中の考え\\](#1)\n\n# 本文\n")
  call s:Key('gg', 'gy', "\<C-u>曲の一覧\<CR>")
  call s:Has(s:note, "^# 曲の一覧\n")
  call s:Has(s:note, '中の考え')
  call s:See('# 曲の一覧')
  call s:Key('A', '末尾', "\<Esc>")
  call s:Has(s:note, '末尾')
  " 設定。色の一覧は、Esc で元に戻る
  call s:Key('gT')
  call s:See('change  Esc close')
  call s:Key('j', "\<CR>")
  call s:See('nvim')
  call s:Key('j', "\<Esc>", "\<Esc>")
  call s:Gone('Esc close')
  " スマホ（USB）：設定の一番下の場所の項目。開くと状態を聞き、Enter で合わせる
  call s:Key('gT')
  for i in range(20) | call s:Key('j') | endfor
  call s:Key("\<CR>")
  call s:See('fake status')
  call s:Key("\<CR>")
  call s:See('fake sync')
  call s:Key("\<Esc>")
  call s:Gone('fake sync')
  if filereadable(s:home . '/c/almanote/settings.json') && join(readfile(s:home . '/c/almanote/settings.json')) =~# 'colors' | throw '色が残っている' | endif
  call s:Key('gj', '最後', "\<Esc>", ":qa\r")
  call s:Has(s:day, "外から足した文。最後$")
  call s:Wait({-> term_getstatus(s:buf) =~# 'finished'}, '終わらない')
  " もう一度開いても、書いたものは同じ
  let was = s:File(s:day)
  call s:Start()
  call s:See('外から足した文。最後')
  call s:Key("\<Esc>", ":qa\r")
  call s:Wait({-> term_getstatus(s:buf) =~# 'finished'}, '終わらない')
  if s:File(s:day) !=# was | throw '開いただけで変わった' | endif
  " 見えている範囲が、そのまま1つのブロックになる
  let long = ['# ジャーナル', ''] + map(range(1, 100), 'v:val % 9 == 0 ? "" : "row " . v:val . " end"')
  call writefile(long, f)
  call s:Start()
  call s:See('row 100 end')
  call s:Key("\<Esc>", 'gm', "\<Esc>")
  call s:See('--- Block \d')
  call s:Gone(' 1/1')
  call s:Key("\<S-Tab>", "\<S-Tab>")
  let seen = filter(split(s:Screen(), "\n"), 'v:val =~# "row \\d"')
  let first = matchstr(seen[0], 'row \d\+ end')
  call s:Key('o', 'KOKO', "\<Esc>", 'gm')
  call s:Gone('Block \d')
  call s:Has(s:day, '\[KOKO\](#\d\+)')
  let id = matchstr(s:File(s:day), '\[KOKO\](#\zs\d\+\ze)')
  if s:File(s:day) !~# '<a id="' . id . '"></a>\n' . first | throw '始まりが違う: ' . first . "\n" . s:File(s:day) | endif
  if s:File(s:day) =~# '<a id="' . (id + 1) . '"></a>' | throw '使わない目印が残った' | endif
  call s:Key('gg', "/KOKO\r", "\<CR>")
  call s:Wait({-> join(split(s:Screen(), "\n")[0:1]) =~# first}, '見えていた所に飛ばない: ' . first)
  " 左を動かして書くと、そこから
  call s:Key('gm', "\<Esc>")
  for _ in range(9) | call s:Key("\<Tab>") | endfor
  call s:Key("\<C-w>h", ":68\r", 'zt', "\<C-w>l", 'o', 'SOKO', "\<Esc>", 'gm')
  call s:Has(s:day, '\[SOKO\](#\d\+)')
  let id = matchstr(s:File(s:day), '\[SOKO\](#\zs\d\+\ze)')
  let at = matchstr(s:File(s:day), '<a id="' . id . '"></a>\nrow \zs\d\+')
  if at < 55 || at > 70 | throw '動かした所から始まらない: ' . at . "\n" . s:File(s:day) | endif
  if len(filter(split(s:File(s:day), "\n"), 'v:val =~# "^row"')) != 89 | throw '本文が変わった' | endif
  " Ctrl＋矢印：書く画面を開いたまま、階層と日付を動く
  let [up, down, left, right] = map(['A', 'B', 'D', 'C'], '"\<Esc>[1;5" . v:val')
  let ago = strftime('%Y-%m-%d', localtime() - 86400)
  call writefile(['# ジャーナル', '', '前の日の文'], s:dir . '/' . ago . '.md')
  call s:Key('gg', "/^row 20 end\r", up)
  call s:See("\n \\d\\{4}-\\d\\d-w\\d")
  call s:Key(down)
  call s:Key('A', 'KOKO20', "\<Esc>")
  call s:Has(s:day, 'row 20 endKOKO20')
  call s:Key('u')
  call s:Has(s:day, "row 20 end\n")
  call s:Key('gm', "\<Esc>")
  call s:See('Block \d')
  let screen = matchstr(s:Screen(), '--- Block \d\+')
  call s:Key(up)
  call s:See(s:day . ' .*-w\d')
  call s:Key(up)
  call s:See('-w\d .* \d\{4}-\d\d')
  call s:Key(down)
  call s:See(s:day . ' .*-w\d')
  call s:Key(down)
  call s:See(screen)
  call s:Key(left)
  call s:See('前の日の文')
  call s:See('--- Block 1')
  call s:Gone(' 1/1')
  call s:Key(right)
  call s:See('KOKO')
  call s:Key('gm')
  call s:Gone('Block \d')
  " Ctrl+J：前の日を見ていても、今日の一番下で書く
  call s:Key(left)
  call s:See('前の日の文')
  call s:Key("\<C-j>")
  call s:Gone('前の日の文')
  call s:See('row 100 end')
  call s:See('-- INSERT --')
  call s:Key("\<Esc>")
  if s:File(ago) !=# "# ジャーナル\n\n前の日の文" && s:File(ago) =~# '<a id' | throw '見ただけで印が付いた' . s:File(ago) | endif
  " gt：小さい窓で切り替える
  call s:Key('gt')
  call s:See('Move with Ctrl+arrows \+on')
  call s:Key("\<CR>")
  call s:See('Move with Ctrl+arrows \+off')
  call s:Key("\<Esc>", left)
  call s:Gone('Move with')
  call s:See(s:day)
  if join(readfile(s:home . '/c/almanote/settings.json')) !~# '"arrows": *false' | throw '切り替えが残っていない ' . join(readfile(s:home . '/c/almanote/settings.json')) | endif
  call s:Key(":qa\r")
  call s:Wait({-> term_getstatus(s:buf) =~# 'finished'}, '終わらない')
endfunc
try
  call s:Run()
  let s:out = ['Vim passed']
catch
  let s:out = ['Vim: ' . v:exception, v:throwpoint]
endtry
call writefile(split(join(s:out, "\n"), "\n"), $ALMANOTE_TEST_OUT)
if s:buf > 0 && term_getstatus(s:buf) =~# 'running' | call job_stop(term_getjob(s:buf), 'kill') | endif
call delete(s:home, 'rf')
qa!
