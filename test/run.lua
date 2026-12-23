-- nvim -l test/run.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local dates, doc = require('almanote.dates'), require('almanote.doc')
local function eq(a, b) assert(vim.deep_equal(a, b), ('%s ≠ %s'):format(vim.inspect(a), vim.inspect(b))) end

eq(dates.parent('2026-12-23'), '2026-W52')
eq(dates.parent('2026-W52'), '2026-12')
eq(dates.parent('2026-12-19'), '2026-W51') -- 土曜
eq(dates.parent('2026-12-20'), '2026-W52') -- 日曜から
eq(dates.parent('2026-12-26'), '2026-W52') -- 土曜まで
eq(dates.parent('2026-12-27'), '2026-W53')
eq(dates.parent('2027-01-03'), '2027-W01')
eq(dates.parent('2027-W01'), '2027-01')
eq(dates.parent('2027-01-01'), '2026-W53')
eq(dates.parent('2026-W53'), '2026-12') -- 12/27 の日曜
eq(dates.parent('2026-W01'), '2025-12')
eq(dates.parent('2026-12'), '2026')
eq(dates.parent('2026'), 'index')
eq(dates.parent('index'), nil)
eq(dates.label('2026-W52'), 'W52（12/20〜26）')
eq(dates.label('2026-W53'), 'W53（12/27〜1/2）')

local function buf(lines)
  local b = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
  return b
end
local function get(b) return vim.api.nvim_buf_get_lines(b, 0, -1, false) end

-- 区切り。二度やっても増えず、書き足した分だけ後ろに付く
local l = { doc.JOURNAL, '' }
for i = 1, 65 do l[#l + 1] = 'x' .. i end
local b = buf(l)
doc.ensure_marks(b, 30)
eq(#doc.parse(b).marks, 3)
local before = get(b)
doc.ensure_marks(b, 30)
eq(get(b), before)
eq({ doc.chunk(doc.parse(b), 2) }, { 35, 64, 2 })
local more = {}
for i = 66, 95 do more[#more + 1] = 'x' .. i end
vim.api.nvim_buf_set_lines(b, -1, -1, false, more)
doc.ensure_marks(b, 30)
eq(vim.tbl_map(function(m) return m.id end, doc.parse(b).marks), { 1, 2, 3, 4 })

-- 「---」のすぐ上には目印を置かない
b = buf({ doc.JOURNAL, '', 'a', 'b', '---', 'c' })
doc.ensure_marks(b, 2)
eq(get(b), { doc.JOURNAL, '', '<a id="1"></a>', 'a', 'b', '---', '<a id="2"></a>', 'c' })

-- 目次は番号の順に入り、書かなければ見出しごと消える
doc.ensure_toc(b)
doc.add_item(b, 2)
doc.add_item(b, 1)
eq(vim.tbl_map(function(i) return i.id end, doc.parse(b).items), { 1, 2 })
doc.clean(b)
eq(get(b)[1], doc.JOURNAL)

-- 字下げは、すぐ上の行より一段深い所まで
local at
b = buf({ doc.TOC, '', '- [1](#1) a', '', doc.JOURNAL, '', '<a id="1"></a>', 'a', '<a id="2"></a>', 'b' })
at = doc.add_item(b, 2, '    ')
eq(get(b)[at], '  - [2](#2) ')
b = buf({ doc.TOC, '', doc.JOURNAL, '', '<a id="1"></a>', 'a' })
at = doc.add_item(b, 1, '  ')
eq(get(b)[at], '- [1](#1) ')

-- 上のファイルの見出しは名前の順
b = buf({ '' })
for _, n in ipairs({ '2026-12-23', '2026-12-21', '2026-12-22', '2026-12-21' }) do doc.add_section(b, n, n:sub(6)) end
eq(get(b), { '# [12-21](2026-12-21.md)', '', '# [12-22](2026-12-22.md)', '', '# [12-23](2026-12-23.md)' })

-- 続き（字下げ）の行も目次の行
eq({ doc.item('  - [3](#3) x') }, { 3, 12, '  ' })
eq({ doc.bullet('  - x') }, { 4, '  ' })

-- 飛び先の目印。同じ行には一つだけ
b = buf({ doc.JOURNAL, '', '<a id="1"></a>', 'a', 'b' })
eq(doc.anchor(b, 4), 'r1')
eq(doc.anchor(b, 5), 'r1')
eq(doc.target(get(b), 'r1'), 5)
eq(doc.target(get(b), '1'), 5)
eq(doc.anchor(b, 6), 'r2')

-- 書きかけに、外の変更を合わせる
local function merged(base, mine, theirs)
  local e = require('almanote.merge').edits(base, mine, theirs)
  if not e then return nil end
  local b2 = buf(mine)
  for _, x in ipairs(e) do vim.api.nvim_buf_set_lines(b2, x.first - 1, x.first - 1 + x.count, false, x.lines) end
  return get(b2)
end
eq(merged({ 'a', 'b' }, { 'a', 'b!', 'c' }, { 'a', 'b', '', 'X' }), { 'a', 'b!', 'c', '', 'X' })
eq(merged({ 'a', 'b' }, { 'a', 'b', 'c' }, { 'a', 'b', 'X' }), { 'a', 'b', 'c', 'X' })
eq(merged({ 'a', 'b', 'c' }, { '0', 'a', 'b', 'c', 'd' }, { 'a', 'B', 'c' }), { '0', 'a', 'B', 'c', 'd' })
eq(merged({ 'a', 'b', 'c' }, { 'a', 'b', 'c' }, { 'a', 'c' }), { 'a', 'c' })
eq(merged({ 'a', 'b', 'c' }, { 'a', 'x', 'c' }, { 'a', 'y', 'c' }), nil)
eq(merged({ 'a', 'b', 'c', 'd' }, { 'a', 'c', 'd' }, { 'a', 'b', 'c', 'D', 'e' }), { 'a', 'c', 'D', 'e' })

local tree, stamp = require('almanote.tree'), require('almanote.stamp')
-- MCP
local dir = vim.fn.tempname()
local m = require('almanote.mcp').new({ dir = dir, state = dir .. '/s/added.json', today = function() return '2026-12-23' end })
local f = dir .. '/2026-12-23.md'
assert(m.add_journal({ topics = { '樹種の話\n\n二行目', '別の話' } }))
eq(tree.read(f)[2]:gsub('%d', '0'), 'created: 0000-00-00T00:00:00' .. dates.now():sub(-6):gsub('%d', '0'))
eq(vim.list_slice(tree.read(f), 4), { '# 2026-12-23（水）', '[W52（12/20〜26）](2026-W52.md)', '', doc.JOURNAL, '', '樹種の話', '', '二行目', '', '---', '', '別の話' })
assert(m.add_journal({ topics = { '続き' }, continue = true }))
assert(m.add_journal({ topics = { '新しい話' } }))
eq(vim.list_slice(tree.read(f), 15), { '別の話', '', '続き', '', '---', '', '新しい話' })
assert(m.fix_journal({ old = '樹種', new = '数珠' }))
eq(tree.read(f)[9], '数珠の話')
eq(vim.list_slice(vim.fn.readfile(dir .. '/2026-W52.md'), 4), { '# 2026年 W52（12/20〜26）', '[12月](2026-12.md)', '', '# [12-23](2026-12-23.md)' })
eq(vim.list_slice(vim.fn.readfile(dir .. '/2026.md'), 4), { '# 2026年', '[index](index.md)', '', '# [12月](2026-12.md)' })
eq(vim.list_slice(vim.fn.readfile(dir .. '/index.md'), 4), { '# index', '', '# [2026年](2026.md)' })
eq(m.read_journal({ name = 'index' }):match('# index.*'), '# index\n\n# 2026')
assert(m.read_journal({ name = '2026' }):find('# 2026年\nindex\n', 1, true))
eq((m.fix_journal({ old = '話', new = 'x' })), nil) -- どれか決まらない
eq((m.fix_journal({ old = '続き', new = '' })), nil) -- 消せない
eq((m.fix_journal({ old = '続き', new = ('長い'):rep(20) })), nil) -- 書き足せない
eq((m.add_journal({ topics = { '# 目次' } })), nil)
eq((m.add_journal({ topics = { 'a\n---\nb' } })), nil)
local hand = tree.read(f)
hand[#hand + 1] = '手で書いた'
hand[17] = '続きを書き換えた'
vim.fn.writefile(hand, f)
eq((m.fix_journal({ old = '手で', new = 'x' })), nil) -- 手で書いた行
eq((m.fix_journal({ old = '続き', new = 'x' })), nil) -- 後から書き換えた行
eq(tree.read(f), hand)
-- 読む・探す
vim.fn.writefile({ '# 目次', '  - [1](#1) 見出し', '', doc.JOURNAL, '', '<a id="1"></a>', '本文 Index', '<a id="r1"></a>', '大事' }, dir .. '/2026-12-22.md')
vim.fn.writefile({ '# [12-22](2026-12-22.md)', '- [大事](2026-12-22.md#r1)' }, dir .. '/2026-W52.md')
vim.fn.writefile({ 'secret' }, dir .. '/note.md')
eq(m.read_journal({ name = '2026-12-22' }), '2026-12-22\n# 目次\n  - 見出し\n\n# ジャーナル\n\n［2026-12-22(1)］\n本文 Index\n大事')
eq(m.read_journal({ name = '2026-W52' }), '2026-W52\n# 2026-12-22\n- 大事（2026-12-22）')
assert(m.read_journal({}):find('数珠の話', 1, true))
eq((m.read_journal({ name = 'note' })), nil)
eq((m.read_journal({ name = '../note' })), nil)
eq((m.read_journal({ name = '2026-12-01' })), nil)
eq(m.search_journal({ query = '本文　index' }), '2026-12-22(1) 7行目: 本文 Index')
eq(m.list_journal({}), '一番上: index\n年: 2026\n月: 2026-12\n週: 2026-W52\n日: 2026-12-23 2026-12-22')
vim.fn.writefile({ doc.JOURNAL, '', ('あ'):rep(15000), ('い'):rep(15000), 'う' }, dir .. '/2026-12-20.md')
assert(m.read_journal({ name = '2026-12-20' }):find('from = 4', 1, true))
assert(m.read_journal({ name = '2026-12-20', from = 4 }):find('う', 1, true))
b = buf({ '# [W52（12/21〜27）](2026-W52.md)', '- 結論' })
doc.add_section(b, '2026-W52', dates.label('2026-W52'))
eq(get(b), { '# [W52（12/20〜26）](2026-W52.md)', '- 結論' })
-- 一番上の決まった行
b = buf({ '[W51（12/14〜20）](2026-W51.md)', '', doc.JOURNAL })
doc.ensure_head(b, '2026-12-20', '2026-12-20')
eq(get(b), { '---', 'created: 2026-12-20', '---', '# 2026-12-20（日）', '[W52（12/20〜26）](2026-W52.md)', '', doc.JOURNAL })
b = buf({ '---', 'mood: x', '---', '# 2026-12-20（日） 大掃除', doc.JOURNAL })
doc.ensure_head(b, '2026-12-20', '2026-12-20')
doc.ensure_head(b, '2026-12-20', 'z')
eq(get(b), { '---', 'created: 2026-12-20', 'mood: x', '---', '# 2026-12-20（日） 大掃除', '[W52（12/20〜26）](2026-W52.md)', doc.JOURNAL })
-- index。前からある中身は残し、年は順に並び、二度やっても変わらない
local xd = vim.fn.tempname()
vim.fn.mkdir(xd, 'p')
vim.fn.writefile({ 'メモ' }, xd .. '/index.md')
tree.link(xd, '2027-01-03')
tree.link(xd, '2026-12-23')
local xi = vim.fn.readfile(xd .. '/index.md')
eq(vim.list_slice(xi, 4), { '# index', '', 'メモ', '', '# [2026年](2026.md)', '', '# [2027年](2027.md)' })
tree.link(xd, '2026-12-23')
eq(vim.fn.readfile(xd .. '/index.md'), xi)
local order = { 'index', '2026', '2026-12-23', '2027' }
table.sort(order, dates.newer)
eq(order, { '2027', '2026-12-23', '2026', 'index' })
-- vault。移す時は控えを取り、中身のある所には移さない
local vault = require('almanote.vault')
local va, vb, vc = vim.fn.tempname(), vim.fn.tempname(), vim.fn.tempname()
vim.fn.mkdir(va .. '/attachments', 'p')
vim.fn.writefile({ 'x' }, va .. '/2026-12-23.md')
vim.fn.writefile({ 'p' }, va .. '/attachments/a.png')
vim.fn.mkdir(vb, 'p')
vim.fn.writefile({ 'y' }, vb .. '/memo.md')
eq((vault.move(va, vb)), nil)
eq((vault.move(va, va .. '/in')), nil)
local kept = assert(vault.move(va, vc))
eq(vim.fn.isdirectory(va), 0)
for _, p in ipairs({ vc, kept }) do eq(vim.fn.readfile(p .. '/attachments/a.png'), { 'p' }) end
assert(vault.check(vc .. '/2026-12-23.md'))
assert(select(2, vault.check(vc)):find('1個', 1, true)) -- 決まった行の無い、よそのノート
eq({ vault.check(dir .. '/new/x') }, {})
eq(m.rpc({ id = 1, method = 'tools/call', params = { name = 'list_almalog' } }).result.isError, false) -- 前の名前
-- 添付
local media = require('almanote.media')
local src = vim.fn.tempname()
vim.fn.mkdir(src, 'p')
vim.fn.writefile({ 'x' }, src .. '/請求 書(1).pdf')
vim.fn.writefile({ 'y' }, src .. '/a.png')
eq(media.paths(src .. '/a.png'), { src .. '/a.png' })
eq(media.paths("'" .. src .. "/請求 書(1).pdf' " .. src .. '/a.png'), { src .. '/請求 書(1).pdf', src .. '/a.png' })
eq(media.paths(src .. '/請求\\ 書\\(1\\).pdf'), { src .. '/請求 書(1).pdf' })
eq(media.paths('file://' .. src .. '/%E8%AB%8B%E6%B1%82%20%E6%9B%B8(1).pdf'), { src .. '/請求 書(1).pdf' })
eq(media.paths('/none/a.png'), nil)
eq(media.paths(src .. '/a.png を見て'), nil)
eq(media.add_file(dir, src .. '/請求 書(1).pdf'), '[請求 書(1).pdf](attachments/請求_書_1_.pdf)')
eq(media.add_file(dir, src .. '/a.png'), '![](attachments/a.png)')
eq(media.add_file(dir, src .. '/a.png'), '![](attachments/a-2.png)')
eq(media.image_line('![](attachments/a.png)'), 'attachments/a.png')
eq(media.image_url(' https://x.example/a/b.png?ex=1&format=webp \n'), 'https://x.example/a/b.png?ex=1&format=webp')
eq(media.image_url('https://x.example/page'), nil)
eq(media.image_url('見て https://x.example/a.png'), nil)
-- 探す
local pick = require('almanote.pick')
local pd = vim.fn.tempname()
vim.fn.mkdir(pd, 'p')
local j = { doc.JOURNAL, '' }
for i = 1, 65 do j[#j + 1] = 'x' .. i end
j[5], j[20], j[40] = '紙でやる ABC', '[区切り](2026-12-01.md#1) の話', '紙だけ'
vim.fn.writefile(j, pd .. '/2026-12-22.md')
vim.fn.writefile({ doc.JOURNAL, '', '<a id="1"></a>', '紙', '', '---', '', '続き' }, pd .. '/2026-12-23.md')
vim.fn.writefile({ '# [12-23](2026-12-23.md)', '- 紙の結論' }, pd .. '/2026-W52.md')
local blocks = pick.blocks(pd, 30)
local function labels(q) return vim.tbl_map(function(h) return h.item.label end, pick.filter(blocks, pick.words(q))) end
eq(labels(''), { '2026-12-23(1)', '2026-12-22(3)', '2026-12-22(2)', '2026-12-22(1)' })
eq(labels('紙'), { '2026-12-23(1)', '2026-12-22(2)', '2026-12-22(1)' })
eq(labels('区切り　abc'), { '2026-12-22(1)' }) -- 別々の行でも、同じブロックなら当たる
eq(labels('2026-12-01'), {}) -- リンクの飛び先は探さない
eq(vim.fn.readfile(pd .. '/2026-12-22.md'), j) -- 探すだけでは書き換えない
local hits = pick.filter(pick.lines(pd), pick.words('紙'))
eq(vim.tbl_map(function(h) return h.item.label .. ':' .. h.item.lnum end, hits), { '2026-W52:2', '2026-12-23:4', '2026-12-22:5', '2026-12-22:40' })
-- MCP からのリンク
local ld = vim.fn.tempname()
local lm = require('almanote.mcp').new({ dir = ld, state = ld .. '/s/a.json', today = function() return '2026-12-23' end, lines = 30 })
vim.fn.mkdir(ld, 'p')
vim.fn.writefile(j, ld .. '/2026-12-22.md')
eq(lm.search_journal({ query = '紙' }), '2026-12-22(1) 5行目: 紙でやる ABC\n2026-12-22(2) 40行目: 紙だけ')
eq(tree.read(ld .. '/2026-12-22.md'), j) -- 探すだけでは書き換えない
for _, t in ipairs({ '話\n[[2026-12-22(9)]]', '[[2026-12-01(1)]]', '話 [[紙]]' }) do eq((lm.add_journal({ topics = { t } })), nil) end
eq(vim.fn.filereadable(ld .. '/2026-12-23.md'), 0)
assert(lm.add_journal({ topics = { '前に話した紙の話\n[[2026-12-22(2)]]' } }))
eq(vim.list_slice(tree.read(ld .. '/2026-12-23.md'), 9), { '前に話した紙の話', '[2026-12-22(2)](2026-12-22.md#2)' })
eq(doc.target(tree.read(ld .. '/2026-12-22.md'), '2'), 35)
assert(lm.search_journal({ query = '紙だけ' }):find('^2026%-12%-22%(2%)'))
assert(lm.add_journal({ topics = { '[[2026-12-23(1)]]' }, continue = true })) -- 今日の中へも
eq(vim.list_slice(tree.read(ld .. '/2026-12-23.md'), 9), { '<a id="1"></a>', '前に話した紙の話', '[2026-12-22(2)](2026-12-22.md#2)', '', '[2026-12-23(1)](2026-12-23.md#1)' })
eq((lm.fix_journal({ old = '22(2)](2026-12-22', new = '21(2)](2026-12-21' })), nil)
assert(lm.read_journal({}):find('［2026-12-23(1)］\n前に話した紙の話\n2026-12-22(2)\n', 1, true))
-- 画像の空き。0（今のもの）で渡しても消えず、目印の行の上には取らない
vim.env.ALMANOTE_IMAGES = '1'
local idir = vim.fn.tempname()
vim.fn.mkdir(idir, 'p')
local png = io.open(idir .. '/a.png', 'wb')
png:write('\137PNG\r\n\26\n\0\0\0\rIHDR\0\0\1\0\0\0\1\0')
png:close()
local il = { '![](a.png)', '', 'x', '![](a.png)', '<a id="1"></a>', 'y' }
vim.api.nvim_buf_set_lines(0, 0, -1, false, il)
media.reserve(0, idir, il)
local got = vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_get_namespaces()['almanote.images'], 0, -1, { details = true })
eq(vim.tbl_map(function(m) return { m[2], m[4].virt_lines_above or false, #m[4].virt_lines > 0 } end, got), { { 0, false, true }, { 5, true, true } })
-- 行ごとの時刻
local T = '<time datetime="2026-12-23T10:00:00"></time>'
local raw = { '# 2026-12-23', doc.JOURNAL, '', T .. 'あ', '- ' .. T .. 'い', '## ' .. T .. 'う', '', '---', '古い行', '<a id="1"></a>', T .. '![](a.png)' }
local e = stamp.parse(raw)
eq(stamp.texts(e), { '# 2026-12-23', doc.JOURNAL, '', 'あ', '- い', '## う', '', '---', '古い行', '<a id="1"></a>', '![](a.png)' })
eq(stamp.join(e), raw)
local function upd(lines, g) return stamp.join(stamp.update(e, lines, '2026-12-23T11:11:11', g)) end
local N = '<time datetime="2026-12-23T11:11:11"></time>'
local x = stamp.texts(e)
x[4], x[9] = 'あいう', '古い行を直す' -- 書き換えても、書き始めた時刻のまま。時刻の無い行は無いまま
table.insert(x, 5, '新しい')
table.insert(x, 9, '---')
x[#x + 1] = '```'
x[#x + 1] = 'code'
local r = upd(x)
eq({ r[4], r[5], r[6], r[9], r[11], r[#r - 1], r[#r] }, { T .. 'あいう', N .. '新しい', '- ' .. T .. 'い', '---', '古い行を直す', '```', 'code' })
eq(stamp.join(stamp.update(stamp.parse(r), x, 'zz')), r)
-- 途中で改行したら、前半は元の時刻
eq(stamp.join(stamp.update(stamp.parse({ doc.JOURNAL, T .. 'あい' }), { doc.JOURNAL, 'あ', 'い' }, '2026-12-23T11:11:11')), { doc.JOURNAL, T .. 'あ', N .. 'い' })
-- 消して元に戻しても、時刻は変わらない
local g, d1 = {}, { doc.JOURNAL }
local e1 = stamp.update(stamp.parse({ doc.JOURNAL, T .. 'あ' }), d1, 'zz', g)
eq(stamp.join(stamp.update(e1, { doc.JOURNAL, 'あ' }, 'zz', g)), { doc.JOURNAL, T .. 'あ' })
-- 画像の縮め方。低い画像は縮めず、高いものから。下限より小さくはしない
local fit = require('almanote.media').fit
eq(fit({ 5, 6 }, 20, 8), nil)
eq(fit({ 20 }, 12, 8), 12)
eq(fit({ 20, 4, 20 }, 24, 8), 10)
eq(fit({ 20, 20 }, 6, 8), 8)
-- ページのタイトルとサムネイル
local web = require('almanote.web')
eq(web.url(' https://x.example/a?b=1 \n'), 'https://x.example/a?b=1')
eq(web.url('見て https://x.example/'), nil)
eq(web.url('https://'), nil)
eq(web.parse('<title>x</title><meta content="A &amp; B [1] &#x3042;" property=\'og:title\'><META name="twitter:image" content="/i.png?a=1&amp;b=2">', 'https://x.example/p/q'),
  { title = 'A & B ［1］ あ', image = 'https://x.example/i.png?a=1&b=2' })
eq(web.parse('<!-- <title>no</title> --><title>\n a\n b </title><meta property=og:image content=i.png>', 'https://x.example/p/q?z=/r/'), { title = 'a b', image = 'https://x.example/p/i.png' })
eq(web.parse('<title><a id="1"></a></title>', 'https://x.example/').title, '＜a id="1"＞＜/a＞')
eq(web.parse('<meta charset="Shift_JIS"><title>' .. vim.iconv('日本語', 'utf-8', 'cp932') .. '</title>', 'https://x.example/').title, '日本語')
eq(web.link('t', 'https://x.example/a_(b)'), '[t](https://x.example/a_%28b%29)')
b = buf({ doc.JOURNAL, '', 'a', 'b', '![サムネイル](attachments/a.png)', '[t](https://x.example)', 'c' })
doc.ensure_marks(b, 3)
eq(get(b)[7], '[t](https://x.example)')
eq(get(b)[8], '<a id="2"></a>')
print('ok')
