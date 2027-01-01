-- nvim -l test/vimcases.lua <書き出す先> [種] [回数]
-- でたらめな文書をたくさん作り、Neovim 版の結果を書き出す。test/parity.vim が、Vim 版で同じになるかを見る
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local out = assert(io.open(_G.arg[1], 'wb'))
math.randomseed(tonumber(_G.arg[2]) or 1)
local N = tonumber(_G.arg[3]) or 400
local dates, doc, stamp, merge, wrap = require('almanote.dates'), require('almanote.doc'), require('almanote.stamp'), require('almanote.merge'), require('almanote.wrap')
local r = math.random
local function one(t) return t[r(#t)] end
local function case(f, args, want) out:write(vim.fn.json_encode({ f, args, want }) .. '\n') end
local function buf(lines, f)
  local b = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
  local x = f(b)
  local l = vim.api.nvim_buf_get_lines(b, 0, -1, false)
  vim.api.nvim_buf_delete(b, { force = true })
  return l, x
end

local TOCS = { '一つ目', 'a[0] の話', '閉じない ] 字', '[引用](2026-12-01.md#1)', '2', '', '後ろに空白 ', '[括弧]' }
local DAY = { '2026-12-24', '2026-12-01', '2026-02-28', '2024-02-29', '2025-08-31', '2027-01-03' }
local UP = { '2026-12-w4', '2026-12', '2026', 'index', '2026-02-w1' }
local LINE = { '', '', '', 'うーん、傘どうしよう。', '晴れてる', '晴れてる', '- りんご', '  - 青い', '* 星', '1. 一つ', '12) 二つ', '## 見出し', '> 引用', '>> 深い', '---', '***', '===', '```', '```lua', '~~~', '    code', '\tタブ',
  '| 表 |', '<b>', '<a id="r1"></a>', '<a id="r3"></a>', '![サムネイル](attachments/a.png)', '![](attachments/b.png)', '[題](https://a.jp)', '[目次](2026-12.md)', 'a', 'ab', 'abc', '　全角', '-', '- ', '# ジャーナル', '# 目次',
  '<time datetime="2026-12-24T08:00:01"></time>前からの行', '- <time datetime="2026-12-24T08:00:02"></time>箇条書き', '<time datetime="x"></time>壊れた', 'é', '🙂 顔', '\r', 'a\tb  ' }
local function body(n) local o = {} for _ = 1, n do o[#o + 1] = one(LINE) end return o end
local function document(name)
  local o = {}
  if r(4) > 1 then vim.list_extend(o, { '---', one({ 'created: 2026-01-01', 'tags: a', 'x: 1' }), '---' }) end
  if r(4) > 1 then o[#o + 1] = '# ' .. dates.title(name) .. one({ '', '', ' 足した題' }) end
  local p = dates.parent(name)
  if p and r(4) > 1 then o[#o + 1] = ('[%s](%s.md)'):format(dates.label(p), p) end
  if dates.kind(name) == 'day' then
    vim.list_extend(o, one({ {}, { '' } }))
    if r(3) > 1 then
      o[#o + 1] = doc.TOC
      for _ = 1, r(0, 5) do o[#o + 1] = doc.prefix(r(1, 4), one({ '', '', '  ', '    ' })) .. one({ '', '一つ目', '二つ目' }) end
      o[#o + 1] = ''
    end
    if r(6) > 1 then o[#o + 1] = doc.JOURNAL end
    local id = 0
    for _ = 1, r(0, 5) do
      vim.list_extend(o, body(r(0, 8)))
      if r(3) == 1 then id = id + r(1, 2) o[#o + 1] = ('<a id="%d"></a>'):format(id) end
    end
  else
    for _ = 1, r(0, 3) do
      local n = one({ '2026-12-23', '2026-12-w3', '2026-11', '2025', '2026-12-25' })
      vim.list_extend(o, { ('# [%s](%s.md)%s'):format(one({ dates.label(n), '古い' }), n, one({ '', ' 足した' })), one({ '', '- 結論', '  - 続き' }), '' })
    end
    vim.list_extend(o, body(r(0, 3)))
  end
  if #o == 0 then o = { '' } end
  return o
end
local function edit(l)
  local o = vim.deepcopy(l)
  for _ = 1, r(0, 4) do
    local at, k = r(1, #o + 1), r(4)
    if k == 1 and #o > 1 and o[at] then table.remove(o, at)
    elseif k == 2 and o[at] then o[at] = o[at] .. one({ 'x', 'ね', '。' })
    elseif k == 3 and #o > 2 then local t = table.remove(o, r(#o)) table.insert(o, r(#o + 1), t)
    else for _, x in ipairs(body(r(1, 3))) do table.insert(o, at, x) end end
  end
  return o
end
local function nz(v) return v or 0 end

for i = 0, 1500, 7 do
  local d = os.date('%Y-%m-%d', os.time({ year = 2024, month = 1, day = 1 + i, hour = 12 }))
  local up = {}
  for _, n in ipairs({ d, dates.parent(d), dates.parent(dates.parent(d)), d:sub(1, 4), 'index' }) do up[#up + 1] = { n, dates.kind(n), dates.parent(n) or '', dates.label(n), dates.title(n) } end
  case('dates', d, up)
end
for _ = 1, N do
  local day = r(3) > 1
  local name = one(day and DAY or UP)
  local l = document(name)
  case('head', l, { doc.head(l) })
  case('headed', l, { doc.headed(l), doc.heading_day(l), doc.anchors(l), doc.heading_toc(l) })
  case('ensure_head', { l, name }, (buf(l, function(b) doc.ensure_head(b, name, 'C') end)))
  case('clean', l, (buf(l, doc.clean)))
  case('topics', l, doc.topics(l))
  local sec = one({ '2026-12-24', '2026-12-23', '2026-12-w3', '2024' })
  local with = buf(l, function(b) doc.add_section(b, sec, dates.label(sec)) end)
  case('add_section', { l, sec }, with)
  local h, t
  buf(with, function(b) h, t = doc.section(b, sec) end)
  case('section', { with, sec }, { h, t })
  local size = one({ 1, 2, 3, 5, 30 })
  local m, ok = buf(l, function(b) return doc.ensure_marks(b, size) end)
  if dates.kind(name) == 'day' then
    case('ensure_marks', { l, size }, ok and m or {})
    if ok then
      m = buf(m, doc.ensure_toc)
      local d
      buf(m, function(b) d = doc.parse(b) end)
      local chunks = {}
      for i, x in ipairs(d.marks) do local a, z, k = doc.chunk(d, x.id) chunks[i] = { a, z, k - 1 } end
      case('parse', m, { nz(d.toc), nz(d.journal), vim.tbl_map(function(x) return { x.lnum, x.id, x.empty } end, d.items), vim.tbl_map(function(x) return { x.lnum, x.id } end, d.marks), chunks })
      local id, ind = r(1, 5), one({ '', '  ', '      ' })
      local at
      local new = buf(m, function(b) at = doc.add_item(b, id, ind) end)
      case('add_item', { m, id, ind }, { new, at })
      local row, a = r(1, #m), nil
      local secs = doc.sections(m)
      case('sections', m, vim.tbl_map(function(x) return { x.first, x.last, x.rule, x.done, x.id, doc.lead(m, x, 12) } end, secs))
      case('done', m, { (doc.done(m, false)), (doc.done(m, true)) })
      case('section_of', { m, row }, (doc.section_of(m, row) or 0) - 1)
      if #secs > 0 then
        local i, g = r(#secs), r(2) == 1
        local more = doc.add_entry(m, i, '題', g)
        case('add_entry', { m, i - 1, g }, more)
        case('entry', { more, i - 1 }, nz(doc.entry(more, i)))
        local again = doc.add_entry(more, r(#doc.sections(more)), '次', g)
        local cut = vim.deepcopy(again)
        for k, x in ipairs(cut) do if doc.item(x) then table.remove(cut, k) break end end
        case('revert', { cut, again }, doc.revert(cut, doc.shape(again)))
        case('seal', { again, m }, doc.seal(again, doc.shape(m)))
        local names = {}
        for k = 1, r(4) - 1 do names[k] = '名' .. k end
        case('set_names', { again, i - 1, names, g }, doc.set_names(again, i, names, g))
      end
      case('top_rule', m, doc.top_rule(m, '---'))
      new = buf(m, function(b) a = doc.anchor(b, row) end)
      case('anchor', { m, row }, { new, a })
    end
  end
  for _, id in ipairs({ '1', 'r1', '9' }) do case('target', { l, id }, nz(doc.target(l, id))) end
  -- 時刻
  local e = stamp.parse(l)
  case('split', l, vim.tbl_map(function(x) return { x.t, x.c or '' } end, e))
  case('join', l, stamp.join(e))
  case('latest', l, nz(stamp.latest(e)))
  local texts, gone = stamp.texts(e), {}
  local two = edit(texts)
  local e2 = stamp.update(e, two, '2027-01-01T00:00:00', gone)
  local e3 = stamp.update(e2, edit(two), '2028-01-01T00:00:00', gone)
  case('update', { l, two, stamp.texts(e3) }, { stamp.join(e2), stamp.join(e3) })
  -- 外で書かれた分
  local theirs = edit(texts)
  local ed = merge.edits(texts, two, theirs)
  local got = buf(two, function(b) for _, x in ipairs(ed or {}) do vim.api.nvim_buf_set_lines(b, x.first - 1, x.first - 1 + x.count, false, x.lines) end end)
  case('merge', { texts, two, theirs }, { ed ~= nil, got })
end
-- 改行
local WORD = { 'うーん', 'でも', 'ただの', 'ただ', 'だから', '傘を', '持って', '行く', 'かも', 'かもしれない', 'けど', '。', '、', '？', '今日は', '晴れてる', 'っていう話', 'だよね', '思って', 'たら', 'そういえば', 'りんごが', '安かった', 'でもいい', 'する', 'ので', 'なんか', 'abc ', '123', 'が', 'が', '🙂', '👨‍👩‍👧', 'カタカナ', '感じ', 'じゃあ', 'まあ', 'って', 'いう', '[', '](', ' ' }
for _ = 1, N * 2 do
  local t = {}
  for _ = 1, r(3, 60) do t[#t + 1] = WORD[r(#WORD - (r(8) == 1 and 0 or 3))] end
  local s = one({ '', '', '', '', '- ', '1. ', '> ', '  ', 'https://a.jp ' }) .. table.concat(t)
  if r(6) == 1 then s = s .. '\n\n' .. table.concat(t, '', 1, 3) end
  case('wrap', vim.split(s, '\n'), vim.split(wrap.wrap(s), '\n'))
end
for _ = 1, N do
  local l = { doc.TOC }
  for _ = 1, r(0, 5) do
    local id, ind, t = r(1, 3), one({ '', '  ' }), one(TOCS)
    l[#l + 1] = one({ doc.prefix(id, ind) .. t, ('%s- [%s](#%d)'):format(ind, t, id), '- ふつうの行' })
  end
  l[#l + 1] = doc.JOURNAL
  l[#l + 1] = '- [本文](#1)'
  case('to_disk', l, doc.to_disk(l))
  case('from_disk', l, doc.from_disk(l))
end

-- 名前をつけたファイル（本文の見出し・作った所へのリンク・名前の変更）
local NOTE = { '', '', '文', '- 項目', '---', '----', '# 目次', '# 本文', '# ジャーナル', '- [1](#1) 話', '# a b', '# 古い', '[2026-12-30(2)](2026-12-30.md#2)', '[古い](古い.md)', '- [別名](古い.md#3) [古い](古い.md#r1)', '](古い.mdx)', '<a id="1"></a>', '<a id="2"></a>' }
for _ = 1, N * 2 do
  local l = {}
  for _ = 1, r(1, 14) do l[#l + 1] = one(NOTE) end
  local new, first = doc.ensure_body(l)
  case('ensure_body', l, { new, first or 0 })
  local row, size = r(#l), one({ 1, 2, 3, 30 })
  if vim.list_contains(l, doc.JOURNAL) then case('block_at', { l, row, size }, doc.block_at(l, row, size) or 0) end
  local own = r(2) == 1
  local note = { '# n', '', one({ '[a](d.md)', '[a](d.md#1)', '[a](d.md#2)', '[a](e.md)', '文' }) }
  local f = {}
  for _ = 1, r(1, 10) do f[#f + 1] = one({ '文', '', '<a id="1"></a>', '<a id="2"></a>', '<a id="3"></a>', '[n](n.md)', '- [x](n.md#1)', '- [1](#1) [n](n.md)' }) end
  local at = r(#f)
  case('made_here', { f, 'd', at, 'n', note }, doc.made_here(f, 'd', at, 'n', note))
  case('renamed', { l, '古い', 'a & \\~ 新', own }, doc.renamed(l, '古い', 'a & \\~ 新', own))
end

out:close()
