-- ファイルの中身の形（目次・ジャーナル・見えない目印）
local dates = require('almanote.dates')
local M = {}
local api = vim.api

M.TOC = '# 目次'
M.JOURNAL = '# ジャーナル'
M.BODY = '# 本文' -- 名前をつけたファイルで、目次の下の本文の見出し（日の「# ジャーナル」と同じ働き）
function M.is_body(l) return l == M.JOURNAL or l == M.BODY end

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
  -- 目印の行は画面では空行に見える。すぐ上が空行なら、そこに入れて空行を2つにしない
  local blank = lines[lnum - 1] == '' and (lines[lnum - 2] or ''):match('%S') and not M.is_mark(lines[lnum - 2])
  api.nvim_buf_set_lines(buf, blank and lnum - 2 or lnum - 1, lnum - 1, false, { ('<a id="%s"></a>'):format(id) })
  return id
end

---------------------------------------------------------------------------
-- 目次の行は、ファイルでは文そのものがリンク「- [文](#1)」。開いている間の中身は「- [1](#1) 文」で持つ
---------------------------------------------------------------------------
--- リンクの表示名にできる形の文（リンクの印を外す）
function M.title(s) return vim.trim((s:gsub('!?%[([^%]]*)%]%([^)]*%)', '%1'):gsub('[%[%]]', ''))) end

--- そのままリンクの表示名にできる文か。できないもの（中にリンクがある・前後が空白）は、前の形のまま書く
local function linkable(t)
  if t == '' or t:match('^%s') or t:match('%s$') or t:match('\\$') or t:find('](', 1, true) then return false end
  local depth = 0
  for c in t:gmatch('[%[%]]') do
    depth = depth + (c == '[' and 1 or -1)
    if depth < 0 then return false end
  end
  return depth == 0
end

--- 目次の中の行だけを f で直す
local function toc_map(lines, f)
  local out, on = {}, false
  for i, l in ipairs(lines) do
    if M.is_body(l) then on = false end
    out[i] = on and f(l) or l
    if l == M.TOC then on = true end
  end
  return out
end

--- 「##」の見出しへの目次の行。f(頭, リンク先, 今の見出しの slug) で直す
local function heading_links(lines, plain, f)
  local clean = {}
  for i, l in ipairs(plain) do clean[i] = l:gsub('<time datetime="[^"]*"></time>', '') end
  local all, by, seen, n = M.anchors(clean), {}, {}, 0
  for _, a in ipairs(all) do
    by[a.title] = by[a.title] or {}
    table.insert(by[a.title], a.slug)
  end
  return toc_map(lines, function(l)
    local head, t, url = l:match('^(%s*%- %[(.*)%]%(#)([^)]*)%)$')
    if not head or url:match('^%d+$') then return l end
    n, seen[t] = n + 1, (seen[t] or 0) + 1
    return f(head, url, by[t] and by[t][seen[t]], all[n] and all[n].slug) or l
  end)
end

--- 画面の中の形の行 row を、リンク先を付けた形にする
function M.with_url(lines, row)
  return heading_links(lines, lines, function(head, url, slug, at)
    if url == '' and (slug or at) then return head .. (slug or at) .. ')' end
  end)[row]
end

function M.to_disk(lines, plain)
  lines = heading_links(lines, plain or lines, function(head, url, slug, at)
    if url == '' and (slug or at) then return head .. (slug or at) .. ')' end
  end)
  return toc_map(lines, function(l)
    local id, len, ind = M.item(l)
    if not id then return l end
    local t = l:sub(len + 1)
    if not linkable(t) or t == tostring(id) then return l end
    return ('%s- [%s](#%d)'):format(ind, t, id)
  end)
end

function M.from_disk(lines)
  lines = heading_links(lines, lines, function(head, url, slug)
    if url == slug then return head .. ')' end
  end)
  return toc_map(lines, function(l)
    local n, m = l:match('^%s*%- %[(%d+)%]%(#(%d+)%)')
    if n and n == m then return l end -- 前の形
    local ind, t, id = l:match('^(%s*)%- %[(.*)%]%(#(%d+)%)$')
    if ind and linkable(t) then return M.prefix(tonumber(id), ind) .. t end
    return l
  end)
end

--- { lines, toc = 目次の見出しの行, journal = ジャーナルの見出しの行, items = {{lnum,id,empty}}, marks = {{lnum,id}} }
function M.parse(buf) return M.parse_lines(lines_of(buf)) end
function M.parse_lines(lines)
  local d = { lines = lines, items = {}, marks = {} }
  for i, l in ipairs(d.lines) do
    if M.is_body(l) then d.journal = i break end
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
  local headed = M.headed(lines)
  for i, l in ipairs(lines) do
    if M.is_body(l) then on = true
    elseif on and (l:match('^%s*%-%-%-+%s*$') or headed and M.is_head(l)) then new = true
    elseif on and new and l:match('%S') and not M.is_mark(l) then out[#out + 1], new = i, false end
  end
  return out
end

--- 区切り（---）で分けた話ごとの、最後の文の行（} の行き先）
function M.ends(lines)
  local out, on, last = {}, false, nil
  local headed = M.headed(lines)
  for i, l in ipairs(lines) do
    if M.is_body(l) then on = true
    elseif on and (l:match('^%s*%-%-%-+%s*$') or headed and M.is_head(l)) then out[#out + 1], last = last, nil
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
    -- 一番上の区切りは飛ばして、最初の文の上に
    while pos <= last_text and (not d.lines[pos]:match('%S') or M.is_rule(d.lines[pos])) do pos = pos + 1 end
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

--- 名前をつけたファイルに「# 目次」と「# 本文」が無ければ、名前と、作った所へのリンクの下に作る。
--- 返すのは新しい行と、下へずれた最初の行（元の番号。何も変えなければ nil）
function M.ensure_body(lines)
  local d = M.parse_lines(lines)
  if d.journal then return lines end
  local function blank(i) return lines[i] and not lines[i]:match('%S') end
  if d.toc then
    local at = d.toc + 1
    while blank(at) or (lines[at] and M.item(lines[at])) do at = at + 1 end
    local new = vim.list_slice(lines, 1, at - 1)
    if new[#new]:match('%S') then new[#new + 1] = '' end
    vim.list_extend(new, { M.BODY, '' })
    return vim.list_extend(new, lines, at), at
  end
  local head = (lines[1] or ''):match('^# ') and 1 or 0
  local at = head + 1
  while blank(at) do at = at + 1 end
  if head == 1 and (lines[at] or ''):match('^%[[^%]]*%]%([^)]*%.md[#r%d]*%)$') then
    head, at = at, at + 1
    while blank(at) do at = at + 1 end
  end
  local new = vim.list_slice(lines, 1, head)
  if head > 0 then new[#new + 1] = '' end
  vim.list_extend(new, { M.TOC, '', M.BODY, '' })
  return vim.list_extend(new, lines, at), at
end

--- 日のファイルで、row 行のあるブロックの番号（目印がまだ無ければ、付けた時の番号）。本文より上なら nil
function M.block_at(lines, row, size)
  local d = M.parse_lines(lines)
  if not d.journal or row < d.journal then return end
  local hit
  for _, b in ipairs((M.blocks(lines, size))) do
    if not hit or b.lnum <= row then hit = b.id end
  end
  return hit
end

--- ファイル name の名前（「# 名前」）を変えた時に、表示名が前の名前のままのリンクを直す。own なら「# 名前」も
function M.retitled(lines, name, old, new, own)
  local function sub(l, a, b) return table.concat(vim.split(l, a, { plain = true }), b) end
  local out, head = {}, not own
  for i, l in ipairs(lines) do
    for _, tail in ipairs({ ')', '#' }) do
      l = sub(l, '[' .. old .. '](' .. name .. '.md' .. tail, '[' .. new .. '](' .. name .. '.md' .. tail)
    end
    if not head and l == '# ' .. old then l, head = '# ' .. new, true end
    out[i] = l
  end
  return out
end

--- gn で作る、まだ名前をつけていないファイルの名前か（作った日時のまま）
function M.untitled(name)
  local stamp = '^%d%d%d%d%d%d%d%d%d%d%d%d%d%d'
  return name:match(stamp .. '$') ~= nil or name:match(stamp .. '%-%d+$') ~= nil
    or name:match('^無題%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d$') ~= nil or name:match('^無題%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-%d+$') ~= nil
end

--- gn で作ったファイルの名前（「# 名前」）。ほかのファイルは、そのままファイル名
function M.note_title(name, lines)
  if dates.kind(name) ~= 'note' then return name end
  for _, l in ipairs(lines or {}) do
    local t = l:match('^# (.+)$')
    if t then return t end
  end
  return name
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
  local keep = old:sub(1, #title) == title and old or nil
  if not keep and dates.kind(name) == 'week' then -- 週の数え方が変わっても、後ろに書き足した言葉は残す
    local rest = old:match('^# %d%d%d%d年%d+月 第.-週（.-）(.*)$')
    keep = rest and title .. rest
  end
  vim.list_extend(new, head_lines(name, keep))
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

---------------------------------------------------------------------------
-- 話ごとの目次（ga / gA）。目次に入れた話は、上の区切りが「----」になる。まだなら「---」
-- 1つの話に名前をいくつも付けられる。線の本数で数を表す（---- は1つ、----- は2つ）
-- ここは行の並びを受け取って、新しい並びを返す。Vim 版（doc.vim）と同じ結果になる
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- 日のファイルの「##」の形: 見出しが区切りと名前を兼ね、目次は見出しを写して作る。
-- 続けて並んだ見出しは、同じ話の名前。名前の無い「##」は、区切りだけ
---------------------------------------------------------------------------
function M.is_head(l) return l ~= nil and (l:match('^##+%s*$') or l:match('^##+[ \t]')) ~= nil end
function M.head_name(l) return vim.trim((l:gsub('^##+', ''))) end

local function day_journal(lines) -- 日のファイルなら、ジャーナルの見出しの行
  local day = false
  for i, l in ipairs(lines) do
    if l:match('^# %d%d%d%d%-%d%d%-%d%d') then day = true end
    if l == M.JOURNAL then return day and i or nil end
  end
end

--- 「##」を使っている日
function M.headed(lines)
  local at = day_journal(lines)
  if not at then return false end
  for i = at + 1, #lines do if M.is_head(lines[i]) then return true end end
  return false
end

--- これから「##」で区切る日（もう使っているか、まだ何の区切りも無い）
function M.heading_day(lines)
  local at = day_journal(lines)
  if not at then return false end
  local rule = false
  for i = at + 1, #lines do
    if M.is_head(lines[i]) then return true end
    if lines[i]:match('^[ \t]*%-%-%-+[ \t]*$') then rule = true end
  end
  return not rule
end

local function slug(t)
  local s = vim.fn.tolower(t):gsub('[!-,%./:-@%[-%^`{-~]', '')
  for _, c in ipairs({ '。', '、', '！', '？', '「', '」', '『', '』', '（', '）', '・', '…', '：', '；', '，', '．' }) do s = s:gsub(c, '') end
  s = s:gsub('[ \t]', '-')
  return s:match('^%d*$') and s .. '-h' or s -- 数字だけは、ブロックの番号と紛れる
end

--- ジャーナルの、名前のある見出し { row, depth（0 が一番上）, title, slug }
function M.anchors(lines)
  local out, seen, at = {}, {}, day_journal(lines)
  for i = (at or #lines) + 1, #lines do
    if M.is_head(lines[i]) and M.head_name(lines[i]) ~= '' then
      local title = M.title(M.head_name(lines[i]))
      local s = slug(title)
      local n = seen[s]
      seen[s] = (n or 0) + 1
      out[#out + 1] = { row = i, depth = math.min(#lines[i]:match('^#+') - 2, M.DEPTH - 1), title = title, slug = n and (s .. '-' .. n) or s }
    end
  end
  return out
end

--- 目次の見出しへのリンクを、今の見出しに合わせる。番号の目次の行は、そのまま残す。
--- 「---」と番号の目次がある前の形の日は、触らない
function M.heading_toc(lines)
  if not M.headed(lines) then return lines end
  local d = M.parse_lines(lines)
  if #d.items > 0 then
    for i = d.journal + 1, #lines do if lines[i]:match('^[ \t]*%-%-%-+[ \t]*$') then return lines end end
  end
  local items = {}
  for _, a in ipairs(M.anchors(lines)) do
    if a.title ~= '' then items[#items + 1] = ('%s- [%s](#)'):format(M.INDENT:rep(a.depth), a.title) end
  end
  local toc, out, kept = d.toc, {}, {}
  if not toc and #items == 0 then return lines end
  for i = (toc or d.journal) + 1, d.journal - 1 do
    local l = lines[i]
    if l:match('%S') and (M.item(l) or not l:match('^%s*%- %[.*%]%(#[^)]*%)%s*$')) then kept[#kept + 1] = l end
  end
  for i = 1, toc or d.journal - 1 do out[#out + 1] = lines[i] end
  if not toc then out[#out + 1] = M.TOC end
  out[#out + 1] = ''
  for _, group in ipairs({ items, kept }) do
    if #group > 0 then
      vim.list_extend(out, group)
      out[#out + 1] = ''
    end
  end
  for i = d.journal, #lines do out[#out + 1] = lines[i] end
  return vim.deep_equal(out, lines) and lines or out
end

function M.is_rule(l) return l ~= nil and l:match('^[ \t]*%-%-%-+[ \t]*$') ~= nil end
local function text(l) return l:match('[^ \t\r]') ~= nil end

--- 区切りで分けた話 { first, last = 最初と最後の文の行, rule = 上の区切りの行（無ければ 0）, done = 「----」か, id = 始まりのあるブロック（無ければ 0） }
function M.sections(lines)
  local d, out = M.parse_lines(lines), {}
  if not d.journal then return out end
  local rule, cur, m = 0, nil, 0
  local headed, names, heads = M.headed(lines), 0, false
  for i = d.journal + 1, #lines do
    while d.marks[m + 1] and d.marks[m + 1].lnum <= i do m = m + 1 end
    if headed and M.is_head(lines[i]) then
      if not heads then rule, cur, names, heads = i, nil, 0, true end
      if M.head_name(lines[i]) ~= '' then names = names + 1 end
    elseif M.is_rule(lines[i]) then rule, cur, names, heads = i, nil, 0, false
    elseif text(lines[i]) and not M.is_mark(lines[i]) then
      heads = false
      if not cur then
        local n = 0
        if rule > 0 then n = M.is_head(lines[rule]) and names or math.max(0, #lines[rule]:match('%-+') - 3) end
        cur = { first = i, rule = rule, done = n > 0, n = n, id = m > 0 and d.marks[m].id or 0 }
        out[#out + 1] = cur
      end
      cur.last = i
    end
  end
  return out
end

--- 目次の、一番上の段の行。id → { { lnum, text } }
local function tops(lines)
  local out = {}
  for _, it in ipairs(M.parse_lines(lines).items) do
    local _, len, ind = M.item(lines[it.lnum])
    if not it.empty and ind == '' then
      out[it.id] = out[it.id] or {}
      table.insert(out[it.id], { lnum = it.lnum, text = lines[it.lnum]:sub(len + 1) })
    end
  end
  return out
end

--- id → 「----」の付いた話の番号（名前の数だけ繰り返す）
local function greens(secs)
  local out = {}
  for i, s in ipairs(secs) do
    if s.done then
      out[s.id] = out[s.id] or {}
      for _ = 1, s.n do table.insert(out[s.id], i) end
    end
  end
  return out
end

--- 話ごとに、もう目次に入っているか。「----」の無いブロックに目次だけある時（前の版・画面版で書いた分）は、そのブロックの話は全部入っているとみなす。
--- growing（今日）なら、最後のブロックはまだ伸びるので、みなさない
function M.done(lines, growing)
  local secs, d = M.sections(lines), M.parse_lines(lines)
  local t, g, last = tops(lines), greens(secs), d.marks[#d.marks]
  return vim.tbl_map(function(s)
    if s.done then return true end
    local n, k = #(t[s.id] or {}), #(g[s.id] or {})
    return n > k and (s.rule == 0 or k == 0) and not (growing and last ~= nil and last.id == s.id)
  end, secs), secs
end

--- lnum 行のある話の番号。区切りの上にいれば、その下の話
function M.section_of(lines, lnum)
  for i, s in ipairs(M.sections(lines)) do
    local from = s.rule > 0 and s.rule or 0
    local to = #lines
    local headed = M.headed(lines)
    for k = s.last + 1, #lines do if M.is_rule(lines[k]) or headed and M.is_head(lines[k]) then to = k - 1 break end end
    if lnum >= from and lnum <= to then return i end
  end
end

--- 話の初めの n 文字。行の頭の記号・リンクの先・画像は除く
function M.lead(lines, s, n)
  local out = ''
  for i = s.first, s.last do
    local l = lines[i]:gsub('<a id="r?%d+"></a>', '')
    if not l:match('^[ \t]*!%[[^%]]*%]%([^)]+%)[ \t]*$') then
      l = l:gsub('^[ \t]+', '')
      for _, p in ipairs({ '^[-*+][ \t]+', '^%d+[.)][ \t]+', '^#+[ \t]+', '^>[> \t]*' }) do l = l:gsub(p, '') end
      -- 文の始まる前の、リンクと画像だけの行は飛ばす
      if out == '' and not l:gsub('!?%[[^%]]*%]%([^)]*%)', ''):match('[^ \t\r]') then l = '' end
      l = l:gsub('%[([^%]]*)%]%([^)]*%)', '%1'):gsub('%*%*', ''):gsub('`', ''):gsub('[ \t\r]+$', '')
      if l ~= '' then
        out = out .. (out:match('[!-~]$') and l:match('^[!-~]') and ' ' or '') .. l
        if vim.fn.strchars(out) >= n then break end
      end
    end
  end
  return (vim.fn.strcharpart(out, 0, n):gsub('[ \t]+$', ''))
end

--- ジャーナルの一番上に、区切りを足す
function M.top_rule(lines, rule)
  local out, at = vim.deepcopy(lines), nil
  for i, l in ipairs(out) do if M.is_body(l) then at = i + 1 break end end
  if not at then return out end
  local gap = at
  while out[at] and not text(out[at]) do at = at + 1 end
  if not out[at] then at = math.min(at, gap + 1) end -- まだ何も無ければ、書く行は下に残す
  table.insert(out, at, '')
  table.insert(out, at, rule)
  if at == gap then table.insert(out, at, '') end
  return out
end

--- 話 i の上の区切りを、入れた（on）・まだ、の形にする
function M.set_rule(lines, i, on)
  local s = M.sections(lines)[i]
  if s.rule == 0 then return on and M.top_rule(lines, '----') or lines end
  if M.is_head(lines[s.rule]) then return lines end -- 「##」の日は、見出しがそのまま区切り
  local out = vim.deepcopy(lines)
  if on and s.done then return lines end -- 名前の数は変えない
  out[s.rule] = on and '----' or '---'
  return out
end

--- 話 i の上の区切りを、名前 n 個の形にする
local function set_count(lines, i, n)
  local s = M.sections(lines)[i]
  local rule = n > 0 and ('-'):rep(3 + n) or '---'
  if s.rule == 0 then return n > 0 and M.top_rule(lines, rule) or lines end
  if M.is_head(lines[s.rule]) then return lines end
  local out = vim.deepcopy(lines)
  out[s.rule] = rule
  return out
end

--- 話 i の、目次の行の並び。どれか決められなければ空
function M.entries(lines, i)
  local secs = M.sections(lines)
  local id = secs[i].id
  local t, g, out = tops(lines)[id] or {}, greens(secs)[id] or {}, {}
  if #t ~= #g then return out end
  for k, x in ipairs(g) do if x == i then out[#out + 1] = t[k].lnum end end
  return out
end

--- 話 i の、最初の目次の行。無ければ nil
function M.entry(lines, i) return M.entries(lines, i)[1] end

--- 話 i を title で目次に入れて、区切りを「----」にする。ブロックの目印は、もう付いていること
function M.section_top(lines, row)
  local top
  for _, s in ipairs(M.sections(lines)) do
    if s.first > row and top then break end
    top = s.first
    if s.last >= row then break end
  end
  return top
end

--- 目次の id へのリンクの着き先（その目次の話の一番上の行）。lnum は目次の行そのものから開く時。
--- ほかからは表示名が同じ目次、無ければ（ブロックの番号の形でない表示名なら）その id の最初の目次。分からなければ nil
function M.toc_place(lines, id, label, lnum)
  local d, item = M.parse_lines(lines), nil
  for _, it in ipairs(d.items) do
    local _, len = M.item(lines[it.lnum])
    if it.id == id and (it.lnum == lnum or M.title(lines[it.lnum]:sub(len + 1)) == label) then item = it break end
  end
  if not item and not (label or ''):match('^%d+%-%d+%-%d+%(%d+%)$') then
    for _, it in ipairs(d.items) do if it.id == id then item = it break end end
  end
  if not item then return end
  local secs = M.sections(lines)
  for i = 1, #secs do if vim.tbl_contains(M.entries(lines, i), item.lnum) then return secs[i].first end end
end

function M.add_entry(lines, i, title, growing)
  local id = M.sections(lines)[i].id
  local was = M.done(lines, growing)
  for k, s in ipairs(M.sections(lines)) do -- 入っているとみなしていた話は、はっきり「----」にしておく
    if k ~= i and s.id == id and was[k] and not s.done and s.rule > 0 then lines = M.set_rule(lines, k, true) end
  end
  lines = vim.deepcopy(lines)
  local d = M.parse_lines(lines)
  if not d.toc then
    table.insert(lines, d.journal, '')
    table.insert(lines, d.journal, M.TOC)
    d = M.parse_lines(lines)
  end
  local at = d.toc
  for _, it in ipairs(d.items) do if it.id <= id then at = it.lnum end end
  local t, g, before = tops(lines)[id] or {}, greens(M.sections(lines))[id] or {}, 0
  for _, x in ipairs(g) do if x < i then before = before + 1 end end
  if #t == #g and t[before + 1] then at = t[before + 1].lnum - 1 end
  table.insert(lines, at + 1, M.prefix(id) .. title)
  return M.set_rule(lines, i, true)
end

--- 話 i の名前を names にする。前の行は順に書き換え（下の段はそのまま）、足りなければ後ろに足し、余れば消す。
--- ブロックの目印は、もう付いていること
function M.set_names(lines, i, names, growing)
  local at = M.entries(lines, i)
  if #at == 0 then
    if #names == 0 then return lines end
    lines = M.add_entry(lines, i, names[1], growing)
    at = M.entries(lines, i)
    if #at == 0 then return lines end
  end
  local id = M.sections(lines)[i].id
  lines = vim.deepcopy(lines)
  for k = 1, math.min(#at, #names) do
    local _, len = M.item(lines[at[k]])
    lines[at[k]] = lines[at[k]]:sub(1, len) .. names[k]
  end
  for k = #at, #names + 1, -1 do table.remove(lines, at[k]) end
  if #names > #at then
    local after = at[#at]
    while lines[after + 1] do -- 下の段の行の後ろに足す
      local _, len, ind = M.item(lines[after + 1])
      if not len or ind == '' then break end
      after = after + 1
    end
    for k = #at + 1, #names do
      after = after + 1
      table.insert(lines, after, M.prefix(id) .. names[k])
    end
  end
  return set_count(lines, i, #names)
end

--- ブロックごとの、目次の行と、「----」の話の数
function M.shape(lines)
  local out = {}
  for id, t in pairs(tops(lines)) do out[id] = { items = vim.tbl_map(function(x) return x.text end, t), done = 0 } end
  for id, g in pairs(greens(M.sections(lines))) do
    out[id] = out[id] or { items = {} }
    out[id].done = #g
  end
  return out
end

--- 目次の行が消えていたら、その話の区切りを「---」に戻す。was は、前の M.shape
function M.revert(lines, was)
  local now, g, off = M.shape(lines), greens(M.sections(lines)), {}
  for id, o in pairs(was) do
    local items = now[id] and now[id].items or {}
    local done = g[id] or {}
    if #items < #o.items and #done == o.done then
      if #items == 0 then vim.list_extend(off, done)
      elseif #o.items == #done then
        local k = 1
        for j, t in ipairs(o.items) do
          if items[k] == t then k = k + 1 else off[#off + 1] = done[j] end
        end
      end
    end
  end
  for _, i in ipairs(off) do lines = set_count(lines, i, M.sections(lines)[i].n - 1) end -- 消した行の数だけ、線を減らす
  return lines
end

--- 書く画面で目次の増えたブロックの話を、全部「----」にする。had は、開いた時の M.shape
function M.seal(lines, had)
  for id, x in pairs(M.shape(lines)) do
    if #x.items > (had[id] and #had[id].items or 0) then
      for i, s in ipairs(M.sections(lines)) do if s.id == id and s.rule > 0 then lines = M.set_rule(lines, i, true) end end
    end
  end
  return lines
end

--- gi の一覧の行 { text, name = 飛び先のファイル, lnum = その行, title = 目次の文 }。
--- 日は目次の名前、週・月・年は書いたまとめ。古い順で、週は日の後、月は週の後、年は月の後。files = { { name, lines } }
function M.calendar(files)
  local function key(n) -- 並べる順。まとめは、下の物の後ろ
    local kind = dates.kind(n)
    if kind == 'day' then return n end
    if kind == 'week' then return dates.last_day(n) .. '~1' end
    if kind == 'month' then return n .. '-99~2' end
    return n .. '-99-99~3'
  end
  local list = {}
  for _, f in ipairs(files) do
    local kind = dates.kind(f.name)
    if kind == 'day' or kind == 'week' or kind == 'month' or kind == 'year' then list[#list + 1] = f end
  end
  table.sort(list, function(a, b) return key(a.name) < key(b.name) end)
  local out = {}
  for _, f in ipairs(list) do
    local kind, body = dates.kind(f.name), {}
    if kind == 'day' then
      for _, a in ipairs(M.headed(f.lines) and M.anchors(f.lines) or {}) do
        body[#body + 1] = { text = M.INDENT:rep(a.depth) .. '- ' .. a.title, name = f.name, lnum = a.row, title = a.title }
      end
      for _, it in ipairs(M.parse_lines(f.lines).items) do
        local ind, rest = f.lines[it.lnum]:match('^([ \t]*)[-*+] (.*)$')
        if rest and not it.empty then
          local title = rest:match('^%[%d+%]%(#%d+%)[ \t]*(.*)$') or rest:match('^%[(.*)%]%(#%d+%)$') or rest
          body[#body + 1] = { text = ind .. '- ' .. title, name = f.name, lnum = it.lnum, title = title }
        end
      end
    else
      -- 頭（YAML・名前・親へのリンク）の後。下のファイルの見出しは、何か書いてある時だけ出す
      local i, head = 1, nil
      if f.lines[1] == '---' then
        i = 2
        while f.lines[i] and f.lines[i] ~= '---' do i = i + 1 end
        i = i + 1
      end
      if (f.lines[i] or ''):match('^# ') and not f.lines[i]:match('^# %[') then i = i + 1 end
      if (f.lines[i] or ''):match('^%[.*%]%([^)]*%.md%)$') then i = i + 1 end
      for k = i, #f.lines do
        local l = f.lines[k]
        local label = l:match('^# %[(.-)%]%([^)]*%.md%)')
        if label then head = { text = '### ' .. label, name = f.name, lnum = k }
        elseif l:match('[^ \t]') and l ~= '---' then
          if head then body[#body + 1] = head head = nil end
          body[#body + 1] = { text = l, name = f.name, lnum = k }
        end
      end
    end
    if #body > 0 then
      local title = kind == 'day' and dates.title(f.name) or dates.title(f.name) .. ' のまとめ'
      if #out > 0 then out[#out + 1] = { text = '', name = f.name, lnum = 1 } end
      out[#out + 1] = { text = '## ' .. title, name = f.name, lnum = 1 }
      vim.list_extend(out, body)
    end
  end
  return out
end

--- 一覧の中で、name のある行。無ければ、その日までの最後の行
function M.calendar_at(rows, name)
  for i, r in ipairs(rows) do if r.name == name then return i end end
  local at = math.max(1, #rows)
  if dates.kind(name) == 'day' then
    at = 1
    for i, r in ipairs(rows) do if dates.kind(r.name) == 'day' and r.name <= name then at = i end end
  end
  return at
end

--- まだ何も書いていないジャーナルか
function M.blank(lines) return #M.sections(lines) == 0 end

return M
