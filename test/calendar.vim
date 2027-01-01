" sh: vim -Nu NONE -i NONE -es -S test/calendar.vim </dev/null
set nocp enc=utf-8
let &rtp = getcwd() . ',' . &rtp
let s:dir = tempname()
call mkdir(s:dir, 'p')
let $ALMANOTE_DIR = s:dir
let $ALMANOTE_NO_IME = '1'
let $HOME = tempname()
func s:W(name, lines)
  call writefile(a:lines, s:dir . '/' . a:name . '.md')
endfunc
call s:W('2026-12-31', ['# 2026-12-31（木）', '[第5週](2026-12-w5.md)', '', '# 目次', '', '- [大晦日の話](#1)', '  - [続き](#1)', '', '# ジャーナル', '', '----', '', '<a id="1"></a>', 'そば', ''])
call s:W('2026-12-w5', ['# 2026年12月 第5週', '[12月](2026-12.md)', '', '# [12-31](2026-12-31.md)', '- 週の結論', ''])
call s:W('index', ['# index', '', '# [2026年](2026.md)', ''])
func s:Key(k)
  call feedkeys(a:k, 'xt')
endfunc
try
  runtime! plugin/almanote.vim
  Almanote
  exe 'edit' s:dir . '/2026-12-31.md'
  doautocmd BufReadPost
  call s:Key('gi')
  call assert_equal(['- 大晦日の話', '  - 続き'], getline(2, 3))
  call assert_true(index(getline(1, '$'), '- 週の結論') >= 0)
  call s:Key("\<Tab>")
  call assert_true(line('.') > 1)
  call s:Key("\<S-Tab>")
  call s:Key("\<Space>")
  call assert_equal('index.md', expand('%:t'))
  call s:Key("\<Space>")
  call assert_equal('- 大晦日の話', getline(2))
  call cursor(2, 1)
  call s:Key("\<CR>")
  call assert_equal('2026-12-31.md', expand('%:t'))
  call assert_match('そば', getline('.'))
  call s:Key('gI')
  call assert_equal(2, winnr('$'))
  call s:Key('q')
  call assert_equal(1, winnr('$'))
catch
  call add(v:errors, v:exception . ' ' . v:throwpoint)
endtry
call writefile(empty(v:errors) ? ['ok'] : v:errors, $OUT)
qa!
