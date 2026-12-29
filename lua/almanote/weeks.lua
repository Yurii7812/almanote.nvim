-- 前の版の週のファイル（2026-W52.md。月をまたぐ）を、今の形（2026-12-w4.md。月をまたがない）に移す
local dates = require('almanote.dates')
local doc = require('almanote.doc')
local tree = require('almanote.tree')
local T = require('almanote.lang').t
local M = {}
local uv, api = vim.uv, vim.api

local OLD = '%d%d%d%d%-W%d%d'
local HEAD = '^# %[.-%]%(([^)]+)%.md%)(.*)$'

--- 前の版の週が始まる日曜の名前と、その週の見出しの文字
local function old_week(name)
  local y, w = name:match('^(%d+)%-W(%d+)$')
  local function at(n) return os.time({ year = tonumber(y), month = 1, day = n, hour = 12 }) end
  local jan4 = os.date('*t', at(4)) -- 1/4 はいつも第1週に入る
  local sunday = 4 - (jan4.wday + 5) % 7 + 7 * (tonumber(w) - 1) - 1
  local a, b = os.date('*t', at(sunday)), os.date('*t', at(sunday + 6))
  return os.date('%Y-%m-%d', at(sunday)),
    ('W%s（%d/%d〜%s）'):format(w, a.month, a.day, a.month == b.month and b.day or b.month .. '/' .. b.day)
end

--- 前の版の週の行き先。始まりの日曜が入る週（前の版で入っていた月と、同じ月になる）
local function home(name) return dates.parent((old_week(name))) end

--- 行の中の、前の版の週へのリンクを直す
local function relink(l)
  return (l:gsub('%[([^%]]*)%]%((' .. OLD .. ')%.md', function(text, n)
    local to, _, label = home(n), old_week(n)
    return ('[%s](%s.md'):format(text == label and dates.label(to) or text, to)
  end))
end

local function trim(l)
  local a, b = 1, #l
  while a <= b and not l[a]:match('%S') do a = a + 1 end
  while b >= a and not l[b]:match('%S') do b = b - 1 end
  return vim.list_slice(l, a, b)
end

--- 前置きと、want が真になる見出しごとの中身に分ける
local function split(lines, first, want)
  local pre, out = {}, {}
  for i = first, #lines do
    local n, rest = lines[i]:match(HEAD)
    if n and want(n) then out[#out + 1] = { name = n, rest = rest, lines = {} }
    else table.insert(out[#out] and out[#out].lines or pre, lines[i]) end
  end
  for _, s in ipairs(out) do s.lines = trim(s.lines) end
  return trim(pre), out
end

local function has(lines, part)
  return ('\n' .. table.concat(lines, '\n') .. '\n'):find('\n' .. table.concat(part, '\n') .. '\n', 1, true) ~= nil
end

--- 見出し s の中身を buf に入れる。もう同じものがあれば何もしない
local function add(buf, s)
  local label = dates.label(s.name)
  local fresh = not doc.section(buf, s.name)
  doc.add_section(buf, s.name, label)
  local head, last = doc.section(buf, s.name)
  if fresh and s.rest ~= '' then
    api.nvim_buf_set_lines(buf, head - 1, head, false, { ('# [%s](%s.md)%s'):format(label, s.name, s.rest) })
  end
  local new = s.lines
  if not fresh and s.rest:match('%S') and not api.nvim_buf_get_lines(buf, head - 1, head, false)[1]:find(s.rest, 1, true) then
    new = vim.list_extend({ vim.trim(s.rest) }, new)
  end
  if #new == 0 then return end
  local mine = { '' } -- 比べるのは、この見出しの中だけ
  for i, l in ipairs(api.nvim_buf_get_lines(buf, head, -1, false)) do
    local n = l:match(HEAD)
    if n and dates.kind(n) then break end
    mine[i] = l
  end
  if has(mine, new) then return end
  new = vim.list_extend(last > head and { '' } or {}, new)
  api.nvim_buf_set_lines(buf, last, last, false, new)
end

local function run(dir, olds, keep)
  local all = {}
  for f in vim.fs.dir(dir) do
    if f:match('%.md$') then all[#all + 1] = f end
  end
  -- 控え
  vim.fn.mkdir(keep, 'p')
  for _, f in ipairs(all) do assert(uv.fs_copyfile(dir .. '/' .. f, keep .. '/' .. f)) end

  -- 週のファイル。日ごとに、今の週へ
  local bufs = {}
  local function target(name, yaml, extra)
    if bufs[name] then return bufs[name] end
    local b = api.nvim_create_buf(false, true)
    bufs[name] = b
    api.nvim_buf_set_lines(b, 0, -1, false, tree.raw(dir .. '/' .. name .. '.md') or vim.list_extend(vim.deepcopy(yaml), { '# ' .. dates.title(name) .. extra }))
    doc.ensure_head(b, name, dates.now())
    return b
  end
  for _, old in ipairs(olds) do
    local lines = assert(tree.raw(dir .. '/' .. old .. '.md'))
    local y, last = doc.head(lines)
    local yaml, created = vim.list_slice(lines, 1, y), nil
    for _, l in ipairs(yaml) do created = created or l:match('^created:.*') end
    local title = last > y and lines[y + 1]:match('^# .*') or ''
    local extra = title:match('^# %d+年 W%d+（.-）(.*)$')
    local pre, days = split(vim.tbl_map(relink, lines), last + 1, function(n) return dates.kind(n) == 'day' end)
    if title ~= '' and not extra then table.insert(pre, 1, title) end -- 自分で付けた名前
    local main = home(old)
    if #pre > 0 or (extra or '') ~= '' or #days == 0 then
      local b = target(main, yaml, extra or '')
      if #pre > 0 and not has(api.nvim_buf_get_lines(b, 0, -1, false), pre) then
        local _, top = doc.head(api.nvim_buf_get_lines(b, 0, -1, false))
        api.nvim_buf_set_lines(b, top, top, false, vim.list_extend({ '' }, pre))
      end
    end
    for _, s in ipairs(days) do
      local to = dates.parent(s.name)
      add(target(to, to == main and yaml or { '---', created or 'created: ' .. dates.now(), '---' }, to == main and extra or ''), s)
    end
  end
  for name, b in pairs(bufs) do
    tree.write(dir .. '/' .. name .. '.md', table.concat(api.nvim_buf_get_lines(b, 0, -1, false), '\n') .. '\n')
    api.nvim_buf_delete(b, { force = true })
  end

  -- ほかのファイル。リンクだけ直す
  for _, f in ipairs(all) do
    local name = f:gsub('%.md$', '')
    local lines = tree.raw(dir .. '/' .. f)
    if not name:match('^' .. OLD .. '$') and not bufs[name] and table.concat(lines, '\n'):find('%]%(' .. OLD .. '%.md') then
      local kind = dates.kind(name)
      local _, top = doc.head(lines)
      local parent
      for i = 1, kind == 'day' and math.min(top + 1, #lines) or 0 do
        if lines[i]:match('^%[.-%]%(' .. OLD .. '%.md%)$') then parent = i end
      end
      local new = vim.tbl_map(relink, lines)
      if parent then
        local p = dates.parent(name)
        new[parent] = ('[%s](%s.md)'):format(dates.label(p), p)
      elseif kind == 'month' then
        -- 端切れがくっついて、二つの週が一つになることがある
        local seen, twice = {}, false
        for _, l in ipairs(new) do
          local n = l:match(HEAD)
          if n and dates.kind(n) == 'week' then twice, seen[n] = twice or seen[n] ~= nil, true end
        end
        if twice then
          local _, first = split(new, 1, function(n) return dates.kind(n) == 'week' end)
          local b = api.nvim_create_buf(false, true)
          local at = #new
          for i, l in ipairs(new) do if l:match(HEAD) and l:match(HEAD) == first[1].name then at = i - 1 break end end
          api.nvim_buf_set_lines(b, 0, -1, false, vim.list_slice(new, 1, at))
          for _, s in ipairs(first) do add(b, s) end
          new = api.nvim_buf_get_lines(b, 0, -1, false)
          api.nvim_buf_delete(b, { force = true })
        end
      end
      tree.write(dir .. '/' .. f, table.concat(new, '\n') .. '\n')
    end
  end
  for name in vim.spairs(bufs) do tree.link(dir, name) end
  for _, old in ipairs(olds) do assert(uv.fs_unlink(dir .. '/' .. old .. '.md')) end -- 全部済んでから消す
end

--- 前の形の目次「- [1](#1) 文」が残っている日を、まとめて新しい形にする。返すのは伝える言葉（することが無ければ nil）
function M.toc(dir, backup)
  if not uv.fs_stat(dir) then return end
  local todo = {}
  for f in vim.fs.dir(dir) do
    local n = f:match('^(.*)%.md$')
    if n and dates.kind(n) == 'day' then
      local raw = tree.raw(dir .. '/' .. f)
      local new = doc.to_disk(raw)
      if not vim.deep_equal(raw, new) then todo[f] = new end
    end
  end
  if not next(todo) then return end
  local keep = (backup or vim.fn.stdpath('data') .. '/backup') .. '/toc-' .. os.date('%Y%m%d-%H%M%S')
  local ok, why = pcall(function()
    vim.fn.mkdir(keep, 'p')
    for f in pairs(todo) do assert(uv.fs_copyfile(dir .. '/' .. f, keep .. '/' .. f)) end -- 全部の控えを取ってから
    for f, new in pairs(todo) do tree.write(dir .. '/' .. f, table.concat(new, '\n') .. '\n') end
  end)
  local at = T('控え: ') .. vim.fn.fnamemodify(keep, ':~')
  if not ok then return T('目次を新しい形にできませんでした（') .. at .. T('）: ') .. tostring(why) end
  return T('目次を新しい形にしました（') .. at .. T('）')
end

--- 前の版の週があれば移す。返すのは伝える言葉（することが無ければ nil）
function M.migrate(dir, backup)
  local olds = {}
  if not uv.fs_stat(dir) then return end
  for f in vim.fs.dir(dir) do
    local n = f:match('^(' .. OLD .. ')%.md$')
    if n then olds[#olds + 1] = n end
  end
  if #olds == 0 then return end
  table.sort(olds)
  local keep = (backup or vim.fn.stdpath('data') .. '/backup') .. '/weeks-' .. os.date('%Y%m%d-%H%M%S')
  local ok, why = pcall(run, dir, olds, keep)
  local at = T('控え: ') .. vim.fn.fnamemodify(keep, ':~')
  if not ok then return T('週のファイルを新しい形に移せませんでした（') .. at .. T('）: ') .. tostring(why) end
  return T('週のファイルを新しい形に移しました（') .. at .. T('）')
end

return M
