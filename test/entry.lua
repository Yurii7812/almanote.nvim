-- nvim --headless -u NONE -l test/entry.lua
-- ga / gA で話を目次に入れる。入れた話の区切りは緑（----）。{ } はまだの話へ
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.ALMANOTE_NO_IME = '1'
local api, fn = vim.api, vim.fn
local doc, dates, M = require('almanote.doc'), require('almanote.dates'), require('almanote')
local dir = fn.tempname()
fn.mkdir(dir, 'p')
vim.env.XDG_CONFIG_HOME = dir .. '/conf'
M.setup({ dir = dir, lang = 'ja' })
local function eq(a, b) assert(vim.deep_equal(a, b), debug.traceback(vim.inspect(a) .. ' != ' .. vim.inspect(b))) end
local function key(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function lines() return api.nvim_buf_get_lines(0, 0, -1, false) end
local function toc() local o = {} for _, l in ipairs(lines()) do if doc.item(l) then o[#o + 1] = l end end return o end
local function rules()
  local o = {}
  for _, s in ipairs(doc.sections(lines())) do o[#o + 1] = s.rule > 0 and lines()[s.rule] or '' end
  return o
end
local function at(t) assert(fn.search('^' .. t, 'w') > 0, t) end
local function line() return api.nvim_get_current_line() end
local function changed() api.nvim_exec_autocmds('TextChanged', { buffer = 0 }) end
--- 区切りの色
local function color(row)
  for _, m in ipairs(api.nvim_buf_get_extmarks(0, api.nvim_get_namespaces().almanote, { row - 1, 0 }, { row - 1, -1 }, { details = true })) do
    if m[4].hl_group then return m[4].hl_group end
  end
end
local said
local notify = vim.notify
vim.notify = function(m) said = m end

local function day(name, body) fn.writefile(vim.list_extend({ '# ' .. dates.title(name), '', doc.JOURNAL, '' }, body), dir .. '/' .. name .. '.md') end
local name = '2026-12-20'
day(name, { '---', '', '献立のこと。', 'カレーにする', '', '---', '', '- 数珠の[玉](x.md)を**買う**', '', '---', '', 'ゲームのこと' })
M._open_name(name)
eq(color(doc.sections(lines())[1].rule), 'AlmanoteRule')
-- 真ん中だけ入れる
at('- 数珠')
key('gA')
eq(line(), '- 数珠の[玉](x.md)を**買う**') -- カーソルは動かない
eq(toc(), { '- [1](#1) 数珠の玉を買う' })
eq(rules(), { '---', '----', '---' })
eq(color(doc.sections(lines())[2].rule), 'AlmanoteDone')
eq(color(doc.sections(lines())[1].rule), 'AlmanoteRule')
eq(#api.nvim_list_wins(), 1)
-- もう入っている
key('gA')
eq(#toc(), 1)
assert(said:find('もう目次に', 1, true), said)
-- まだの話へ。入れた話は飛ばす
api.nvim_win_set_cursor(0, { doc.sections(lines())[1].first, 0 })
key('}') eq(line(), 'ゲームのこと')
key('{') eq(line(), '献立のこと。')
-- 選んでいる時は、その話の終わり・初めまで
at('献立')
key('v}y')
eq(fn.getreg('"'), '献立のこと。\nカレーにする')
-- 上の話を後から入れても、話の順に並ぶ。改行はつなぐ
at('カレー')
key('gA')
eq(toc(), { '- [1](#1) 献立のこと。カレーにする', '- [1](#1) 数珠の玉を買う' })
-- ga は自分で書く。区切りの上でも、その下の話
-- ga の窓で、行を書き換えて Enter。keep = 前の行を残して後ろに足す
local seen
local function names(new)
  key('ga')
  local b = api.nvim_get_current_buf()
  seen = api.nvim_buf_get_lines(b, 0, -1, false)
  if new then api.nvim_buf_set_lines(b, 0, -1, false, new) end
  key('<CR>')
end
api.nvim_win_set_cursor(0, { doc.sections(lines())[3].rule, 0 })
names({ '自分の題' })
eq(seen, { '' })
eq(toc()[3], '- [1](#1) 自分の題')
eq(rules(), { '----', '----', '----' })
key('}')
assert(said:find('全部入っています', 1, true), said)
-- もう一度 ga で、その行を直す
at('ゲーム')
names({ '直した題' })
eq(seen, { '自分の題', '' })
eq(toc()[3], '- [1](#1) 直した題')
eq(#toc(), 3)
-- やめたら何もしない
local was = lines()
names()
eq(lines(), was)
-- 名前を足すと線が増え、消すと減る
names({ '直した題', '二つ目', '三つ目' })
eq(#toc(), 5)
eq(rules(), { '----', '----', '------' })
names({ '二つ目' })
eq(toc()[3], '- [1](#1) 二つ目')
eq(rules(), { '----', '----', '----' })
names({ '二つ目', '別名' })
at('.*別名')
key('dd') changed()
eq(rules(), { '----', '----', '----' })
-- 目次の行を消すと、その話だけピンクに戻る。u で両方戻る
at('.*数珠の玉を買う')
key('dd') changed()
eq(rules(), { '----', '---', '----' })
key('u') changed()
eq(rules(), { '----', '----', '----' })
eq(#toc(), 3)
-- 保存した形。画面に入る分に、余分な目印は付かない
key('<Esc>')
api.nvim_exec_autocmds('BufLeave', { buffer = 0 })
eq(#vim.tbl_filter(function(l) return l:match('^<a id') end, fn.readfile(dir .. '/' .. name .. '.md')), 1)

-- ブロックの分け方は、gm と同じ
local long = {}
for i = 1, 60 do vim.list_extend(long, { '---', '', '話' .. i .. ('あ'):rep(i % 7 * 20), '' }) end
day('2026-12-19', long)
day('2026-12-18', long)
M._open_name('2026-12-18')
M.write()
key('<Esc>')
local marks = doc.parse(api.nvim_get_current_buf()).marks
local by_gm = {}
for _, s in ipairs(doc.sections(lines())) do by_gm[lines()[s.first]] = s.id end
M.finish()
eq(#doc.parse(0).marks, 0) -- 見ただけ
M._open_name('2026-12-19')
at('話33')
local head = line()
key('gA')
eq(doc.item(toc()[1]), by_gm[head])
eq(#marks > by_gm[head], true)
eq(#doc.parse(0).marks, by_gm[head]) -- 後ろの、使わない目印は残らない
eq(fn.strchars((toc()[1]:gsub('^.-%) ', ''))), 40)
eq(line(), head)

-- gm で書いた分は、その画面で始まる話が全部緑になる。その後に書いた話はピンク
M.write()
key('<Esc>')
local id = doc.item(line())
if not id then M._open(false) id = doc.item(line()) end
api.nvim_set_current_line(line() .. 'まとめ')
M.finish()
local n = 0
for _, s in ipairs(doc.sections(lines())) do if s.id == id then n = n + 1 eq(s.done, true) end end
assert(n > 0)
eq(#vim.tbl_filter(function(s) return s.done end, doc.sections(lines())), n + 1)

-- 区切りのまだ無い日は「##」の形: gA は見出しを付ける
day('2026-12-17', { '一番上の話' })
M._open_name('2026-12-17')
at('一番上')
key('gA')
eq(vim.list_slice(lines(), #lines() - 4), { doc.JOURNAL, '', '## 一番上の話', '', '一番上の話' })
eq(vim.tbl_contains(lines(), '- [一番上の話](#一番上の話)'), true)
-- 印の無い目次（前の版で gm から書いた分）は、入っているとみなす
fn.writefile({ doc.TOC, '', '- [1](#1) 前のまとめ', '', doc.JOURNAL, '', '<a id="1"></a>', 'あ', '', '---', '', 'い' }, dir .. '/2026-12-16.md')
M._open_name('2026-12-16')
eq((doc.done(lines(), false)), { true, true })
eq((doc.done(lines(), true)), { false, false })
eq(color(fn.search('^---$', 'nw')), 'AlmanoteDone')

-- その日の最初に書くと、上に区切りが付く。書かなければファイルは作らない
M.today()
key('<Esc>')
eq(vim.tbl_contains(vim.list_slice(lines(), 5), '##'), false)
api.nvim_set_current_line('最初')
changed()
eq(vim.list_slice(lines(), #lines() - 4), { doc.JOURNAL, '', '##', '', '最初' })
eq(line(), '最初')
key('u') changed()
eq(doc.blank(lines()), true)
vim.notify = notify
fn.delete(dir, 'rf')
print('目次に入れる: ok')
