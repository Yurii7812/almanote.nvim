-- nvim -l test/head.lua : 「##」の日（見出しが区切りと名前、目次は写し）
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
local a = require('almanote')
a.setup({ dir = dir, ime = false })
local doc = require('almanote.doc')
local api, fn = vim.api, vim.fn
local function eq(x, y) assert(vim.deep_equal(x, y), vim.inspect(x) .. ' ≠ ' .. vim.inspect(y)) end
local function key(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function lines() return api.nvim_buf_get_lines(0, 0, -1, false) end
local function changed() api.nvim_exec_autocmds('TextChanged', { buffer = 0 }) end
local function leave() vim.wait(150) end
local function at(text) for i, l in ipairs(lines()) do if l == text then return api.nvim_win_set_cursor(0, { i, 0 }) end end error('無い: ' .. text) end
local function has(l) return vim.tbl_contains(lines(), l) end

a.today()
key('<Esc>')
local today = api.nvim_buf_get_name(0)
-- 最初の文の上に「##」
api.nvim_set_current_line('傘どうしようかな')
changed()
eq(vim.list_slice(lines(), #lines() - 2), { '##', '', '傘どうしようかな' })
-- 一番下で Ctrl+J → 区切り。2回目は増えない
a._rule()
api.nvim_set_current_line('りんごが安かった')
changed()
eq(vim.list_slice(lines(), #lines() - 5), { '##', '', '傘どうしようかな', '', '##', 'りんごが安かった' } )
local secs = doc.sections(lines())
eq({ #secs, secs[1].done, secs[2].done }, { 2, false, false })
-- ga: 空の見出しに名前を書く。元の所に戻り、目次ができる
at('傘どうしようかな')
key('ga傘<Esc>') leave()
assert(has('## 傘') and has('- [傘](#傘)'), vim.inspect(lines()))
eq(api.nvim_get_current_line(), '傘どうしようかな')
-- もう1回 ga: 2つ目の名前。空のまま抜ければ何も増えない
key('ga<CR>天気の話<Esc>') leave()
assert(has('## 天気の話') and has('- [天気の話](#天気の話)'), vim.inspect(lines()))
local n = #lines()
key('ga<Esc>') leave()
eq(#lines(), n)
eq(#doc.sections(lines()), 2)
-- ga は見出しの右端へ。Enter で下に次の ##。空で Enter すれば終わる
local before = #lines()
key('ga<CR>長靴<CR><CR>') leave()
eq(vim.fn.mode(), 'n')
eq(#lines(), before + 2) -- 見出しと目次の1行ずつ
assert(has('## 長靴') and has('- [長靴](#長靴)'), vim.inspect(lines()))
eq(api.nvim_get_current_line(), '傘どうしようかな')
eq(vim.fn.maparg('<CR>', 'i', false, true).callback ~= nil and vim.fn.maparg('<CR>', 'i'):match('_head_enter'), nil)
-- Ctrl+U: 見出しは ## を残す
at('## 長靴') key('<C-u>') changed()
assert(has('## ') and not has('- [長靴](#長靴)'), vim.inspect(lines()))
at('## ') key('A長靴2<C-u><Esc>') changed()
assert(has('## '), vim.inspect(lines()))
at('## ') api.nvim_del_current_line() changed()
at('傘どうしようかな') key('A と<C-u><Esc>') changed()
assert(not has('傘どうしようかな と'), vim.inspect(lines()))
key('u') changed()
at('傘どうしようかな')
-- gA: 初めの文を名前に
at('りんごが安かった')
key('gA') changed()
assert(has('## りんごが安かった') and has('- [りんごが安かった](#りんごが安かった)'), vim.inspect(lines()))
-- 見出しを直すと目次も直る。消せば消える
at('## 傘') api.nvim_set_current_line('## 雨傘') changed()
assert(has('- [雨傘](#雨傘)') and not has('- [傘](#傘)'), vim.inspect(lines()))
at('## 天気の話') api.nvim_del_current_line() changed()
assert(not has('- [天気の話](#天気の話)'), vim.inspect(lines()))
-- ### は一段下、同じ名前は番号
at('りんごが安かった') api.nvim_buf_set_lines(0, -1, -1, false, { '', '### 雨傘' , '長靴' }) changed()
assert(has('  - [雨傘](#雨傘-1)'), vim.inspect(lines()))
-- 目次から Enter で見出しへ
at('  - [雨傘](#雨傘-1)')
key('<CR>')
eq(api.nvim_get_current_line(), '### 雨傘')
-- gb は見出しから見出しまで
at('## 雨傘') key('gb') eq(fn.getreg('"'), '傘どうしようかな')
-- 保存して開き直しても同じ
vim.cmd('silent write')
local disk = fn.readfile(today)
assert(vim.tbl_contains(disk, '- [雨傘](#雨傘)'), vim.inspect(disk))
-- 番号の目次がある前の日は、触らない
local old = { '# 2026-12-16（水）', '', doc.TOC, '', '- [1](#1) 前のまとめ', '', doc.JOURNAL, '', '---', '', '## 自分で書いた見出し', 'あ' }
eq(doc.heading_toc(old), old)
-- gm の番号の目次があっても、見出しの目次は合わせ続ける。見出しの行は「----」にしない
local mix = { '# 2026-12-16（水）', '', doc.TOC, '', '- [1](#1) まとめ', '- [古い](#古い)', '', doc.JOURNAL, '', '<a id="1"></a>', '##', '', 'あ', '', '## 新しい', 'い' }
local got = doc.heading_toc(mix)
eq(vim.list_slice(got, 3, 7), { doc.TOC, '', '- [新しい](#新しい)', '', '- [1](#1) まとめ' })
eq(doc.set_rule(got, 1, true), got)
print('## の形: ok')
