-- 探す画面（gs・gr）。fzf のように、打つそばから一覧が絞られ、右に中身が出る
local dates = require('almanote.dates')
local doc = require('almanote.doc')
local tree = require('almanote.tree')
local media = require('almanote.media')

local T = require('almanote.lang').t
local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace('almanote.pick')
local ns_at = api.nvim_create_namespace('almanote.pick.at')
local MAX = 500 -- 一覧に出す数

M.on_leave = function() end -- 入力を終えた時（日本語入力を切る）

--- 見えない目印とリンクの飛び先を除いた、読める文字
function M.plain(l)
  if doc.is_thumb(l) then return '' end
  l = l:gsub('<a id="r?%d+"></a>', '')
  local _, len, ind = doc.item(l)
  if len then l = ind .. '- ' .. l:sub(len + 1) end
  l = l:gsub('!%[[^%]]*%]%(([^)]*)%)', '%1'):gsub('%[([^%]]*)%]%([^)]*%)', '%1')
  return l
end

--- 空白で区切った言葉（小文字）
function M.words(q) return vim.split(vim.trim((q:gsub('　', ' '))):lower(), '%s+', { trimempty = true }) end

local function count(low, words)
  local n = 0
  for _, w in ipairs(words) do if low:find(w, 1, true) then n = n + 1 end end
  return n
end

--- 名前と中身を、新しい順に
local function files(dir)
  local out = {}
  for f in vim.fs.dir(dir) do
    local n = f:match('^(.*)%.md$')
    if n and dates.kind(n) then out[#out + 1] = n end
  end
  table.sort(out, dates.newer)
  return vim.tbl_map(function(n) return { name = n, lines = tree.read(dir .. '/' .. n .. '.md') or {} } end, out)
end

--- 全部のファイルの、1行ずつ
--- gr: 日のジャーナルの行。1行ずつ選ぶ
function M.journal(dir)
  local out = {}
  for _, f in ipairs(files(dir)) do
    local start
    for i, l in ipairs(f.lines) do if l == doc.JOURNAL then start = i break end end
    if dates.kind(f.name) == 'day' and start then
      for i = #f.lines, start + 1, -1 do
        local l = f.lines[i]
        local text = M.plain(l)
        if text:match('%S') and not doc.is_mark(l) and not doc.is_rule(l) then
          out[#out + 1] = { name = f.name, label = doc.note_title(f.name, f.lines), file = f.lines, lnum = i, line = i, raw = l, rows = { { i, text, text:lower() } }, low = text:lower() }
        end
      end
    end
  end
  return out
end

function M.lines(dir)
  local out = {}
  for _, f in ipairs(files(dir)) do
    for i = (doc.head(f.lines)) + 1, #f.lines do
      local text = M.plain(f.lines[i])
      if text:match('%S') then
        out[#out + 1] = { name = f.name, label = doc.note_title(f.name, f.lines), file = f.lines, lnum = i, raw = f.lines[i], rows = { { i, text, text:lower() } }, low = text:lower() }
      end
    end
  end
  return out
end

--- 全部の日の、ジャーナルの区切り（size 行）ずつ。目印がまだ無い所は、付けた時と同じ番号で数える
function M.blocks(dir, size)
  local out = {}
  local buf = api.nvim_create_buf(false, true)
  for _, f in ipairs(files(dir)) do
    if dates.kind(f.name) == 'day' and vim.list_contains(f.lines, doc.JOURNAL) then
      api.nvim_buf_set_lines(buf, 0, -1, false, f.lines)
      doc.ensure_marks(buf, size)
      local d = doc.parse(buf)
      for i = #d.marks, 1, -1 do
        local id = d.marks[i].id
        local first, last = doc.chunk(d, id)
        local rows, low, sum = {}, {}, nil
        -- 自分で書いたまとめ（目次の行）があれば、一覧ではそれを見せる
        for _, it in ipairs(d.items) do
          local text = it.id == id and not sum and vim.trim((M.plain(d.lines[it.lnum]):gsub('^%s*%- ', '')))
          if text and text ~= '' then sum = text end
        end
        for r = first, last do
          local text = M.plain(d.lines[r])
          if text:match('%S') then
            rows[#rows + 1] = { r, text, text:lower() }
            low[#low + 1] = text:lower()
          end
        end
        if #rows > 0 then
          out[#out + 1] = {
            name = f.name, id = id, label = ('%s(%d)'):format(f.name, id), file = d.lines,
            lnum = first, first = first, last = last, rows = rows, low = table.concat(low, '\n'), sum = sum,
          }
        end
      end
    end
  end
  api.nvim_buf_delete(buf, { force = true })
  return out
end

--- 全部の日の、目次の行。行き先は本文（その話、分からなければブロックの頭）
function M.toc(dir)
  local out = {}
  for _, f in ipairs(files(dir)) do
    if dates.kind(f.name) == 'day' or dates.kind(f.name) == 'note' then
      local d, secs, to = doc.parse_lines(f.lines), doc.sections(f.lines), {}
      for i = 1, #secs do
        for _, at in ipairs(doc.entries(f.lines, i)) do to[at] = secs[i].first end
      end
      local heading = doc.headed(f.lines) and doc.anchors(f.lines) or {}
      for k = #heading, 1, -1 do
        local a = heading[k]
        out[#out + 1] = {
          name = f.name, slug = a.slug, title = a.title, label = doc.note_title(f.name, f.lines), file = f.lines, lnum = a.row, raw = f.lines[a.row],
          rows = { { a.row, a.title, a.title:lower() } }, low = a.title:lower(),
        }
      end
      for k = #d.items, 1, -1 do
        local it = d.items[k]
        local _, len = doc.item(f.lines[it.lnum])
        local title = doc.title(f.lines[it.lnum]:sub(len + 1))
        if title ~= '' then
          local body = to[it.lnum] or doc.chunk(d, it.id) or it.lnum
          out[#out + 1] = {
            name = f.name, block = it.id, title = title, label = doc.note_title(f.name, f.lines), file = f.lines, lnum = body, raw = f.lines[body],
            rows = { { body, title, title:lower() } }, low = title:lower(),
          }
        end
      end
    end
  end
  return out
end

--- 言葉を全部含むものと、それぞれの見せる行（一番多く当たった行）
function M.filter(items, words)
  local out = {}
  for _, it in ipairs(items) do
    if count(it.low, words) == #words then
      local best, most = it.rows[1], 0
      for _, r in ipairs(it.rows) do
        local n = count(r[3], words)
        if n > most then best, most = r, n end
      end
      out[#out + 1] = { item = it, row = best }
    end
  end
  return out
end

local function paint(buf, row, text, words, from)
  local low = text:lower()
  for _, w in ipairs(words) do
    local at = from or 1
    while true do
      local a, b = low:find(w, at, true)
      if not a then break end
      api.nvim_buf_set_extmark(buf, ns, row, a - 1, { end_col = b, hl_group = 'AlmanoteHit', priority = 210 })
      at = b + 1
    end
  end
end

--- fzf と同じ並び。下に入力、その上に件数、一覧は下から上へ、右に中身
--- 前の gs の言葉と、選んでいた所。飛んだ後にもう一度開くと、続きから見られる
local last = {}
--- gs・gr ごとに、最後に Tab で選んだ方（閉じ方によらず覚える）
local tabbed = {}

--- 探した言葉の履歴（新しい順）。vault の外、設定の隣に置く
local KEEP = 50
local function history_file() return fn.stdpath('config') .. '/searches.json' end
local function history()
  local ok, t = pcall(function() return vim.json.decode(table.concat(fn.readfile(history_file()), '\n')) end)
  return ok and type(t) == 'table' and t or {}
end
local function remember(q)
  q = vim.trim(q)
  if q == '' then return end
  local t = vim.tbl_filter(function(x) return x ~= q end, history())
  table.insert(t, 1, q)
  fn.mkdir(fn.stdpath('config'), 'p')
  fn.writefile({ vim.json.encode(vim.list_slice(t, 1, KEEP)) }, history_file())
end

--- o = { items, title, enter（Enter の説明）, render（右を md の見た目にする）, again（前の続きから）, keep（Tab の選び方を覚える名前）, choose, tab（Tab で切り替わる先の名前）, other（切り替え先の o を返す） }
function M.open(o)
  local first, second, switched = o, nil, false
  local function swap()
    second = second or first.other()
    switched = not switched
    o = switched and second or first
  end
  if first.other and tabbed[first.keep] then swap() end
  local origin = api.nvim_get_current_win()
  local wins, bufs = {}, {}
  local hits, words, at, shown, group = {}, {}, 1, nil, nil
  local before = first.again and last.q -- まだ何も打っていない、前の言葉
  local past, back, draft = history(), 0, '' -- 履歴の何個前を出しているか（0 は打っている言葉）

  --- それぞれの窓の場所
  local function layout()
    local W, H = vim.o.columns, vim.o.lines - vim.o.cmdheight - 1
    local w, h = math.max(20, math.floor(W * 0.94) - 2), math.max(8, math.floor(H * 0.94) - 2)
    local row, col = math.max(0, math.floor((H - h - 2) / 2)), math.max(0, math.floor((W - w - 2) / 2))
    local function at_(r, c, ww, hh, z, extra)
      return vim.tbl_extend('force', { relative = 'editor', row = r, col = c, width = math.max(1, ww), height = math.max(1, hh), zindex = z, focusable = false }, extra or {})
    end
    local top, left = row + 1, col + 1
    local c = { frame = at_(row, col, w, h, 60, {
      border = 'rounded', title = { { ' ' .. o.title .. ' ', 'AlmanotePrompt' } }, title_pos = 'left',
      footer = { { (T(' ↑↓ 選ぶ  Enter %s  Tab %s  Ctrl+↑↓ 履歴  Ctrl+D/U 右を送る  Esc 閉じる ')):format(o.enter, o.tab), 'AlmanoteDim' } }, footer_pos = 'right',
    }) }
    local lw, lh, ltop = w, h, top
    if w >= 84 then
      lw = math.floor(w / 2)
      c.view = at_(top, left + lw, w - lw - 2, h - 2, 61, { border = 'rounded' })
    else
      local vh = math.floor(h / 2)
      c.view = at_(top, left, w - 2, vh - 2, 61, { border = 'rounded' })
      lh, ltop = h - vh, top + vh
    end
    c.list = at_(ltop, left, lw - 1, lh - 2, 61)
    c.info = at_(ltop + lh - 2, left, lw - 1, 1, 61)
    c.input = at_(ltop + lh - 1, left, lw - 1, 1, 62, { focusable = true })
    return c
  end

  local function close()
    if not group then return end
    api.nvim_del_augroup_by_id(group)
    group = nil
    vim.cmd('stopinsert')
    if api.nvim_win_is_valid(origin) then api.nvim_set_current_win(origin) end
    for _, w in pairs(wins) do if api.nvim_win_is_valid(w) then api.nvim_win_close(w, true) end end
    media.hidden = false
    media.schedule(true)
    M.on_leave()
  end

  local function preview()
    local h = hits[at]
    if not h then
      shown = nil
      return api.nvim_buf_set_lines(bufs.view, 0, -1, false, {})
    end
    local it, vb = h.item, bufs.view
    if shown ~= it.file then
      shown = it.file
      api.nvim_buf_set_lines(vb, 0, -1, false, it.file)
      o.render(vb)
    end
    api.nvim_buf_clear_namespace(vb, ns, 0, -1)
    for i, l in ipairs(it.file) do if not doc.is_mark(l) then paint(vb, i - 1, l, words) end end
    local function hl(a, b, name)
      if b >= a then api.nvim_buf_set_extmark(vb, ns, a - 1, 0, { end_row = b, end_col = 0, hl_group = name, hl_eol = true, priority = 90, strict = false }) end
    end
    if it.id then
      -- ブロックの外は薄く
      for _, r in ipairs({ { 1, it.first - 1 }, { it.last + 1, #it.file } }) do
        if r[2] >= r[1] then api.nvim_buf_set_extmark(vb, ns, r[1] - 1, 0, { end_row = r[2], end_col = 0, hl_group = 'AlmanoteDim', priority = 200, strict = false }) end
      end
      if #words > 0 then hl(h.row[1], h.row[1], 'AlmanotePick') end
    else
      hl(it.lnum, it.lnum, 'AlmanotePick')
    end
    api.nvim_win_call(wins.view, function()
      if it.id then fn.winrestview({ topline = it.first, lnum = it.first, col = 0 }) end
      -- 当たった行が見えていなければ、真ん中に
      if not it.id or h.row[1] > fn.line('w$') then
        api.nvim_win_set_cursor(0, { h.row[1], 0 })
        vim.cmd('normal! zz')
      end
    end)
  end

  --- 選んでいる行。一覧は下から上へ並ぶので、1番目が一番下
  local function point()
    local lb = bufs.list
    api.nvim_buf_clear_namespace(lb, ns_at, 0, -1)
    if #hits > 0 then
      local row = api.nvim_buf_line_count(lb) - at
      api.nvim_buf_set_extmark(lb, ns_at, row, 0, { virt_text = { { '▌', 'AlmanotePointer' } }, virt_text_pos = 'overlay', line_hl_group = 'AlmanotePick', priority = 90 })
      api.nvim_win_set_cursor(wins.list, { row + 1, 0 })
    end
    preview()
  end

  local function move(n)
    if #hits == 0 then return end
    at = math.max(1, math.min(#hits, MAX, at + n))
    point()
  end

  local function update()
    local q = api.nvim_buf_get_lines(bufs.input, 0, 1, false)[1] or ''
    if before and q ~= before then
      -- 前の言葉に続けて打ったら、新しい言葉にする。空白からなら、絞り込む
      local new = vim.startswith(q, before) and q:sub(#before + 1) or ''
      before = nil
      if new ~= '' and not new:match('^ ') and not vim.startswith(new, '　') then
        q = new
        api.nvim_buf_set_lines(bufs.input, 0, 1, false, { q })
        api.nvim_win_set_cursor(wins.input, { 1, #q })
      end
    end
    if back > 0 and q ~= past[back] then back = 0 end
    words = M.words(q)
    hits = M.filter(o.items, words)
    at = before and math.max(1, math.min(#hits, last.at)) or 1
    local rows, height = {}, api.nvim_win_get_height(wins.list)
    for i = 1, math.min(#hits, MAX) do
      local h = hits[i]
      local text = #words == 0 and h.item.sum or vim.trim(h.row[2])
      -- 当たった所が右に隠れないように、長い行は途中から見せる
      local a
      for _, w in ipairs(words) do
        local x = text:lower():find(w, 1, true)
        if x and (not a or x < a) then a = x end
      end
      if a and fn.strdisplaywidth(text:sub(1, a - 1)) > api.nvim_win_get_width(wins.list) - #h.item.label - 24 then
        text = '…' .. fn.strcharpart(text, fn.strchars(text:sub(1, a - 1)) - 6)
      end
      -- 同じファイルが続く所では、名前は1回だけ
      local same = i > 1 and hits[i - 1].item.label == h.item.label
      rows[i] = '  ' .. (same and (' '):rep(#h.item.label) or h.item.label) .. '  ' .. text
    end
    local out, n = {}, math.max(#rows, height)
    for i = 1, n do out[i] = rows[n - i + 1] or '' end
    local lb = bufs.list
    api.nvim_buf_set_lines(lb, 0, -1, false, out)
    api.nvim_win_call(wins.list, function() fn.winrestview({ topline = n - height + 1, lnum = n, col = 0 }) end)
    api.nvim_buf_clear_namespace(lb, ns, 0, -1)
    for i, l in ipairs(rows) do
      local from = 2 + #hits[i].item.label
      api.nvim_buf_set_extmark(lb, ns, n - i, 2, { end_col = from, hl_group = 'AlmanoteLabel' })
      paint(lb, n - i, l, words, from + 1)
    end
    local info = ('  %d/%d '):format(#hits, #o.items)
    if #hits > MAX then info = info .. (T('新しい%d件まで ')):format(MAX) end
    api.nvim_buf_set_lines(bufs.info, 0, -1, false, { info .. ('─'):rep(math.max(0, api.nvim_win_get_width(wins.info) - fn.strdisplaywidth(info))) })
    api.nvim_buf_clear_namespace(bufs.info, ns, 0, -1)
    api.nvim_buf_set_extmark(bufs.info, ns, 0, 0, { end_col = #info, hl_group = 'AlmanoteInfo' })
    api.nvim_buf_set_extmark(bufs.info, ns, 0, #info, { end_row = 1, end_col = 0, hl_group = 'AlmanoteBorder', strict = false })
    point()
  end

  --- 履歴の言葉を、入力の欄へ。step が 1 なら古い方、-1 なら新しい方
  local function recall(step)
    local q = api.nvim_buf_get_lines(bufs.input, 0, 1, false)[1] or ''
    local n = back + step
    while past[n] == q do n = n + step end -- 今と同じ言葉は飛ばす
    if n < 0 or n > #past then return end
    if back == 0 then draft = q end
    back, before = n, nil
    local text = n == 0 and draft or past[n]
    api.nvim_buf_set_lines(bufs.input, 0, 1, false, { text })
    api.nvim_win_set_cursor(wins.input, { 1, #text })
    update()
  end

  local function choose()
    local h = hits[at]
    if not h then return end
    remember(api.nvim_buf_get_lines(bufs.input, 0, 1, false)[1] or '')
    if first.again then last = { q = api.nvim_buf_get_lines(bufs.input, 0, 1, false)[1], at = at } end
    close()
    o.choose(h.item, words)
  end
  local function scroll(key) api.nvim_win_call(wins.view, function() vim.cmd('normal! ' .. key) end) end

  media.hidden = true -- 画像は文字の上に出てしまうので、探している間は消す
  media.schedule(true)
  local place = layout()
  for _, k in ipairs({ 'frame', 'view', 'list', 'info', 'input' }) do
    local b = api.nvim_create_buf(false, true)
    vim.bo[b].bufhidden = 'wipe'
    local w = api.nvim_open_win(b, k == 'input', vim.tbl_extend('force', place[k], { style = 'minimal', noautocmd = true }))
    bufs[k], wins[k] = b, w
    vim.wo[w][0].winhighlight = 'NormalFloat:Normal,FloatBorder:AlmanoteBorder'
    vim.wo[w][0].wrap, vim.wo[w][0].scrolloff = false, 0
  end
  local v = vim.wo[wins.view][0]
  v.wrap, v.linebreak, v.breakindent, v.conceallevel, v.concealcursor = true, false, true, 2, 'nvic'
  vim.wo[wins.input][0].statusline = ' '
  api.nvim_buf_set_extmark(bufs.input, ns, 0, 0, { virt_text = { { '> ', 'AlmanotePrompt' } }, virt_text_pos = 'inline', right_gravity = false })

  local function map(mode, keys, f)
    for _, k in ipairs(keys) do vim.keymap.set(mode, k, f, { buffer = bufs.input, silent = true, nowait = true }) end
  end
  local both = { 'n', 'i' }
  map(both, { '<CR>' }, choose)
  map(both, { '<Esc>', '<C-x>', '<C-c>', '<C-q>' }, close)
  map(both, { '<Tab>' }, function()
    swap()
    tabbed[first.keep] = switched
    before, shown = nil, nil
    api.nvim_win_set_config(wins.frame, layout().frame)
    update()
  end)
  map(both, { '<Up>', '<C-p>', '<C-k>' }, function() move(1) end)
  map(both, { '<Down>', '<C-n>', '<C-j>' }, function() move(-1) end)
  map(both, { '<C-Up>' }, function() recall(1) end)
  map(both, { '<C-Down>' }, function() recall(-1) end)
  map(both, { '<C-d>' }, function() scroll('\4') end)
  map(both, { '<C-u>' }, function() scroll('\21') end)
  map('n', { 'k' }, function() move(1) end)
  map('n', { 'j' }, function() move(-1) end)
  map('n', { 'q' }, close)
  -- ほかの almanote のキーは、ここでは効かせない
  map('n', { 'o', 'O', 'gj', 'gi', 'gI', 'gs', 'gn', 'gr', 'gy', 'gm', 'gu', 'gT' }, function() end)

  group = api.nvim_create_augroup('almanote.pick', { clear = true })
  local function au(ev, opts, cb) api.nvim_create_autocmd(ev, vim.tbl_extend('force', { group = group, callback = cb }, opts)) end
  au({ 'TextChangedI', 'TextChanged', 'TextChangedP' }, { buffer = bufs.input }, update)
  au('VimResized', {}, function()
    for k, c in pairs(layout()) do api.nvim_win_set_config(wins[k], c) end
    update()
  end)
  -- ほかの窓へ移ったら終わる
  au('WinLeave', { buffer = bufs.input }, function() vim.schedule(function()
    if group and api.nvim_get_current_win() ~= wins.input then origin = api.nvim_get_current_win() close() end
  end) end)

  if before then
    api.nvim_buf_set_lines(bufs.input, 0, -1, false, { before })
    api.nvim_win_set_cursor(wins.input, { 1, #before })
  end
  update()
  vim.cmd('startinsert!')
end

return M
