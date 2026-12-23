-- 日・週・月・年・index のファイル名と、その上下の関係
local M = {}

M.INDEX = 'index' -- 一番上。年ごとの結論を並べる

local function time(y, m, d) return os.time({ year = y, month = m, day = d, hour = 12 }) end

function M.today() return os.date('%Y-%m-%d') end

--- その日を含む週の月曜（時刻）
local function monday(t)
  local d = os.date('*t', t)
  return time(d.year, d.month, d.day - (d.wday + 5) % 7)
end

--- 週は日曜から土曜まで。番号は、その中の月曜の ISO 週番号を使う
--- 週の名前（2026-W52）から、始まりの日曜の時刻
local function week_start(name)
  local y, w = name:match('^(%d%d%d%d)%-W(%d%d)$')
  local d = os.date('*t', monday(time(tonumber(y), 1, 4))) -- 1/4 はいつも第1週に入る
  return time(d.year, d.month, d.day + 7 * (tonumber(w) - 1) - 1)
end

--- 'day' | 'week' | 'month' | 'year' | 'index' | nil
function M.kind(name)
  if name:match('^%d%d%d%d%-%d%d%-%d%d$') then return 'day' end
  if name:match('^%d%d%d%d%-W%d%d$') then return 'week' end
  if name:match('^%d%d%d%d%-%d%d$') then return 'month' end
  if name:match('^%d%d%d%d$') then return 'year' end
  if name == M.INDEX then return 'index' end
end

--- 新しい順に並べる時の比べ方。index はいつも最後（年より上なので）
function M.newer(a, b)
  if a == M.INDEX or b == M.INDEX then return a ~= M.INDEX end
  return a > b
end

--- 一つ上の名前。月をまたぐ週は、始まりの日曜がある月に入れる
function M.parent(name)
  local kind = M.kind(name)
  if kind == 'day' then
    local y, m, d = name:match('(%d+)%-(%d+)%-(%d+)')
    local t = os.date('*t', time(tonumber(y), tonumber(m), tonumber(d)))
    return os.date('%G-W%V', time(t.year, t.month, t.day + (t.wday == 1 and 1 or 0))) -- 日曜は次の月曜と同じ週
  elseif kind == 'week' then
    return os.date('%Y-%m', week_start(name))
  elseif kind == 'month' then
    return name:sub(1, 4)
  elseif kind == 'year' then
    return M.INDEX
  end
end

--- 今の時刻（時差付き）
function M.now() return (os.date('%Y-%m-%dT%H:%M:%S%z'):gsub('(%d%d)(%d%d)$', '%1:%2')) end

--- ページの一番上に出す名前
function M.title(name)
  local kind = M.kind(name)
  if kind == 'day' then
    local y, m, d = name:match('(%d+)%-(%d+)%-(%d+)')
    local w = os.date('*t', time(tonumber(y), tonumber(m), tonumber(d))).wday
    return ('%s（%s）'):format(name, ({ '日', '月', '火', '水', '木', '金', '土' })[w])
  end
  if kind == 'week' then return name:sub(1, 4) .. '年 ' .. M.label(name) end
  if kind == 'month' then return name:sub(1, 4) .. '年' .. M.label(name) end
  if kind == 'index' then return name end
  return name .. '年'
end

--- 上のファイルの見出しに出す文字
function M.label(name)
  local kind = M.kind(name)
  if kind == 'day' then return name:sub(6) end
  if kind == 'month' then return tonumber(name:sub(6)) .. '月' end
  if kind == 'week' then
    local a = os.date('*t', week_start(name))
    local b = os.date('*t', time(a.year, a.month, a.day + 6))
    local to = a.month == b.month and tostring(b.day) or (b.month .. '/' .. b.day)
    return ('%s（%d/%d〜%s）'):format(name:sub(6), a.month, a.day, to)
  end
  if kind == 'year' then return name .. '年' end
  return name
end

return M
