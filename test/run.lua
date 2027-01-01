-- nvim -l test/run.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local dates, doc = require('almanote.dates'), require('almanote.doc')
local function eq(a, b) assert(vim.deep_equal(a, b), ('%s ≠ %s'):format(vim.inspect(a), vim.inspect(b))) end

-- GM の表示ページはブロックと別。折り返し・画像を含む高さを使い、長い1行も飛ばさない。
do
  local paging = require('almanote.paging')
  local function pages(heights, h)
    return paging.starts(1, #heights, h, function(row) return heights[row] end)
  end
  eq(pages({ 1, 1, 1, 1, 1 }, 3), { { row = 1, offset = 0 }, { row = 4, offset = 0 } })
  eq(pages({ 2, 3, 1 }, 4), { { row = 1, offset = 0 }, { row = 2, offset = 0 } })
  eq(pages({ 9, 1 }, 4), { { row = 1, offset = 0 }, { row = 1, offset = 4 }, { row = 1, offset = 8 } })
  eq(pages({ 4, 4 }, 4), { { row = 1, offset = 0 }, { row = 2, offset = 0 } })
  eq(pages({ 0, 2, 0, 2 }, 2), { { row = 2, offset = 0 }, { row = 4, offset = 0 } })
end

-- [ と ] で移動する先。YAML の --- は数えず、目印と空行は飛ばす
eq(doc.topics({ '---', 'created: x', '---', '# 目次', '', '- [1](#1) あ', '', '# ジャーナル', '', '<a id="1"></a>', 'あ', 'い', '', '---', '', '---', '<a id="2"></a>', '', 'う', '', '---', '' }), { 11, 19 })
eq(doc.ends({ '# ジャーナル', '', 'あ', 'い', '', '---', '', 'う', '' }), { 4, 8 })

eq(dates.parent('2026-12-23'), '2026-12-w4')
eq(dates.parent('2026-12-w4'), '2026-12')
eq(dates.parent('2026-12-19'), '2026-12-w3') -- 土曜
eq(dates.parent('2026-12-20'), '2026-12-w4') -- 日曜から
eq(dates.parent('2026-12-26'), '2026-12-w4') -- 土曜まで
eq(dates.parent('2026-12-31'), '2026-12-w5') -- 5日あるので、それで1つの週
eq(dates.parent('2027-01-01'), '2027-01-w1') -- 2日の端切れは後ろへ
eq(dates.parent('2027-01-09'), '2027-01-w1')
eq(dates.parent('2027-01-10'), '2027-01-w2')
eq(dates.parent('2027-01-31'), '2027-01-w4') -- 1日の端切れは前へ
eq(dates.label('2027-01-w1'), '第1〜2週（1/1〜9）')
eq(dates.label('2027-01-w4'), '第5〜6週（1/24〜31）')
eq(dates.label('2027-04-w1'), '第1〜2週（4/1〜10）') -- 3日はくっつく
eq(dates.label('2027-09-w1'), '第1週（9/1〜4）') -- 4日はくっつかない
eq(dates.label('2027-08-w1'), '第1週（8/1〜7）') -- 日曜から始まる月
eq(dates.kind('2027-01-w5'), nil) -- 4週までの月
eq(dates.kind('2026-W52'), nil)
-- どの日も、名前に書いてある範囲の週に入り、週は4〜10日
do
  for i = 0, 28 * 366 do
    local d = os.date('%Y-%m-%d', os.time({ year = 2024, month = 1, day = 1 + i, hour = 12 }))
    local w = dates.parent(d)
    local m, a, z = dates.label(w):match('（(%d+)/(%d+)〜(%d+)）')
    local dd = tonumber(d:sub(9))
    assert(dates.kind(w) == 'week' and tonumber(m) == tonumber(d:sub(6, 7)) and tonumber(a) <= dd and dd <= tonumber(z), d)
    assert(z - a + 1 >= 4 and z - a + 1 <= 10, w)
  end
end
eq(dates.parent('2026-12'), '2026')
eq(dates.parent('2026'), 'index')
eq(dates.parent('index'), nil)
eq(dates.label('2026-12-w4'), '第4週（12/20〜26）')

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
eq(vim.list_slice(tree.read(f), 4), { '# 2026-12-23（水）', '[第4週（12/20〜26）](2026-12-w4.md)', '', doc.JOURNAL, '', '---', '', '樹種の話', '', '二行目', '', '---', '', '別の話' })
assert(m.add_journal({ topics = { '続き' }, continue = true }))
assert(m.add_journal({ topics = { '新しい話' } }))
eq(vim.list_slice(tree.read(f), 17), { '別の話', '', '続き', '', '---', '', '新しい話' })
assert(m.fix_journal({ old = '樹種', new = '数珠' }))
eq(tree.read(f)[11], '数珠の話')
eq(vim.list_slice(vim.fn.readfile(dir .. '/2026-12-w4.md'), 4), { '# 2026年12月 第4週（12/20〜26）', '[12月](2026-12.md)', '', '# [12-23](2026-12-23.md)' })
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
hand[19] = '続きを書き換えた'
vim.fn.writefile(hand, f)
eq((m.fix_journal({ old = '手で', new = 'x' })), nil) -- 手で書いた行
eq((m.fix_journal({ old = '続き', new = 'x' })), nil) -- 後から書き換えた行
eq(tree.read(f), hand)
-- 読む・探す
vim.fn.writefile({ '# 目次', '  - [1](#1) 見出し', '', doc.JOURNAL, '', '<a id="1"></a>', '本文 Index', '<a id="r1"></a>', '大事' }, dir .. '/2026-12-22.md')
vim.fn.writefile({ '# [12-22](2026-12-22.md)', '- [大事](2026-12-22.md#r1)' }, dir .. '/2026-12-w4.md')
vim.fn.writefile({ 'secret' }, dir .. '/note.md')
eq(m.read_journal({ name = '2026-12-22' }), '2026-12-22\n# 目次\n  - 見出し\n\n# ジャーナル\n\n［2026-12-22(1)］\n本文 Index\n大事')
eq(m.read_journal({ name = '2026-12-w4' }), '2026-12-w4\n# 2026-12-22\n- 大事（2026-12-22）')
assert(m.read_journal({}):find('数珠の話', 1, true))
eq((m.read_journal({ name = 'note' })), nil)
eq((m.read_journal({ name = '../note' })), nil)
eq((m.read_journal({ name = '2026-12-01' })), nil)
eq(m.search_journal({ query = '本文　index' }), '2026-12-22(1) 7行目: 本文 Index')
eq(m.list_journal({}), '一番上: index\n年: 2026\n月: 2026-12\n週: 2026-12-w4\n日: 2026-12-23 2026-12-22')
-- 取り消す：最後に入れた1回分だけ
do
  local ud = vim.fn.tempname()
  local u = require('almanote.mcp').new({ dir = ud, state = ud .. '/s/a.json', today = function() return '2026-12-23' end })
  local uf = ud .. '/2026-12-23.md'
  local function now() return vim.list_slice(tree.read(uf), 7) end
  local function edit(f) local l = tree.read(uf) f(l) tree.write(uf, table.concat(l, '\n') .. '\n') end
  eq((u.undo_journal()), nil)
  assert(u.add_journal({ topics = { '一' } }))
  local one = now()
  assert(u.add_journal({ topics = { '二\n二の続き', '三' } }))
  assert(u.fix_journal({ old = '三', new = '参' })) -- 直した後でも取り消せる
  assert(u.undo_journal():find('二の続き\n\n---\n\n参', 1, true))
  eq(now(), one)
  eq((u.undo_journal()), nil) -- 続けて前のものまでは消さない
  eq((u.fix_journal({ old = '参', new = 'x' })), nil)
  eq(now(), one)
  -- 最後に入れた話を、誤字も改行も区切りもまとめて整え直す
  assert(u.add_journal({ topics = { '雨だから加差を持って行く\nリンゴも飼う' } }))
  assert(u.fix_journal({ topics = { '雨だから\n傘を持って行く', 'リンゴも買う' } }))
  eq(now(), vim.list_extend(vim.deepcopy(one), { '', '---', '', '雨だから', '傘を持って行く', '', '---', '', 'リンゴも買う' }))
  eq((u.fix_journal({ topics = { '全然ちがう長い話に書き換えてしまうのはだめ。' .. ('長い'):rep(30) } })), nil)
  -- 何か所でも一度に。一つでもだめなら、何も直さない
  local b4 = now()
  eq((u.fix_journal({ fixes = { { old = '傘', new = '日傘' }, { old = '無い言葉', new = 'x' } } })), nil)
  eq(now(), b4)
  assert(u.fix_journal({ fixes = { { old = '傘', new = '日傘' }, { old = 'リンゴ', new = 'りんご' }, { old = '日傘を', new = '雨傘を' } } }))
  eq(now()[#now()], 'りんごも買う')
  assert(vim.tbl_contains(now(), '雨傘を持って行く'))
  assert(u.undo_journal()) -- 整え直した後も、まとめて取り消せる
  eq(now(), one)
  -- 改行されずに届いた長い話だけ、改行と空行を入れる
  local long = '今日は朝から雨だったから洗濯はやめて部屋の片付けをしてたんだけど途中で昔のノートが出てきてつい読んじゃったそういえばりんごが安かった'
  assert(u.add_journal({ topics = { long } }))
  assert(#now() > #one + 5 and table.concat(now()):find(long, 1, true))
  assert(u.undo_journal())
  -- 後ろに手で書いた文は残る
  assert(u.add_journal({ topics = { '四' } }))
  edit(function(l) vim.list_extend(l, { '', '手書き' }) end)
  assert(u.undo_journal())
  eq(now(), vim.list_extend(vim.deepcopy(one), { '', '手書き' }))
  -- 書き換えられていたら、触らない
  assert(u.add_journal({ topics = { '五\n六' } }))
  edit(function(l) l[#l] = '六を書き換えた' end)
  local kept = now()
  eq((u.undo_journal()), nil)
  eq(now(), kept)
  -- 目次にまとめた後は、触らない
  vim.fn.delete(uf)
  assert(u.add_journal({ topics = { '七' } }))
  tree.write(uf, table.concat({ '# 2026-12-23（水）', '', '# 目次', '- [1](#1) まとめ', '', doc.JOURNAL, '', '<a id="1"></a>', '七', '' }, '\n'))
  eq((u.undo_journal()), nil)
  assert(vim.tbl_contains(tree.read(uf), '七'))
  -- 一番上を消しても、次の話の区切りは残る。全部消えたら、区切りも残らない
  vim.fn.delete(uf)
  assert(u.add_journal({ topics = { '八' } }))
  edit(function(l) vim.list_extend(l, { '', '---', '', '九' }) end)
  assert(u.undo_journal())
  local head = tree.read(uf)
  eq(head[#head], '九')
  eq(vim.list_slice(head, #head - 4), { doc.JOURNAL, '', '---', '', '九' })
end
-- 書き込めるが、読めない設定：どの返事にも、前に書いたものが出ない
do
  local bd, on = vim.fn.tempname(), true
  local b = require('almanote.mcp').new({ dir = bd, state = bd .. '/s/a.json', today = function() return '2026-12-23' end, conf = function() return { mcp = { read = on } } end })
  assert(b.add_journal({ topics = { '秘密の一 ひみつ', '秘密の二' } }))
  local w = tree.read(bd .. '/2026-12-23.md')
  w[#w + 1] = '手書きの秘密'
  vim.fn.writefile(w, bd .. '/2026-12-23.md')
  on = false
  local said = {}
  local function call(name, a)
    local r = b.rpc({ id = 1, method = 'tools/call', params = { name = name, arguments = a or {} } }).result
    said[#said + 1] = r.content[1].text
    return not r.isError, r.content[1].text
  end
  local function hello() local i = b.rpc({ id = 1, method = 'initialize' }).result.instructions said[#said + 1] = i return i end
  assert(not hello():find('search_journal', 1, true) and hello():find('書き方', 1, true))
  local names = vim.tbl_map(function(t) assert(not t.description:find('[[', 1, true)) return t.name end, b.rpc({ id = 1, method = 'tools/list' }).result.tools)
  eq(names, { 'add_journal', 'read_manual', 'attach_journal', 'fix_journal', 'undo_journal' })
  for _, n in ipairs({ 'list_journal', 'read_journal', 'search_journal', 'list_almalog', 'read_almalog', 'search_almalog' }) do eq((call(n, { query = '秘密', name = '2026-12-23' })), false) end
  call('read_manual')
  local good, text = call('add_journal', { topics = { '新しい言葉' } })
  assert(good and not text:find('---', 1, true), text)
  eq(tree.read(bd .. '/2026-12-23.md')[#tree.read(bd .. '/2026-12-23.md')], '新しい言葉')
  -- 有る日も無い日も、返事は同じ
  local _, l1 = call('add_journal', { topics = { '[[2026-12-23(1)]]' } })
  local _, l2 = call('add_journal', { topics = { '[[2020-01-01(1)]]' } })
  eq(l1, l2)
  local _, f1 = call('fix_journal', { old = 'ひみつ', new = 'x' }) -- 前に入れたもの
  local _, f2 = call('fix_journal', { old = '手書き', new = 'x' })
  local _, f3 = call('fix_journal', { old = '無い言葉', new = 'x' })
  eq(f1, f2) eq(f2, f3)
  assert(call('fix_journal', { topics = { '新しい言葉' } }))
  assert(call('fix_journal', { old = '新しい', new = '真新しい' })) -- 今入れたものは直せる
  eq(tree.read(bd .. '/2026-12-23.md')[#tree.read(bd .. '/2026-12-23.md')], '真新しい言葉')
  local _, u1 = call('undo_journal')
  assert(not u1:find('真新しい', 1, true))
  eq((call('undo_journal')), false)
  eq(tree.read(bd .. '/2026-12-23.md')[#tree.read(bd .. '/2026-12-23.md')], '手書きの秘密')
  for _, t in ipairs(said) do assert(not t:find('秘密', 1, true) and not t:find('ひみつの', 1, true), t) end
  on = true
  assert(call('search_journal', { query = '秘密' }))
end
vim.fn.writefile({ doc.JOURNAL, '', ('あ'):rep(15000), ('い'):rep(15000), 'う' }, dir .. '/2026-12-20.md')
assert(m.read_journal({ name = '2026-12-20' }):find('from = 4', 1, true))
assert(m.read_journal({ name = '2026-12-20', from = 4 }):find('う', 1, true))
b = buf({ '# [第4週（12/21〜27）](2026-12-w4.md)', '- 結論' })
doc.add_section(b, '2026-12-w4', dates.label('2026-12-w4'))
eq(get(b), { '# [第4週（12/20〜26）](2026-12-w4.md)', '- 結論' })
-- 一番上の決まった行
b = buf({ '[第3週（12/14〜20）](2026-12-w3.md)', '', doc.JOURNAL })
doc.ensure_head(b, '2026-12-20', '2026-12-20')
eq(get(b), { '---', 'created: 2026-12-20', '---', '# 2026-12-20（日）', '[第4週（12/20〜26）](2026-12-w4.md)', '', doc.JOURNAL })
b = buf({ '---', 'mood: x', '---', '# 2026-12-20（日） 大掃除', doc.JOURNAL })
doc.ensure_head(b, '2026-12-20', '2026-12-20')
doc.ensure_head(b, '2026-12-20', 'z')
eq(get(b), { '---', 'created: 2026-12-20', 'mood: x', '---', '# 2026-12-20（日） 大掃除', '[第4週（12/20〜26）](2026-12-w4.md)', doc.JOURNAL })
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
local win = vim.fn.has('win32') == 1
local src = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(src, 'p')
vim.fn.writefile({ 'x' }, src .. '/請求 書(1).pdf')
vim.fn.writefile({ 'y' }, src .. '/a.png')
eq(media.paths(src .. '/a.png'), { src .. '/a.png' })
eq(media.paths("'" .. src .. "/請求 書(1).pdf' " .. src .. '/a.png'), { src .. '/請求 書(1).pdf', src .. '/a.png' })
if win then
  local back = src:gsub('/', '\\')
  eq(#media.paths('"' .. back .. '\\請求 書(1).pdf" ' .. back .. '\\a.png'), 2)
else eq(media.paths(src .. '/請求\\ 書\\(1\\).pdf'), { src .. '/請求 書(1).pdf' }) end
eq(media.paths('file://' .. (win and '/' or '') .. src .. '/%E8%AB%8B%E6%B1%82%20%E6%9B%B8(1).pdf'), { src .. '/請求 書(1).pdf' })
eq(media.paths('/none/a.png'), nil)
eq(media.paths(src .. '/a.png を見て'), nil)
-- ファイル名は作った日時。表示名は元の名前のまま
local added = media.add_file(dir, src .. '/請求 書(1).pdf')
assert(added:match('^%[請求 書%(1%)%.pdf%]%(attachments/%d%d%d%d%d%d%d%d%d%d%d%d%d%d[%-%d]*%.pdf%)$'), added)
local one, two = media.add_file(dir, src .. '/a.png'), media.add_file(dir, src .. '/a.png')
assert(one:match('^!%[%]%(attachments/%d%d%d%d%d%d%d%d%d%d%d%d%d%d[%-%d]*%.png%)$') and one ~= two, one .. two)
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
vim.fn.writefile({ '# [12-23](2026-12-23.md)', '- 紙の結論' }, pd .. '/2026-12-w4.md')
local blocks = pick.blocks(pd, 30)
local function labels(q) return vim.tbl_map(function(h) return h.item.label end, pick.filter(blocks, pick.words(q))) end
eq(labels(''), { '2026-12-23(1)', '2026-12-22(3)', '2026-12-22(2)', '2026-12-22(1)' })
eq(labels('紙'), { '2026-12-23(1)', '2026-12-22(2)', '2026-12-22(1)' })
eq(labels('区切り　abc'), { '2026-12-22(1)' }) -- 別々の行でも、同じブロックなら当たる
eq(labels('2026-12-01'), {}) -- リンクの飛び先は探さない
eq(vim.fn.readfile(pd .. '/2026-12-22.md'), j) -- 探すだけでは書き換えない
local hits = pick.filter(pick.lines(pd), pick.words('紙'))
eq(vim.tbl_map(function(h) return h.item.label .. ':' .. h.item.lnum end, hits), { '2026-12-w4:2', '2026-12-23:4', '2026-12-22:5', '2026-12-22:40' })
-- 自分で書いたまとめがあるブロックは、一覧でそれを見せる
vim.fn.writefile({ doc.TOC, doc.prefix(1) .. '自分の[まとめ](x.md)', '', doc.JOURNAL, '', '<a id="1"></a>', '本文' }, pd .. '/2026-12-24.md')
eq(pick.blocks(pd, 30)[1].sum, '自分のまとめ')
eq(pick.blocks(pd, 30)[2].sum, nil)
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
eq(vim.list_slice(tree.read(ld .. '/2026-12-23.md'), 11), { '前に話した紙の話', '[2026-12-22(2)](2026-12-22.md#2)' })
eq(doc.target(tree.read(ld .. '/2026-12-22.md'), '2'), 35)
assert(lm.search_journal({ query = '紙だけ' }):find('^2026%-12%-22%(2%)'))
assert(lm.add_journal({ topics = { '[[2026-12-23(1)]]' }, continue = true })) -- 今日の中へも
eq(vim.list_slice(tree.read(ld .. '/2026-12-23.md'), 11), { '<a id="1"></a>', '前に話した紙の話', '[2026-12-22(2)](2026-12-22.md#2)', '', '[2026-12-23(1)](2026-12-23.md#1)' })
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
-- 前の版の週（ISO の番号で、月をまたぐ）を移す
local weeks = require('almanote.weeks')
local wd, wb = vim.fn.tempname(), vim.fn.tempname()
vim.fn.mkdir(wd, 'p')
local function w(n, l) vim.fn.writefile(l, wd .. '/' .. n .. '.md') end
local function r2(n) return vim.fn.readfile(wd .. '/' .. n .. '.md') end
w('2026-W52', { '---', 'created: 2026-12-23', 'mood: x', '---', '# 2026年 W52（12/20〜26） 冬至', '[12月](2026-12.md)', '', 'まえがき', '', '# [12-23](2026-12-23.md) メモ', '- 結論', '  - 続き', '', '# 自分の見出し', '- 自由', '', '# [12-24](2026-12-24.md)' })
w('2026-W53', { '---', 'created: 2026-12-28', '---', '# 2026年 W53（12/27〜1/2）', '[12月](2026-12.md)', '', '# [12-28](2026-12-28.md)', '- 年末', '', '# [01-01](2027-01-01.md)', '- 元日 [前の週](2026-W52.md)' })
w('2027-W04', { '# [01-25](2027-01-25.md)', '- a' })
w('2027-W05', { '# [01-31](2027-01-31.md)', '- b', '', '# [02-01](2027-02-01.md)', '- c' })
w('2026-12', { '---', 'created: 2026-12-23', '---', '# 2026年12月', '[2026年](2026.md)', '', '# [W52（12/20〜26）](2026-W52.md)', '- 週の結論', '', '# [W53（12/27〜1/2）](2026-W53.md)', '- 年末の結論' })
w('2027-01', { '# [W04（1/24〜30）](2027-W04.md)', '- 一', '', '# [W05（1/31〜2/6）](2027-W05.md)', '- 二' })
w('2026-12-23', { '---', 'created: x', '---', '# 2026-12-23（水）', '[W52（12/20〜26）](2026-W52.md)', '', doc.JOURNAL, '', '<time datetime="2026-12-23T10:00:00"></time>本文 2026-W52 と [W53](2026-W53.md)' })
w('2027-01-01', { '---', 'created: x', '---', '# 2027-01-01（金）', '[W53（12/27〜1/2）](2026-W53.md)', '', doc.JOURNAL, '', '元日' })
w('memo', { 'ただのメモ' })
-- 別の週に同じ言葉があっても、抜けない
w('2027-02', { '# [W06（2/7〜13）](2027-W06.md)', '- 同じ', '', '# [W08（2/21〜27）](2027-W08.md)', '- 違う', '', '# [W09（2/28〜3/6）](2027-W09.md)', '- 同じ' })
local olds = {}
for f in vim.fs.dir(wd) do olds[f] = vim.fn.readfile(wd .. '/' .. f) end
assert(weeks.migrate(wd, wb):find('移しました', 1, true))
for f, l in pairs(olds) do eq(vim.fn.readfile(vim.fn.glob(wb .. '/*/' .. f)), l) end -- 控え
for f in vim.fs.dir(wd) do assert(not f:find('-W', 1, true), f) end
eq(r2('2026-12-w4'), { '---', 'created: 2026-12-23', 'mood: x', '---', '# 2026年12月 第4週（12/20〜26） 冬至', '[12月](2026-12.md)', '', 'まえがき', '', '# [12-23](2026-12-23.md) メモ', '- 結論', '  - 続き', '', '# 自分の見出し', '- 自由', '', '# [12-24](2026-12-24.md)' })
eq(vim.list_slice(r2('2026-12-w5'), 4), { '# 2026年12月 第5週（12/27〜31）', '[12月](2026-12.md)', '', '# [12-28](2026-12-28.md)', '- 年末' })
eq(vim.list_slice(r2('2027-01-w1'), 4), { '# 2027年1月 第1〜2週（1/1〜9）', '[1月](2027-01.md)', '', '# [01-01](2027-01-01.md)', '- 元日 [前の週](2026-12-w4.md)' })
eq(vim.list_slice(r2('2027-01-w4'), 4), { '# 2027年1月 第5〜6週（1/24〜31）', '[1月](2027-01.md)', '', '# [01-25](2027-01-25.md)', '- a', '', '# [01-31](2027-01-31.md)', '- b' })
eq(vim.list_slice(r2('2027-02-w1'), 7), { '# [02-01](2027-02-01.md)', '- c' })
eq(vim.list_slice(r2('2026-12'), 7), { '# [第4週（12/20〜26）](2026-12-w4.md)', '- 週の結論', '', '# [第5週（12/27〜31）](2026-12-w5.md)', '- 年末の結論' })
eq(vim.list_slice(r2('2027-01'), 6), { '', '# [第1〜2週（1/1〜9）](2027-01-w1.md)', '', '# [第5〜6週（1/24〜31）](2027-01-w4.md)', '- 一', '', '- 二' })
eq(r2('2026-12-23')[5], '[第4週（12/20〜26）](2026-12-w4.md)')
eq(r2('2026-12-23')[9], '<time datetime="2026-12-23T10:00:00"></time>本文 2026-W52 と [W53](2026-12-w5.md)')
eq(r2('2027-01-01')[5], '[第1〜2週（1/1〜9）](2027-01-w1.md)')
eq(vim.list_slice(r2('2027-02'), 9), { '# [第2週（2/7〜13）](2027-02-w2.md)', '- 同じ', '', '# [第4〜5週（2/21〜28）](2027-02-w4.md)', '- 違う', '', '- 同じ' })
eq(r2('memo'), { 'ただのメモ' })
eq(weeks.migrate(wd, wb), nil) -- 二度目は何もしない
-- 途中で止まって古いファイルが残っていても、やり直して二重にならない
local done = {}
for f in vim.fs.dir(wd) do done[f] = vim.fn.readfile(wd .. '/' .. f) end
for f, l in pairs(olds) do if f:find('-W', 1, true) then vim.fn.writefile(l, wd .. '/' .. f) end end
weeks.migrate(wd, wb)
for f in vim.fs.dir(wd) do eq(vim.fn.readfile(wd .. '/' .. f), done[f]) end
-- 文字の大きさ。0（端末のまま）と、決めた大きさを行き来する
do
  local set, it = require('almanote.settings'), nil
  for _, x in ipairs(set.ITEMS) do if x.key == 'font' then it = x end end
  eq({ set.step(it, 0, 1), set.step(it, 0, -1), set.step(it, 12, 1), set.step(it, 8, -1), set.step(it, 40, 1) }, { 12, 0, 13, 0, 40 })
  -- どの端末に頼むか。Konsole から開いた別の端末を、Konsole と間違えない
  local keep, names = {}, { 'TMUX', 'STY', 'SSH_TTY', 'TERM', 'TERM_PROGRAM', 'KITTY_WINDOW_ID', 'ALACRITTY_SOCKET', 'ALACRITTY_WINDOW_ID', 'KONSOLE_DBUS_SERVICE', 'KONSOLE_DBUS_SESSION' }
  for _, n in ipairs(names) do keep[n] = vim.env[n] end
  local function kind(e)
    for _, n in ipairs(names) do vim.env[n] = e[n] end
    return require('almanote.font').kind() or '-'
  end
  local K = { KONSOLE_DBUS_SERVICE = ':1.0', KONSOLE_DBUS_SESSION = '/Sessions/1', TERM = 'xterm-256color' }
  local function with(x) return vim.tbl_extend('force', K, x) end
  local got = { kind(K), kind(with({ TERM = 'xterm-kitty' })), kind(with({ TERM_PROGRAM = 'WezTerm' })), kind(with({ TMUX = 'x' })), kind(with({ KITTY_WINDOW_ID = '1' })), kind({ TERM = 'xterm' }) }
  for _, n in ipairs(names) do vim.env[n] = keep[n] end
  eq(got, { 'konsole', 'kitty', '-', '-', 'konsole', '-' })
end
-- 言葉。コードにある文言は全部訳があり、差し込む所の数も合う
local lang = require('almanote.lang')
do
  local keys = {}
  for _, it in ipairs(require('almanote.settings').ITEMS) do for _, k in ipairs({ 'section', 'label', 'help' }) do if it[k] and it[k] ~= 'vault' then keys[it[k]] = true end end end
  local files = vim.fn.glob('lua/almanote/*.lua', false, true)
  files[#files + 1] = 'init.lua'
  for _, f in ipairs(files) do
    local s = table.concat(vim.fn.readfile(f), '\n')
    for _, pat in ipairs({ "[^%w_]T%((%b'')%)", "lang%.t%((%b'')%)", "one%(k%.%w+, (%b'')%)" }) do
      for q in s:gmatch(pat) do keys[assert(loadstring('return ' .. q))()] = true end
    end
  end
  keys['index'] = nil
  assert(vim.tbl_count(keys) > 150)
  local function specs(s) local o = {} for x in s:gmatch('%%[ds]') do o[#o + 1] = x end return o end
  for k in pairs(keys) do
    local e = assert(lang.TEXT[k], '訳がない: ' .. k)
    for i = 1, 2 do eq(specs(assert(e[i])), specs(k)) end
  end
end
lang.set('en')
eq({ lang.label('2027-01-w1'), lang.title('2026-12-24'), lang.title('2027-01-w1'), lang.head(doc.TOC), lang.t('今日') }, { 'Weeks 1–2 (1/1–9)', '2026-12-24 (Thu)', 'January 2027 · Weeks 1–2 (1/1–9)', '# Contents', 'today' })
lang.set('ru')
eq({ lang.label('2027-01-w1'), lang.label('2027-01') }, { 'Недели 1–2 (1–9.01)', 'Январь' })
lang.set('ja')
eq(lang.label('2027-01-w1'), '第1〜2週（1/1〜9）')
-- 設定とマニュアル
local cfg = vim.fn.tempname()
vim.fn.mkdir(cfg, 'p')
local stdpath = vim.fn.stdpath
vim.fn.stdpath = function(w) return w == 'config' and cfg or stdpath(w) end
local settings, manual = require('almanote.settings'), require('almanote.manual')
eq(settings.load().lines, 30)
vim.fn.writefile({ "return { lines = 20, left = 'x', keys = { up = 'K' }, mcp = { fix = false } }" }, cfg .. '/config.lua')
local sc = settings.load()
eq({ sc.lines, sc.left, sc.keys.up, sc.mcp.fix, sc.mcp.add }, { 20, 0.6, 'K', false, true })
settings.save(sc, 'thumb', 20)
settings.save(sc, 'mcp.attach', false)
sc = settings.load()
eq({ sc.thumb, sc.mcp.attach, sc.mcp.fix }, { 20, false, false })
vim.fn.writefile({ '{ "lines": 9999, "lang": "xx", "ime": 3' }, cfg .. '/settings.json') -- 壊れている
eq(settings.load().lines, 20)
vim.fn.writefile({ '{ "lines": 9999, "lang": "xx", "ime": 3 }' }, cfg .. '/settings.json') -- 範囲の外
sc = settings.load()
eq({ sc.lines, sc.lang, sc.ime }, { 20, 'ja', true })
eq(settings.step({ range = { 0.3, 0.8, 0.05 } }, 0.8, 1), 0.8)
eq(settings.step({ range = { 0.3, 0.8, 0.05 } }, 0.6, -1), 0.55)
os.remove(cfg .. '/config.lua')
os.remove(cfg .. '/settings.json')
-- AI は、マニュアルを読むまで入れられない。書き換わったら、また読む
local ad = vim.fn.tempname()
vim.fn.mkdir(ad, 'p')
local function mk(o) return require('almanote.mcp').new(vim.tbl_extend('force', { dir = ad, state = ad .. '/s/a.json', today = function() return '2026-12-24' end, conf = function() return (settings.load()) end, files = true }, o or {})) end
local am = mk()
local function call(x, name, args) local r = x.rpc({ id = 1, method = 'tools/call', params = { name = name, arguments = args } }).result return not r.isError, r.content[1].text end
local ok1, text1 = call(am, 'add_journal', { topics = { '一' } })
assert(not ok1 and text1:find('一文ごとに改行', 1, true))
eq(vim.fn.filereadable(ad .. '/2026-12-24.md'), 0)
eq((call(am, 'add_journal', { topics = { '一' } })), true)
vim.fn.writefile({ '短く' }, manual.path())
eq({ call(am, 'read_manual') }, { true, '短く\n' })
eq((call(am, 'add_journal', { topics = { '二' } })), true)
vim.fn.writefile({ 'もっと短く' }, manual.path())
eq((call(am, 'add_journal', { topics = { '三' } })), false)
assert(am.rpc({ id = 1, method = 'initialize' }).result.instructions:find('もっと短く', 1, true))
-- 止めた道具は、一覧にも出ず、呼んでも動かない
settings.save(settings.load(), 'mcp.read', false)
eq((call(am, 'read_journal')), false)
eq(vim.tbl_contains(vim.tbl_map(function(t) return t.name end, am.rpc({ id = 1, method = 'tools/list' }).result.tools), 'read_journal'), false)
-- 設定を読めない時・形が違う時も、読めるようには戻らない
do
  local p = vim.fn.stdpath('config') .. '/settings.json'
  local keep = vim.fn.readfile(p)
  for _, x in ipairs({ '{ こわれた', '', '{"mcp":{"read":"false"}}' }) do
    vim.fn.writefile({ x }, p)
    eq(settings.load().mcp.read, false)
  end
  vim.fn.writefile({ '{ こわれた' }, p)
  settings.save(settings.load(), 'thumb', 20)
  eq(settings.load().mcp.read, false)
  vim.fn.writefile(keep, p)
end
settings.save(settings.load(), 'mcp.read', true)
eq((call(am, 'read_journal')), true)
-- 添付
local pdf = src .. '/資料 1.pdf'
vim.fn.writefile({ '%PDF-1.4' }, pdf)
assert(call(am, 'attach_journal', { path = pdf }))
-- 添付のファイル名は作った日時
local function stamped(l) return (l:gsub('attachments/%d%d%d%d%d%d%d%d%d%d%d%d%d%d[%-%d]*', 'attachments/T')) end
eq(vim.tbl_map(stamped, vim.list_slice(tree.read(ad .. '/2026-12-24.md'), 16)), { '', '---', '', '[資料 1.pdf](attachments/T.pdf)' })
assert(call(am, 'attach_journal', { path = pdf, continue = true }))
eq(vim.tbl_map(stamped, vim.list_slice(tree.read(ad .. '/2026-12-24.md'), 20)), { '', '[資料 1.pdf](attachments/T.pdf)' })
vim.fn.mkdir(src .. '/.ssh', 'p')
vim.fn.writefile({ 'k' }, src .. '/.ssh/key.txt')
vim.fn.writefile({ 'k' }, src .. '/run.sh')
vim.uv.fs_symlink(src .. '/.ssh/key.txt', src .. '/link.txt')
for _, p in ipairs({ src .. '/.ssh/key.txt', src .. '/link.txt', src .. '/run.sh', src, 'a.pdf' }) do eq((call(am, 'attach_journal', { path = p })), false) end
eq((call(mk({ files = false }), 'attach_journal', { path = pdf })), false)
eq((call(am, 'attach_journal', { url = 'file:///etc/passwd' })), false)
eq((call(am, 'attach_journal', {})), false)
local attach = require('almanote.attach')
for _, ip in ipairs({ '127.0.0.1', '10.1.1.1', '192.168.0.2', '172.20.0.1', '100.100.1.1', '169.254.1.1', '::1', 'fd00::1', 'fe80::1', '::ffff:127.0.0.1', '' }) do assert(attach.private(ip), ip) end
for _, ip in ipairs({ '8.8.8.8', '172.32.0.1', '100.128.0.1', '2606:4700::1' }) do assert(not attach.private(ip), ip) end
eq(attach.name('../../a<b>\n.png'), 'ab.png')
if vim.fn.executable('curl') == 0 then
  print('ok（curl が無いので、送るページは試していない）')
  do return end
end
-- 送るページ。実際に HTTP で
do
  local http, KEY = require('almanote.http'), ('a'):rep(64)
  local wm
  local up = require('almanote.upload').new(function(...) return wm.receive(...) end, http.token)
  wm = mk({ files = false, page = function() return 'http://127.0.0.1:47999' .. up.create() end })
  local server = assert(http.listen({ port = 47999, key = KEY, upload = up, handle = function(b) return vim.json.encode(wm.rpc(vim.json.decode(b))) end }))
  local function curl(...)
    local r
    vim.system({ 'curl', '-s', '--noproxy', '*', '-w', '\n%{http_code}', ... }, {}, function(x) r = x end)
    vim.wait(20000, function() return r ~= nil end)
    return r.stdout:match('^(.*)\n(%d+)$')
  end
  local _, t = call(wm, 'attach_journal')
  local url = t:match('http://%S+')
  local page, code = curl(url)
  eq(code, '200')
  assert(page:find('写真やファイルを選ぶ', 1, true) and not page:find('%%%u+%%'))
  local big = vim.fn.tempname()
  local bf = io.open(big, 'wb')
  bf:write('\137PNG\r\n\26\n', ('\0\r\n\255'):rep(2000000))
  bf:close()
  eq({ curl('-X', 'POST', '-H', 'X-Name: IMG%E5%86%99%E7%9C%9F.jpg', '--data-binary', '@' .. big, url) }, { 'ok', '200' })
  local img = tree.read(ad .. '/2026-12-24.md')[25]
  eq(stamped(img), '![](attachments/T.png)')
  eq((vim.system({ 'cmp', big, ad .. '/' .. img:match('%((.-)%)') }):wait()).code, 0)
  eq(select(2, curl('-X', 'POST', '-H', 'X-Name: a.html', '-d', 'x', url)), '400')
  eq(select(2, curl((url:gsub('%x%x$', '00')))), '404')
  eq(select(2, curl('http://127.0.0.1:47999/mcp/x')), '404')
  eq(select(2, curl('http://127.0.0.1:47999/mcp/' .. KEY)), '405')
  assert(curl('-d', '{"id":1,"method":"ping"}', 'http://127.0.0.1:47999/mcp/' .. KEY):find('result', 1, true))
  settings.save(settings.load(), 'mcp.attach', false)
  eq(select(2, curl('-X', 'POST', '-H', 'X-Name: a.png', '-d', 'x', url)), '400')
  server:close()
end
vim.fn.stdpath = stdpath
print('ok')
