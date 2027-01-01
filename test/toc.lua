-- nvim --headless -u NONE -l test/toc.lua
-- 目次の文そのものがリンク・引用の表示名を合わせる・gy・gs / gr の Tab
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.ALMANOTE_NO_IME = '1'
local api, fn = vim.api, vim.fn
local doc, dates, tree, weeks, pick, M = require('almanote.doc'), require('almanote.dates'), require('almanote.tree'), require('almanote.weeks'), require('almanote.pick'), require('almanote')
local dir = fn.tempname()
fn.mkdir(dir, 'p')
vim.env.XDG_CONFIG_HOME = dir .. '/conf'
M.setup({ dir = dir, lang = 'ja' })
local function eq(a, b) assert(vim.deep_equal(a, b), debug.traceback(vim.inspect(a) .. ' != ' .. vim.inspect(b))) end
local function key(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function raw(n) return table.concat(fn.readfile(dir .. '/' .. n .. '.md'), '\n') end
local function has(n, s) assert(raw(n):find(s, 1, true), n .. ' に無い: ' .. s .. '\n' .. raw(n)) end

-- 形の変換は、行って戻って同じ
local inner = { doc.TOC, '', '- [1](#1) 傘の話', '  - [1](#1) 配列 a[0] のこと', '- [2](#2) ', '- [2](#2) [引用](2026-12-01.md#1)', '- [3](#3) 3', '- [4](#4) 閉じない ] 字', '', doc.JOURNAL, '', '- [本文のリンク](#1)' }
local disk = doc.to_disk(inner)
eq(disk[3], '- [傘の話](#1)')
eq(disk[4], '  - [配列 a[0] のこと](#1)')
for _, i in ipairs({ 5, 6, 7, 8, 12 }) do eq(disk[i], inner[i]) end
eq(doc.from_disk(disk), inner)

local function day(n, body) fn.writefile(vim.list_extend({ '# ' .. dates.title(n), '' }, body), dir .. '/' .. n .. '.md') end
-- 前の形の日は、控えを取ってから直す。時刻はそのまま
day('2026-12-20', { doc.TOC, '', '- [1](#1) 傘の話', '- [1](#1) 靴の話', '', doc.JOURNAL, '', '<a id="1"></a>', '<time datetime="2026-12-20T07:00:00"></time>傘を持つか', '', '---', '', '靴を買う' })
local old = raw('2026-12-20')
local keep = fn.tempname()
assert(weeks.toc(dir, keep):find('新しい形', 1, true))
has('2026-12-20', '- [傘の話](#1)')
has('2026-12-20', '<time datetime="2026-12-20T07:00:00"></time>傘を持つか')
eq(table.concat(fn.readfile(fn.glob(keep .. '/toc-*/2026-12-20.md')), '\n'), old)
eq(weeks.toc(dir, keep), nil)

fn.writefile({ '# w', '', '- [傘の話](2026-12-20.md#1)', '- [雨の日の話](2026-12-20.md#1)', '- [靴の話](2026-12-20.md#1)' }, dir .. '/2026-12-w4.md')
day('2026-12-21', { doc.JOURNAL, '', '今日のこと' })

-- 目次の検索。行き先は本文
local items = pick.toc(dir)
eq(vim.tbl_map(function(x) return x.title end, items), { '靴の話', '傘の話' })
assert(items[2].raw:find('傘を持つか'), items[2].raw)

-- 目次の文を直すと、引用も直る。自分で付けた名前は、そのまま
M._open_name('2026-12-20')
assert(vim.list_contains(api.nvim_buf_get_lines(0, 0, -1, false), '- [1](#1) 傘の話'))
fn.search('傘の話')
local prompted
fn.input = function(o) prompted = o.default return '傘は持たない' end
key('gy')
eq(prompted, '傘の話')
api.nvim_exec_autocmds('BufLeave', { buffer = 0 })
vim.wait(1500)
has('2026-12-20', '- [傘は持たない](#1)')
has('2026-12-w4', '- [傘は持たない](2026-12-20.md#1)')
has('2026-12-w4', '- [雨の日の話](2026-12-20.md#1)')
has('2026-12-w4', '- [靴の話](2026-12-20.md#1)')

-- gr → Tab で目次を引用。文がそのまま表示名
M._open_name('2026-12-21')
fn.search('今日のこと')
key('gr')
local function float_text()
  local out = {}
  for _, w in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_config(w).relative ~= '' then out[#out + 1] = table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(w), 0, -1, false), '\n') end
  end
  return table.concat(out, '\n')
end
assert(float_text():find('2026%-12%-20  靴を買う'), float_text())
local function send(k) api.nvim_feedkeys(vim.keycode(k), 'mt', false) api.nvim_feedkeys('', 'x', false) end
-- 探す画面のキーは、入力の窓で
local function press(lhs) fn.maparg(lhs, 'n', false, true).callback() end
press('<Tab>')
assert(float_text():find('靴の話', 1, true), float_text())
press('<CR>')
local lines = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
assert(lines:find('[靴の話](2026-12-20.md#1)', 1, true), lines)

-- gr の行：選んだ行に目印が付き、そこへのリンクが入る
do
  vim.cmd('silent write')
  M._open_name('2026-12-21')
  key('gr') press('<Tab>') press('<CR>')
  local t = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
  local d, r = t:match('%[(2026%-12%-%d%d)%(%d+%)%]%(2026%-12%-%d%d%.md#(r%d+)%)')
  assert(d and r, t)
  has(d, '<a id="' .. r .. '"></a>')
  vim.cmd('silent undo | silent write')
  key('gr') press('<Tab>') press('<Esc>')
end

-- Tab の選び方は、Esc で閉じても覚えている
key('gr')
assert(float_text():find('靴の話', 1, true) and not float_text():find('2026%-12%-20  靴を買う'), float_text())
press('<Tab>')
press('<Esc>')
key('gr')
assert(float_text():find('2026%-12%-20  靴を買う'), float_text())
press('<Esc>')

-- gs は何も打たなくても一覧が出る。選んだ言葉は履歴に残り、Ctrl+↑↓ で呼び出す
local function input() return api.nvim_get_current_line() end
local function type_(q) api.nvim_set_current_line(q) api.nvim_exec_autocmds('TextChanged', { buffer = 0 }) end
key('gs')
assert(float_text():find('靴を買う', 1, true), float_text())
type_('傘') press('<CR>')
key('gs') type_('靴') press('<CR>')
eq(vim.json.decode(table.concat(fn.readfile(fn.stdpath('config') .. '/searches.json'))), { '靴', '傘' })
M._open_name('2026-12-21')
key('gs') type_('打ちかけ')
press('<C-Up>') eq(input(), '靴')
press('<C-Up>') eq(input(), '傘')
press('<C-Up>') eq(input(), '傘')
press('<C-Down>') eq(input(), '靴')
press('<C-Down>') eq(input(), '打ちかけ')
press('<Esc>')
M._open_name('2026-12-21')

-- gy は今の名前が入った欄。引用先だけが変わる
fn.search('靴の話')
fn.input = function(o) prompted = o.default return '新しい靴' end
key('gy')
eq(prompted, '靴の話')
assert(api.nvim_get_current_line():find('[新しい靴](2026-12-20.md#1)', 1, true), api.nvim_get_current_line())
has('2026-12-20', '- [靴の話](#1)')
-- Tab はリンクの端で止まる
api.nvim_win_set_cursor(0, { 1, 0 })
for _ = 1, 20 do key('<Tab>') end
local last = api.nvim_win_get_cursor(0)
key('<Tab>')
eq(api.nvim_win_get_cursor(0), last)
for _ = 1, 20 do key('<S-Tab>') end
local first = api.nvim_win_get_cursor(0)
key('<S-Tab>')
eq(api.nvim_win_get_cursor(0), first)
assert(first[1] < last[1])
-- gn / gy でのファイル名 / 名前をつけたファイルの目次
vim.wait(1500)
local function buflines() return api.nvim_buf_get_lines(0, 0, -1, false) end
local function untitled()
  local out = {}
  for f in vim.fs.dir(dir) do if f:match('^%d%d%d%d%d%d%d%d%d%d%d%d%d%d[%-%d]*%.md$') then out[#out + 1] = (f:gsub('%.md$', '')) end end
  table.sort(out)
  return out
end
day('2026-12-23', { doc.JOURNAL, '', '一つ目の話', '', '---', '', '二つ目の話' })
M._open_name('2026-12-23')
fn.search('二つ目の話')
fn.input = function() error('gn は名前を聞かない') end
key('gn')
local a = untitled()[1]
assert(doc.untitled(a), a)
eq(api.nvim_get_current_line(), ('[%s](%s.md)'):format(a, a))
local back = raw(a):match('%[2026%-12%-23%((%d+)%)%]%(2026%-12%-23%.md#r%d+%)')
eq(raw(a), ('# %s\n\n[2026-12-23(%s)](2026-12-23.md#r%s)\n'):format(a, back, back))
has('2026-12-23', '<a id="r' .. back .. '"></a>')
assert(raw('2026-12-23'):gsub('<time [^>]*></time>', ''):find(('<a id="r%s"></a>\n二つ目の話\n\n[%s](%s.md)'):format(back, a, a), 1, true), raw('2026-12-23')) -- 戻りの目印は、話の一番上
-- 同じ秒にもう一つ作っても、上書きしない
fn.search('一つ目の話')
key('gn')
eq(#untitled(), 2)

-- 名前をつけたファイルの中の ga / gA
M._open_name(a)
api.nvim_buf_set_lines(0, -1, -1, false, { '一つ目の考え', '', '---', '', '二つ目の考え' })
fn.search('二つ目の考え')
key('gA')
eq(vim.list_slice(buflines(), 1, 8), { '# ' .. a, '', ('[2026-12-23(%s)](2026-12-23.md#r%s)'):format(back, back), '', doc.TOC, '- [1](#1) 二つ目の考え', '', doc.BODY })
eq(api.nvim_get_current_line(), '二つ目の考え')
assert(vim.list_contains(buflines(), doc.BODY))
fn.search('一つ目の考え', 'w')
key('ga')
api.nvim_buf_set_lines(0, 0, -1, false, { '最初' })
key('<CR>')
eq(vim.list_slice(buflines(), 6, 7), { '- [1](#1) 最初', '- [1](#1) 二つ目の考え' })
api.nvim_exec_autocmds('BufLeave', { buffer = 0 })
has(a, '# 目次\n- [最初](#1)\n- [二つ目の考え](#1)\n\n# 本文\n')
for _, t in ipairs({ '一つ目の考え', '二つ目の考え' }) do has(a, t) end
assert(vim.list_contains(vim.tbl_map(function(x) return x.title end, pick.toc(dir)), '最初'))
-- [ は本文の話の頭へ
api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(0), 0 })
key('[')
eq(api.nvim_get_current_line(), '一つ目の考え')

-- gy: そこの表示名だけ。ファイル名は変えない。無題なら欄は空
M._open_name('2026-12-23')
fn.search(a .. '.md', 'w')
fn.input = function(o) prompted = o.default return 'DJ一覧' end
key('gy')
eq(prompted, '')
eq(api.nvim_get_current_line(), ('[DJ一覧](%s.md)'):format(a))
has(a, '# ' .. a .. '\n')
-- gY: 元の「# 名前」と、前の名前のままのリンクも。自分で付けた表示名は残る
fn.writefile({ '# 参照', '', ('- [%s](%s.md)'):format(a, a), ('- [わたしの名](%s.md)'):format(a) }, dir .. '/参照.md')
fn.input = function() return '曲の一覧' end
key('gY')
eq(api.nvim_get_current_line(), ('[曲の一覧](%s.md)'):format(a))
has(a, '# 曲の一覧\n')
has('参照', ('- [曲の一覧](%s.md)'):format(a))
has('参照', ('- [わたしの名](%s.md)'):format(a))
eq(fn.filereadable(dir .. '/' .. a .. '.md'), 1)
assert(vim.list_contains(vim.tbl_map(function(x) return x.label end, pick.lines(dir)), '曲の一覧'))
-- ファイルの中の、リンクでない所ならどこでも
M._open_name(a)
fn.search('二つ目の考え', 'w')
fn.input = function(o) prompted = o.default return '曲' end
key('gy')
eq(prompted, '曲の一覧')
eq(buflines()[1], '# 曲')
has('参照', ('- [曲](%s.md)'):format(a))
has('2026-12-23', ('[曲](%s.md)'):format(a))
for _, bad in ipairs({ 'a/b', '2026-12-30', '.x', 'a]b' }) do assert(dates.kind(bad) ~= 'note', bad) end

-- 「##」の日: 画面にはリンク先を持たず、ファイルには付けて書く
local function disk(n) return (raw(n):gsub('<time [^>]*></time>', '')) end
day('2026-12-18', { doc.TOC, '', '- [傘の話](#傘の話)', '', doc.JOURNAL, '', '## 傘の話', '', '本文' })
M._open_name('2026-12-18')
eq(buflines()[fn.search('^- \\[傘の話')], '- [傘の話](#)')
api.nvim_buf_set_lines(0, -1, -1, false, { '続き' })
api.nvim_exec_autocmds('BufLeave', { buffer = 0 })
vim.cmd('silent write')
assert(disk('2026-12-18'):find('- [傘の話](#傘の話)\n', 1, true), disk('2026-12-18'))
-- gr の目次で引用できる
local q = vim.tbl_filter(function(x) return x.slug == '傘の話' end, pick.toc(dir))
eq(#q, 1)
fn.writefile({ '# 引用', '', '- [傘の話](2026-12-18.md#傘の話)', '- [あの話](2026-12-18.md#傘の話)' }, dir .. '/引用.md')
-- 目次を直すと「##」も変わり、引用は追いかける（自分で付けた表示名は残る）
local row = fn.search('^- \\[傘の話')
api.nvim_buf_set_lines(0, row - 1, row, false, { '- [雨傘の話](#)' })
vim.api.nvim_exec_autocmds('TextChanged', { buffer = 0 })
assert(vim.list_contains(buflines(), '## 雨傘の話'), vim.inspect(buflines()))
api.nvim_exec_autocmds('BufLeave', { buffer = 0 })
has('引用', '- [雨傘の話](2026-12-18.md#雨傘の話)')
has('引用', '- [あの話](2026-12-18.md#雨傘の話)')
assert(disk('2026-12-18'):find('- [雨傘の話](#雨傘の話)\n', 1, true), disk('2026-12-18'))
-- 引用の上の gY は、元の見出しと目次も変える
M._open_name('引用')
fn.search('あの話')
fn.input = function() return '長靴' end
key('gY')
assert(disk('2026-12-18'):find('## 長靴\n', 1, true) and disk('2026-12-18'):find('- [長靴](#長靴)\n', 1, true), disk('2026-12-18'))
has('引用', '- [長靴](2026-12-18.md#長靴)\n- [長靴](2026-12-18.md#長靴)')
-- 目次のリンク（画面では空）を Enter で開ける
M._open_name('2026-12-18')
fn.search('^- \\[長靴')
key('<CR>')
eq(api.nvim_get_current_line(), '## 長靴')

-- 端切れをくっつけた週は「第1〜2週」
eq(dates.label('2027-01-w1'), '第1〜2週（1/1〜9）')
eq(dates.label('2027-01-w2'), '第3週（1/10〜16）')
eq(dates.label('2027-01-w4'), '第5〜6週（1/24〜31）')
eq(dates.label('2026-12-w5'), '第5週（12/27〜31）')

-- 目次の番号へのリンクは、30行の目印ではなく、その話（---）の一番上へ
day('2026-12-19', { doc.TOC, '', '- [1](#1) 前', '- [2](#2) 後', '', doc.JOURNAL, '', '----', '', '<a id="1"></a>', 'あ', '', '<a id="2"></a>', 'い', '', '----', '', 'う', '', '<a id="3"></a>', 'え' })
do
  local t = { doc.TOC, '', '- [1](#1) 前', '- [2](#2) 後', '', doc.JOURNAL, '', '----', '', '<a id="1"></a>', 'あ', '', '<a id="2"></a>', 'い', '', '----', '', 'う', '', '<a id="3"></a>', 'え' }
  eq(doc.toc_place(t, 2, '後'), 18) -- 目印 2 は前の話の途中。着くのは後の話の上
  eq(doc.toc_place(t, 1, '前'), 11)
  eq(doc.toc_place(t, 2, '2026-12-19(2)'), nil) -- 前からのブロックへのリンクは、目印のまま
  eq(doc.section_top(t, 21), 18)
  eq(doc.section_top(t, 14), 11)
  M._open_name('2026-12-19')
  fn.search('後$')
  M._follow()
  eq(api.nvim_get_current_line(), 'う')
end

print('目次: ok')
vim.cmd('qa!')
