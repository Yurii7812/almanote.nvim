" sh: OUT=ファイル vim -Nu NONE -i NONE -es -S test/check.vim </dev/null
set nocp enc=utf-8
let &rtp = getcwd() . ',' . &rtp
let s:dir = tempname()
call mkdir(s:dir, 'p')
let $ALMANOTE_DIR = s:dir
let $ALMANOTE_NO_IME = '1'
let $HOME = tempname()
call writefile(['# 2026年12月 第5週', '[12月](2026-12.md)', '', '# [12-31](2026-12-31.md)', 'りんごを買う', '- 傘', '  - 長靴', '', ''], s:dir . '/2026-12-w5.md')
func s:Key(k)
  call feedkeys(a:k, 'xt')
endfunc
try
  runtime! plugin/almanote.vim
  Almanote
  exe 'edit' s:dir . '/2026-12-w5.md'
  doautocmd BufReadPost
  call cursor(5, 1)
  call s:Key('gc')
  call assert_equal('- [ ] りんごを買う', getline(5))
  call s:Key(' ')
  call assert_equal('- [x] りんごを買う', getline(5))
  call s:Key(' ')
  call assert_equal('- [ ] りんごを買う', getline(5))
  call s:Key('gc')
  call assert_equal('- りんごを買う', getline(5))
  call s:Key('0 ')
  call assert_equal(['- りんごを買う', 2], [getline(5), col('.')])
  call cursor(4, 1)
  call s:Key('gc')
  call assert_equal('# [12-31](2026-12-31.md)', getline(4))
  call s:Key('Vjjjgc')
  call assert_equal(['- [ ] りんごを買う', '- [ ] 傘', '  - [ ] 長靴'], getline(5, 7))
  call cursor(5, 1)
  call s:Key('Vjjgc')
  call assert_equal(['- りんごを買う', '- 傘', '  - 長靴'], getline(5, 7))
  call cursor(8, 1)
  call s:Key("gcぱん\<Esc>")
  call assert_equal('- [ ] ぱん', getline(8))
  silent %delete _
  call setline(1, ['# 見出し', '', '----', '', '<a id="1"></a>', '一つ目', '二行目', '', '---', '', '次の話'])
  for s:row in [6, 7, 3]
    call setreg('"', '')
    call cursor(s:row, 1)
    call s:Key('gb')
    call assert_equal("一つ目\n二行目", @")
  endfor
  call cursor(11, 1)
  call s:Key('gb')
  call assert_equal('次の話', @")
  silent %delete _
  call setline(1, ['# 見出し', '', repeat('あ', 100), '次'])
  set columns=40
  setlocal wrap
  call cursor(3, 1)
  call s:Key("\<Down>")
  call assert_equal(3, line('.'))
  call assert_true(col('.') > 1)
  call s:Key("\<Up>")
  call assert_equal([3, 1], [line('.'), col('.')])
  call s:Key("i\<Down>X\<Esc>")
  call assert_equal(3, line('.'))
  call assert_match('あXあ', getline(3))
  set columns=120
  silent %delete _
  exe 'hide edit' s:dir . '/2026-12-30.md'
  doautocmd BufReadPost
  silent %delete _
  call setline(1, ['# 2026-12-30（水）', '', '# ジャーナル', '', '##', '', '傘の話'])
  call cursor(7, 1)
  call s:Key("ga傘\<CR>長靴\<CR>\<CR>")
  sleep 200m
  call assert_equal(['## 傘', '## 長靴'], filter(getline(1, '$'), 'v:val =~ "^##"'))
  call assert_equal('傘の話', getline('.'))
  call search('^## 長靴$', 'w')
  call s:Key("\<C-u>")
  call assert_equal('## ', getline('.'))
catch
  call add(v:errors, v:exception . ' ' . v:throwpoint)
endtry
call writefile(empty(v:errors) ? ['ok'] : v:errors, $OUT)
qa!
