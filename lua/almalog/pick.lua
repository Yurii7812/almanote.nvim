-- 探す画面（gs・gb）。上で言葉を打つと、左の一覧がその場で絞られ、右に中身が出る
local dates = require('almalog.dates')
local doc = require('almalog.doc')

local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace('almalog.pick')
local MAX = 500 -- 一覧に出す数

M.on_leave = function() end -- 入力を終えた時（日本語入力を切る）

--- 見えない目印とリンクの飛び先を除いた、読める文字
function M.plain(l)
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
  table.sort(out, function(a, b) return a > b end)
  return vim.tbl_map(function(n) return { name = n, lines = fn.readfile(dir .. '/' .. n .. '.md') } end, out)
end

--- 全部のファイルの、1行ずつ
function M.lines(dir)
  local out = {}
  for _, f in ipairs(files(dir)) do
    for i = (doc.head(f.lines)) + 1, #f.lines do
      local text = M.plain(f.lines[i])
      if text:match('%S') then
        out[#out + 1] = { name = f.name, label = f.name, file = f.lines, lnum = i, raw = f.lines[i], rows = { { i, text, text:lower() } }, low = text:lower() }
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
        local rows, low = {}, {}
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
            lnum = first, first = first, last = last, rows = rows, low = table.concat(low, '\n'),
          }
        end
      end
    end
  end
  api.nvim_buf_delete(buf, { force = true })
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
      api.nvim_buf_set_extmark(buf, ns, row, a - 1, { end_col = b, hl_group = 'AlmalogHit', priority = 210 })
      at = b + 1
    end
  end
end

--- o = { items, title, enter（Enter の説明）, all（言葉が無い時も全部出す）, render（右を md の見た目にする）, choose }
function M.open(o)
  local origin = api.nvim_get_current_win()
  vim.cmd('stopinsert')
  local tabline = vim.o.showtabline
  vim.o.showtabline = 0
  vim.cmd('tab split')
  local tab = api.nvim_get_current_tabpage()
  local function scratch(win)
    local b = api.nvim_create_buf(false, true)
    api.nvim_win_set_buf(win, b)
    vim.bo[b].bufhidden = 'wipe'
    local w = vim.wo[win][0]
    w.number, w.relativenumber, w.signcolumn, w.foldenable, w.list, w.spell = false, false, 'no', false, false, false
    w.scrolloff, w.cursorline = 0, false
    return b
  end
  local input = api.nvim_get_current_win()
  vim.cmd('belowright split')
  local list = api.nvim_get_current_win()
  vim.cmd(vim.o.columns >= 90 and 'belowright vsplit' or 'belowright split')
  local view = api.nvim_get_current_win()
  local ib, lb, vb = scratch(input), scratch(list), scratch(view)
  if vim.o.columns >= 90 then api.nvim_win_set_width(list, math.floor(vim.o.columns * 0.45)) end
  api.nvim_win_set_height(input, 1)
  vim.wo[input].winfixheight = true
  vim.wo[list][0].wrap = false
  vim.wo[list][0].cursorline = true
  local v = vim.wo[view][0]
  v.wrap, v.linebreak, v.breakindent, v.conceallevel, v.concealcursor = true, false, true, 2, 'nvic'
  for _, w in ipairs({ input, list, view }) do
    vim.wo[w][0].statusline = (' %%<%s   ↑↓ 選ぶ  Enter %s  Ctrl+D/U 右を送る  Ctrl+X 閉じる '):format(o.title, o.enter)
  end

  local hits, words, at, shown, group = {}, {}, 1, nil, nil

  local function close()
    if not group then return end
    api.nvim_del_augroup_by_id(group)
    group = nil
    vim.cmd('stopinsert')
    if api.nvim_tabpage_is_valid(tab) then vim.cmd('tabclose ' .. api.nvim_tabpage_get_number(tab)) end
    vim.o.showtabline = tabline
    if api.nvim_win_is_valid(origin) then api.nvim_set_current_win(origin) end
  end

  local function preview()
    local h = hits[at]
    if not h then
      shown = nil
      return api.nvim_buf_set_lines(vb, 0, -1, false, {})
    end
    local it = h.item
    if shown ~= it.file then
      shown = it.file
      api.nvim_buf_set_lines(vb, 0, -1, false, it.file)
      o.render(vb)
    end
    api.nvim_buf_clear_namespace(vb, ns, 0, -1)
    for i, l in ipairs(it.file) do if not doc.is_mark(l) then paint(vb, i - 1, l, words) end end
    local function hl(a, b, group_name)
      if b >= a then api.nvim_buf_set_extmark(vb, ns, a - 1, 0, { end_row = b, end_col = 0, hl_group = group_name, hl_eol = true, priority = 200, strict = false }) end
    end
    if it.id then
      hl(1, it.first - 1, 'AlmalogDim')
      hl(it.last + 1, #it.file, 'AlmalogDim')
    else
      hl(it.lnum, it.lnum, 'CursorLine')
    end
    api.nvim_win_call(view, function()
      if it.id then
        fn.winrestview({ topline = it.first, lnum = it.first, col = 0 })
        -- 長いブロックで、当たった行が下に隠れるなら、そこまで送る
        if h.row[1] > fn.line('w$') then
          api.nvim_win_set_cursor(view, { h.row[1], 0 })
          vim.cmd('normal! zz')
        end
      else
        api.nvim_win_set_cursor(view, { it.lnum, 0 })
        vim.cmd('normal! zz')
      end
    end)
  end

  local function move(n)
    local shown_n = math.min(#hits, MAX)
    if shown_n == 0 then return end
    at = math.max(1, math.min(shown_n, at + n))
    api.nvim_win_set_cursor(list, { at, 0 })
    preview()
  end

  local function update()
    words = M.words(api.nvim_buf_get_lines(ib, 0, 1, false)[1] or '')
    hits = (#words > 0 or o.all) and M.filter(o.items, words) or {}
    at = 1
    local out, from = {}, {}
    for i = 1, math.min(#hits, MAX) do
      local h = hits[i]
      local text = vim.trim(h.row[2])
      -- 当たった所が右に隠れないように、長い行は途中から見せる
      if #words > 0 then
        local a
        for _, w in ipairs(words) do
          local x = text:lower():find(w, 1, true)
          if x and (not a or x < a) then a = x end
        end
        local before = a and fn.strchars(text:sub(1, a - 1)) or 0
        if before > 12 then text = '…' .. fn.strcharpart(text, before - 8) end
      end
      out[i] = h.item.label .. '  ' .. text
      from[i] = #h.item.label + 2
    end
    if #hits > MAX then out[#out + 1] = ('（全部で%d件。言葉を足すと絞れます）'):format(#hits) end
    if #hits == 0 then out[1] = #words > 0 and '見つかりませんでした' or '言葉を打ってください。空白で区切ると、全部含むものだけになります' end
    api.nvim_buf_set_lines(lb, 0, -1, false, out)
    api.nvim_buf_clear_namespace(lb, ns, 0, -1)
    for i, l in ipairs(out) do
      if from[i] then
        api.nvim_buf_set_extmark(lb, ns, i - 1, 0, { end_col = from[i], hl_group = 'AlmalogLink' })
        paint(lb, i - 1, l, words, from[i] + 1)
      else
        api.nvim_buf_set_extmark(lb, ns, i - 1, 0, { end_col = #l, hl_group = 'AlmalogDim' })
      end
    end
    api.nvim_win_set_cursor(list, { 1, 0 })
    preview()
  end

  local function choose()
    local h = hits[at]
    if not h or at > MAX then return end
    close()
    o.choose(h.item)
  end
  local function scroll(key)
    api.nvim_win_call(view, function() vim.cmd('normal! ' .. key) end)
  end
  local function focus()
    api.nvim_set_current_win(input)
    vim.cmd('startinsert!')
  end

  for _, b in ipairs({ ib, lb, vb }) do
    local function map(mode, keys, f)
      for _, k in ipairs(keys) do vim.keymap.set(mode, k, f, { buffer = b, silent = true, nowait = true }) end
    end
    local both = { 'n', 'i' }
    map(both, { '<CR>' }, choose)
    map(both, { '<C-x>' }, close)
    map(both, { '<Down>', '<C-n>', '<C-j>', '<Tab>' }, function() move(1) end)
    map(both, { '<Up>', '<C-p>', '<C-k>', '<S-Tab>' }, function() move(-1) end)
    map(both, { '<C-d>' }, function() scroll('\4') end)
    map(both, { '<C-u>' }, function() scroll('\21') end)
    map('n', { '<Esc>', 'q', 'Q' }, close)
    map('n', { 'j' }, function() move(1) end)
    map('n', { 'k' }, function() move(-1) end)
    map('n', { 'gg' }, function() move(-MAX) end)
    map('n', { 'G' }, function() move(MAX) end)
    map('n', { 'i', 'a', 'I', 'A', '/' }, focus)
    -- ほかの almalog のキーは、ここでは効かせない
    map('n', { 'o', 'O', 'gj', 'gi', 'gs', 'gb', 'gm', 'gu' }, function() end)
  end

  group = api.nvim_create_augroup('almalog.pick', { clear = true })
  api.nvim_create_autocmd({ 'TextChangedI', 'TextChanged', 'TextChangedP' }, { group = group, buffer = ib, callback = update })
  api.nvim_create_autocmd('InsertLeave', { group = group, buffer = ib, callback = function() M.on_leave() end })
  api.nvim_create_autocmd('WinClosed', { group = group, callback = function(a)
    local w = tonumber(a.match)
    if w == input or w == list or w == view then vim.schedule(close) end
  end })

  update()
  focus()
end

return M
