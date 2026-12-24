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
  call s:Start()
  call s:See('gj today')
  " 書く・区切る・自動で保存
  call s:Key('かさどうしよう。', "\<C-l>", 'りんごが安かった。')
  call s:Has(s:day, "# ジャーナル\n\nかさどうしよう。\n\n---\n\nりんごが安かった。")
  " まとめがまだ無ければ、すぐ書ける
  call s:Key("\<Esc>", 'gm')
  call s:See('Block 1  1/1')
  call s:Key('傘は持たない')
  call s:Has(s:day, "\n- \\[1\\](#1) 傘は持たない\n")
  call s:Key("\<C-q>")
  call s:Gone('Block 1')
  " もうあれば、書き込みにならない
  call s:Key('gm')
  call s:See('Block 1  1/1')
  call s:Gone('-- INSERT --')
  call s:Key('A', 'です', "\<Esc>")
  call s:Has(s:day, "(#1) 傘は持たないです\n\n# ")
  " Enter で左の本文へ、もう一度で右へ
  call s:Key("\<CR>", 'j', "\<CR>", 'o', 'もう一つ', "\<Esc>")
  call s:Has(s:day, "(#1) 傘は持たないです\n- \\[1\\](#1) もう一つ\n")
  call s:Key('gm')
  call s:Gone('Block 1')
  " 外で書かれた分を取り込む
  let f = s:dir . '/' . s:day . '.md'
  call writefile(readfile(f) + ['外から足した文。'], f)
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
  call s:Key("\<Esc>")
  call s:Gone('Esc close')
  " 上へ。リンクを入れる
  call s:Key('gu')
  call s:See('Week 4 (\|week \|Week ')
  call s:Key('gb')
  call s:See('(1)  傘は持たないです')
  call s:Key("\<CR>", "\<Esc>")
  call s:Has(fnamemodify(glob(s:dir . '/*-w*.md'), ':t:r'), '- \[' . s:day . '(1)\](' . s:day . '\.md#1)')
  " 設定。色の一覧は、Esc で元に戻る
  call s:Key('gH')
  call s:See('change  Esc close')
  call s:Key('j', "\<CR>")
  call s:See('nvim')
  call s:Key('j', "\<Esc>", "\<Esc>")
  call s:Gone('Esc close')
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
