-- nvim --headless -u NONE -l test/toc.lua
-- 目次の文そのものがリンク・引用の表示名を合わせる・gy / gY・gs / gr の Tab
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
key('gY')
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
assert(float_text():find('2026-12-20(1)', 1, true), float_text())
local function send(k) api.nvim_feedkeys(vim.keycode(k), 'mt', false) api.nvim_feedkeys('', 'x', false) end
-- 探す画面のキーは、入力の窓で
local function press(lhs) fn.maparg(lhs, 'n', false, true).callback() end
press('<Tab>')
assert(float_text():find('靴の話', 1, true), float_text())
press('<CR>')
local lines = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
assert(lines:find('[靴の話](2026-12-20.md#1)', 1, true), lines)

-- Tab の選び方は、Esc で閉じても覚えている
key('gr')
assert(float_text():find('靴の話', 1, true) and not float_text():find('2026-12-20(1)', 1, true), float_text())
press('<Tab>')
press('<Esc>')
key('gr')
assert(float_text():find('2026-12-20(1)', 1, true), float_text())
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

-- gy は空の欄から。引用先だけが変わる
fn.search('靴の話')
fn.input = function(o) prompted = o.default return '新しい靴' end
key('gy')
eq(prompted, '')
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
-- gn: 名前をつけたファイルを作ってリンク。もうあればリンクだけ。gs で探せる
vim.wait(1500)
M._open_name('2026-12-21')
fn.input = function() return 'DJ一覧' end
key('gn')
eq(api.nvim_get_current_line(), '[DJ一覧](DJ一覧.md)')
eq(raw('DJ一覧'), '# DJ一覧\n')
fn.writefile({ '# DJ一覧', '', '- 曲の場所' }, dir .. '/DJ一覧.md')
key('gn')
eq(raw('DJ一覧'), '# DJ一覧\n\n- 曲の場所')
for _, bad in ipairs({ 'a/b', '2026-12-30', 'index', '.x', 'a]b' }) do assert(dates.kind(bad) ~= 'note', bad) end
assert(vim.list_contains(vim.tbl_map(function(x) return x.name end, pick.lines(dir)), 'DJ一覧'))
vim.wait(1500)
M._open_name('DJ一覧')
eq(raw('DJ一覧'), '# DJ一覧\n\n- 曲の場所')
-- 端切れをくっつけた週は「第1〜2週」
eq(dates.label('2027-01-w1'), '第1〜2週（1/1〜9）')
eq(dates.label('2027-01-w2'), '第3週（1/10〜16）')
eq(dates.label('2027-01-w4'), '第5〜6週（1/24〜31）')
eq(dates.label('2026-12-w5'), '第5週（12/27〜31）')

-- リンクの上に文があれば空行。区切りや箇条書きの後は詰める
day('2026-12-22', { doc.JOURNAL, '', '上の文' })
M._open_name('2026-12-22')
fn.search('上の文')
fn.input = function() return 'DJ一覧' end
key('gn')
eq(vim.list_slice(api.nvim_buf_get_lines(0, 0, -1, false), fn.line('.') - 2, fn.line('.')), { '上の文', '', '[DJ一覧](DJ一覧.md)' })
vim.wait(1500)

print('目次: ok')
vim.cmd('qa!')
