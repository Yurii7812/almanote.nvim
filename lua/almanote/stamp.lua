-- 行ごとの時刻（その行を書き始めた時）。ファイルでは、日のジャーナルの行の先頭に
--   <time datetime="2026-12-23T19:20:05"></time>文章
-- と入る。中身の無い印なので、ほかの md アプリでも見えない。「- 」「## 」などの記号がある行では、その後ろに置く
-- （前に置くと箇条書きや見出しでなくなるため）。almanote で開いている間は、本文からは外して別に持つ。
local dates = require('almanote.dates')
local doc = require('almanote.doc')
local M = {}

local TAG = '<time datetime="(%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d)"></time>'

function M.now() return os.date('%Y-%m-%dT%H:%M:%S') end

--- 行の先頭の記号の長さ
local function prefix(l)
  local _, e = l:find('^%s*[-*+] +')
  if not e then _, e = l:find('^%s*%d+[.)] +') end
  if not e then _, e = l:find('^#+ +') end
  if not e then _, e = l:find('^%s*>[> ]*') end
  if not e then _, e = l:find('^ +') end
  return e or 0
end

--- ファイルの1行 → 文字, 時刻（無ければ nil）
function M.split(l)
  if not l:find('<time ', 1, true) then return l end
  local n = prefix(l)
  local a, b, t = l:find('^' .. TAG, n + 1)
  if not a then return l end
  return l:sub(1, n) .. l:sub(b + 1), t
end

--- 時刻を付けられる行か（行ごとに true / false）
local function allowed(lines)
  local out, on, fence = {}, false, nil
  for i, l in ipairs(lines) do
    local f = l:match('^ ? ? ?(```+)') or l:match('^ ? ? ?(~~~+)')
    if l == doc.JOURNAL and not fence then
      on = true
    elseif on and f then
      if not fence then fence = f elseif f:sub(1, 1) == fence:sub(1, 1) and #f >= #fence then fence = nil end
    elseif on and not fence then
      out[i] = l:match('%S') ~= nil and not doc.is_mark(l)
        and not l:match('^%s*[-*_=][-*_= ]+$') -- 区切り
        and not l:match('^    ') and not l:match('^ *\t') and not l:match('^%s*[|<]') -- コード・表・html
    end
  end
  return out
end

--- { { t = 文字, c = 時刻 } } → ファイルの行
function M.join(entries)
  local ok = allowed(vim.tbl_map(function(e) return e.t end, entries))
  local out = {}
  for i, e in ipairs(entries) do
    if e.c and ok[i] then
      local n = prefix(e.t)
      out[i] = e.t:sub(1, n) .. '<time datetime="' .. e.c .. '"></time>' .. e.t:sub(n + 1)
    else
      out[i] = e.t
    end
  end
  return doc.to_disk(out, vim.tbl_map(function(e) return e.t end, entries))
end

--- 画面に出す行と時刻だけ（行 → 時刻）
function M.shown(entries)
  local ok, out = allowed(vim.tbl_map(function(e) return e.t end, entries)), {}
  for i, e in ipairs(entries) do if ok[i] then out[i] = e.c or false end end
  return out
end

function M.parse(raw)
  return vim.tbl_map(function(l)
    local t, c = M.split(l)
    return { t = t, c = c }
  end, raw)
end

function M.texts(entries) return vim.tbl_map(function(e) return e.t end, entries) end

--- 中身が lines になった時の、行ごとの時刻。変わらない行・書き換えた行は前のまま、新しい行は now。
--- gone: 消えた行の時刻の控え（文字 → 時刻）。元に戻した・動かした行に使う
function M.update(prev, lines, now, gone)
  gone = gone or {}
  local function text(t) return #t == 0 and '' or table.concat(t, '\n') .. '\n' end
  local hunks = (vim.text and vim.text.diff or vim.diff)(text(M.texts(prev)), text(lines), { result_type = 'indices' })
  local out, a, b = {}, 1, 1
  local function same(last)
    while a <= last do out[b] = { t = lines[b], c = prev[a].c } a, b = a + 1, b + 1 end
  end
  for _, h in ipairs(hunks) do
    for k = h[1], h[1] + h[2] - 1 do
      if prev[k].t:match('%S') then gone[prev[k].t] = prev[k].c or false end
    end
  end
  for _, h in ipairs(hunks) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    same(ca == 0 and sa or sa - 1)
    local n = 0 -- 前の行の、ここまで使った数
    for k = 0, cb - 1 do
      local l, p = lines[sb + k], nil
      if ca == cb then p = prev[sa + k]
      else -- 行が増えたり減ったりした所では、同じ字で始まる行を、書き換えた行とみなす
        local head = vim.fn.strcharpart(l, 0, 1)
        for j = n, ca - 1 do
          if head ~= '' and vim.startswith(prev[sa + j].t, head) then p, n = prev[sa + j], j + 1 break end
        end
      end
      local c
      if not l:match('%S') then c = nil
      elseif gone[l] ~= nil then c = gone[l] or nil
      elseif p and p.t:match('%S') then c = p.c -- 書き換えただけ
      else c = now end
      out[b] = { t = l, c = c }
      b = b + 1
    end
    a = a + ca
  end
  same(#prev)
  return out
end

--- 一番新しく書いた行。同じ時刻なら下の行。時刻がどこにも無ければ nil
function M.latest(entries)
  local at
  for i, t in pairs(M.shown(entries)) do
    if t and (not at or t > entries[at].c or (t == entries[at].c and i > at)) then at = i end
  end
  return at
end

--- 日のファイルか
function M.is_day(path) return dates.kind((vim.fs.basename(path):gsub('%.md$', ''))) == 'day' end

return M
