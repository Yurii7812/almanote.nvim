-- ファイルの中身の形（目次・ジャーナル・見えない目印）
local dates = require('almanote.dates')
local M = {}
local api = vim.api

M.TOC = '# 目次'
M.JOURNAL = '# ジャーナル'

local ITEM = '^(%s*)%- %[(%d+)%]%(#%d+%) ?' -- 目次の行の、隠しておくリンクの部分
M.INDENT = '  ' -- 一段分の字下げ
M.DEPTH = 4 -- 何段まで

local function lines_of(buf) return api.nvim_buf_get_lines(buf, 0, -1, false) end
local function put(buf, first, last, new) api.nvim_buf_set_lines(buf, first - 1, last, false, new) end

--- 目次の行なら、番号、リンク部分の終わり、字下げ
function M.item(line)
  local _, e, ind, id = line:find(ITEM)
  if e then return tonumber(id), e, ind end
end

--- 箇条書きの行なら、文字が始まるまでの長さと、字下げ（目次の行は隠れたリンクも含む）
function M.bullet(line)
  local id, len, ind = M.item(line)
  if id then return len, ind end
  ind = line:match('^(%s*)%- ')
  if ind then return #ind + 2, ind end
end

function M.prefix(id, ind) return ('%s- [%d](#%d) '):format(ind or '', id, id) end

function M.mark_id(line) return tonumber(line:match('<a id="(%d+)"></a>')) end
--- 目印だけの行か（r の付くものは、上から貼ったリンクの飛び先）
function M.is_mark(line) return line:match('^<a id="r?%d+"></a>$') ~= nil end

--- ページのサムネイルの行か（すぐ下の行が、そのページへのリンク）
function M.is_thumb(line) return line:match('^%s*!%[サムネイル%]%([^)]+%)%s*$') ~= nil end

--- 目印 id（'3' や 'r3'）の指す行
function M.target(lines, id)
  for i, l in ipairs(lines) do
    if l:find('<a id="' .. id .. '"></a>', 1, true) then
      while lines[i + 1] and M.is_mark(lines[i]) do i = i + 1 end
      return i
    end
  end
end

--- lnum 行に飛び先の目印を付けて、その名前を返す（もうあればそれを使う）
function M.anchor(buf, lnum)
  local max, lines = 0, api.nvim_buf_get_lines(buf, 0, -1, false)
  local above = lnum - 1
  while above > 0 and M.is_mark(lines[above]) do
    local id = lines[above]:match('"(r%d+)"')
    if id then return id end
    above = above - 1
  end
  for _, l in ipairs(lines) do max = math.max(max, tonumber(l:match('<a id="r(%d+)"></a>')) or 0) end
  local id = 'r' .. (max + 1)
  api.nvim_buf_set_lines(buf, lnum - 1, lnum - 1, false, { ('<a id="%s"></a>'):format(id) })
  return id
end

--- { lines, toc = 目次の見出しの行, journal = ジャーナルの見出しの行, items = {{lnum,id,empty}}, marks = {{lnum,id}} }
function M.parse(buf)
  local d = { lines = lines_of(buf), items = {}, marks = {} }
  for i, l in ipairs(d.lines) do
    if l == M.JOURNAL then d.journal = i break end
    if l == M.TOC and not d.toc then d.toc = i end
  end
  for i = (d.toc or #d.lines) + 1, (d.journal or #d.lines + 1) - 1 do
    local id, len = M.item(d.lines[i])
    if id then d.items[#d.items + 1] = { lnum = i, id = id, empty = not d.lines[i]:sub(len + 1):match('%S') } end
  end
  for i = (d.journal or #d.lines) + 1, #d.lines do
    local id = M.mark_id(d.lines[i])
    if id then d.marks[#d.marks + 1] = { lnum = i, id = id } end
  end
  return d
end

--- ジャーナルの、区切り（---）で分けた話ごとの、最初の文の行
function M.topics(lines)
  local out, on, new = {}, false, true
  for i, l in ipairs(lines) do
    if l == M.JOURNAL then on = true
    elseif on and l:match('^%s*%-%-%-+%s*$') then new = true
    elseif on and new and l:match('%S') and not M.is_mark(l) then out[#out + 1], new = i, false end
  end
  return out
end

--- 区切り（---）で分けた話ごとの、最後の文の行（v で選んでいる時の ] の行き先）
function M.ends(lines)
  local out, on, last = {}, false, nil
  for i, l in ipairs(lines) do
    if l == M.JOURNAL then on = true
    elseif on and l:match('^%s*%-%-%-+%s*$') then out[#out + 1], last = last, nil
    elseif on and l:match('%S') and not M.is_mark(l) then last = i end
  end
  out[#out + 1] = last
  return out
end

--- 目印の区切り n 番目の、最初と最後の行（最後の空行は除く）
function M.chunk(d, id)
  for i, m in ipairs(d.marks) do
    if m.id == id then
      local first = M.is_mark(d.lines[m.lnum]) and m.lnum + 1 or m.lnum
      local last = d.marks[i + 1] and d.marks[i + 1].lnum - 1 or #d.lines
      while last > first and not d.lines[last]:match('%S') do last = last - 1 end
      return first, last, i
    end
  end
end

--- ジャーナルに、size 行ごとの目印を入れる。一度入れた目印は動かさず、最後の目印より後ろにだけ足す
--- upto があれば、その番号までしか付けない
function M.ensure_marks(buf, size, upto)
  local d = M.parse(buf)
  if not d.journal then
    local _, top = M.head(d.lines)
    put(buf, top + 1, top, top > 0 and { '', M.JOURNAL, '' } or { M.JOURNAL, '' })
    d = M.parse(buf)
  end
  local maxid, last_text = 0, 0
  for _, t in ipairs({ d.items, d.marks }) do
    for _, x in ipairs(t) do maxid = math.max(maxid, x.id) end
  end
  for i = #d.lines, d.journal + 1, -1 do
    if d.lines[i]:match('%S') and not M.is_mark(d.lines[i]) then last_text = i break end
  end
  if last_text == 0 then return false end
  local at = {}
  local pos
  if #d.marks > 0 then
    local l = d.marks[#d.marks].lnum
    pos = (M.is_mark(d.lines[l]) and l + 1 or l) + size
  else
    pos = d.journal + 1
    while not d.lines[pos]:match('%S') do pos = pos + 1 end
  end
  while pos <= last_text do
    -- 「---」のすぐ上に目印を置くと、md では見出しの印になってしまうので避ける
    -- サムネイルとその下のタイトルも、間で分けない
    while pos <= last_text and pos > d.journal + 1 and (d.lines[pos]:match('^%s*[-=]+%s*$') or M.is_thumb(d.lines[pos - 1])) do pos = pos + 1 end
    if pos > last_text then break end
    at[#at + 1] = pos
    pos = pos + size
  end
  for i = #at, 1, -1 do
    if maxid + i <= (upto or math.huge) then put(buf, at[i], at[i] - 1, { ('<a id="%d"></a>'):format(maxid + i) }) end
  end
  return true
end

--- row から始まる画面に目印を付けるなら、どの行の上か。空行は飛ばす。
--- 「---」のすぐ上と、サムネイルとタイトルの間には置けないので、少し上（無理なら下）にする
function M.place(lines, row, from)
  while lines[row] and not lines[row]:match('%S') do row = row + 1 end
  local function bad(r) return lines[r]:match('^%s*[-=]+%s*$') or M.is_thumb(lines[r - 1] or '') end
  if not lines[row] or not bad(row) then return lines[row] and row end
  local up = row
  while up > from and bad(up) do up = up - 1 end
  if up > from then return up end
  while lines[row] and bad(row) do row = row + 1 end
  return lines[row] and row
end

--- lnum 行の上に、次の番号の目印を付けて、その番号を返す
function M.add_mark(buf, lnum)
  local d, id = M.parse(buf), 0
  for _, t in ipairs({ d.items, d.marks }) do
    for _, x in ipairs(t) do id = math.max(id, x.id) end
  end
  put(buf, lnum, lnum - 1, { ('<a id="%d"></a>'):format(id + 1) })
  return id + 1
end

--- 目印 id の行を消す（まだどこからも指されていないものだけに使う）
function M.drop_mark(buf, id)
  for i, l in ipairs(lines_of(buf)) do
    if l == ('<a id="%d"></a>'):format(id) then return put(buf, i, i, {}) end
  end
end

--- 目次や本文から指されている、一番大きい番号。name はこの日の名前
function M.used(lines, name)
  local max = 0
  for _, l in ipairs(lines) do
    local id, len = M.item(l)
    if id and l:sub(len + 1):match('%S') then max = math.max(max, id) end
    for n, i in l:gmatch('%]%(([%d%-]*)%.md#(%d+)%)') do
      if n == name then max = math.max(max, tonumber(i)) end
    end
  end
  return max
end

--- 親へのリンクだけの行か
local function is_parent(line)
  local n = line:match('^%[.-%]%(([%w%-]+)%.md%)$')
  return n ~= nil and dates.kind(n) ~= nil
end

--- 日のファイルの中身に目印を付けたら、どの行からが何番のブロックになるか。
--- 返すのは { {lnum = 元の行, id} } と、目印を付けた後の中身
function M.blocks(lines, size, upto)
  if not vim.list_contains(lines, M.JOURNAL) then return {}, lines end
  local b = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(b, 0, -1, false, lines)
  M.ensure_marks(b, size, upto)
  local new, d = lines_of(b), M.parse(b)
  api.nvim_buf_delete(b, { force = true })
  local out, n, k = {}, 0, 1
  local at = {}
  for _, m in ipairs(d.marks) do at[m.lnum] = m.id end
  for i, l in ipairs(new) do
    if lines[k] == l then k = k + 1 end -- 足した目印の行は、元の中身には無い
    if at[i] then
      n = n + 1
      out[n] = { lnum = M.is_mark(l) and k or k - 1, id = at[i] }
    end
  end
  return out, new
end

--- 一番上の決まった行（YAML・名前・親へのリンク）の、YAML の終わりと、全体の終わりの行
function M.head(lines)
  local yaml = 0
  if lines[1] == '---' then
    for i = 2, math.min(#lines, 30) do
      if lines[i] == '---' then yaml = i break end
    end
  end
  local last = yaml
  local title = lines[last + 1] or ''
  if title:match('^# %d%d%d%d') or title:match('^# ' .. dates.INDEX .. '%f[^%w]') then last = last + 1 end
  if is_parent(lines[last + 1] or '') then last = last + 1 end
  return yaml, last
end

local function head_lines(name, title)
  local p = dates.parent(name)
  return { title or '# ' .. dates.title(name), p and ('[%s](%s.md)'):format(dates.label(p), p) }
end

--- 新しい日のファイルの中身
function M.new_day(name)
  return vim.list_extend({ '---', 'created: ' .. dates.now(), '---' }, vim.list_extend(head_lines(name), { '', M.JOURNAL, '' }))
end

--- いつ作られたか。新しければ今。前からある日はその日付、ほかは分かる中で一番古い日付
function M.created(path, name)
  local st = vim.uv.fs_stat(path)
  if not st then return dates.now() end
  if dates.kind(name) == 'day' then return name end
  local t = st.mtime.sec
  if st.birthtime and st.birthtime.sec > 0 then t = math.min(t, st.birthtime.sec) end
  return os.date('%Y-%m-%d', t)
end

--- 一番上の決まった行を揃える。YAML に自分で足したものや、名前の後ろに書き足したものは残す
function M.ensure_head(buf, name, created)
  local lines = lines_of(buf)
  local yaml, last = M.head(lines)
  local new = vim.list_slice(lines, 1, yaml)
  if yaml == 0 then
    new = { '---', 'created: ' .. created, '---' }
  else
    local has = false
    for i = 2, yaml - 1 do has = has or lines[i]:match('^created:') ~= nil end
    if not has then table.insert(new, 2, 'created: ' .. created) end
  end
  local title, old = '# ' .. dates.title(name), lines[yaml + 1] or ''
  vim.list_extend(new, head_lines(name, old:sub(1, #title) == title and old or nil))
  if vim.deep_equal(new, vim.list_slice(lines, 1, last)) then return end
  if last == 0 and (lines[1] or ''):match('%S') then new[#new + 1] = '' end
  put(buf, 1, last, new)
end

--- 目次の見出しが無ければ作る
function M.ensure_toc(buf)
  local d = M.parse(buf)
  if not d.toc then put(buf, d.journal, d.journal - 1, { M.TOC, '' }) end
end

--- 目次の id の所に空の行を足して、その行番号を返す（番号の順に並ぶ）。
--- ind は字下げ。すぐ上の行より一段深い所までにする
function M.add_item(buf, id, ind)
  local d = M.parse(buf)
  local after = d.toc
  for _, it in ipairs(d.items) do
    if it.id <= id then after = it.lnum end
  end
  local _, _, above = M.item(d.lines[after] or '')
  ind = (ind or ''):sub(1, above and #above + #M.INDENT or 0)
  put(buf, after + 1, after, { M.prefix(id, ind) })
  return after + 1
end

--- 書かなかった行を片付ける。目次が空なら見出しごと消す
function M.clean(buf)
  local d = M.parse(buf)
  if d.journal then
    for i = #d.items, 1, -1 do
      if d.items[i].empty then put(buf, d.items[i].lnum, d.items[i].lnum, {}) end
    end
    d = M.parse(buf)
    if d.toc then
      local any = false
      for i = d.toc + 1, d.journal - 1 do any = any or d.lines[i]:match('%S') end
      if not any then put(buf, d.toc, d.journal - 1, {}) end
    end
  else
    for i = #d.lines, 1, -1 do
      if d.lines[i]:match('^%s*%-%s*$') then put(buf, i, i, {}) end
    end
  end
end

--- 上のファイルに、下のファイルへのリンクの見出しを足す（もうあれば、日付の書き方だけ合わせる。名前の順に並べる）
function M.add_section(buf, name, label)
  local lines = lines_of(buf)
  local before
  for i, l in ipairs(lines) do
    local t = l:match('^# %[.-%]%(([^)]+)%.md%)')
    if t == name then
      local new = ('# [%s](%s.md)'):format(label, name)
      local rest = l:match('^# %[.-%]%([^)]+%.md%)(.*)$')
      if l ~= new .. rest then put(buf, i, i, { new .. rest }) end
      return
    end
    if t and t > name and not before then before = i end
  end
  local head = ('# [%s](%s.md)'):format(label, name)
  if before then
    put(buf, before, before - 1, { head, '' })
  else
    while #lines > 0 and not lines[#lines]:match('%S') do lines[#lines] = nil end
    if #lines > 0 then lines[#lines + 1] = '' end
    lines[#lines + 1] = head
    put(buf, 1, -1 + 1 + api.nvim_buf_line_count(buf), lines)
  end
end

--- 見出しの行と、その中で最後に書いてある行
function M.section(buf, name)
  local lines, head, last = lines_of(buf), nil, nil
  for i, l in ipairs(lines) do
    if head and l:match('^# ') then break end
    if l:match('^# %[.-%]%(([^)]+)%.md%)') == name then head, last = i, i end
    if head and l:match('%S') then last = i end
  end
  return head, last
end

return M
