-- 日・週・月・年・index のファイル名と、その上下の関係
local M = {}

M.INDEX = 'index' -- 一番上。年ごとの結論を並べる

local function time(y, m, d) return os.time({ year = y, month = m, day = d, hour = 12 }) end

function M.today() return os.date('%Y-%m-%d') end

M.SHORT = 3 -- 月で切れた週がこの日数以下なら、同じ月の隣の週にくっつける

--- その月の週の始まりの日の並びと、月の日数。週は日曜から土曜までで、月はまたがない
local function weeks(y, m)
  local days = os.date('*t', time(y, m + 1, 0)).day
  local at = { 1 }
  for d = 2, days do
    if os.date('*t', time(y, m, d)).wday == 1 then at[#at + 1] = d end
  end
  local head, tail = at[2] - at[1] <= M.SHORT, false
  if head then table.remove(at, 2) end -- 月初の端切れは、後ろの週に
  if days - at[#at] + 1 <= M.SHORT then at[#at], tail = nil, true end -- 月末の端切れは、前の週に
  return at, days, head, tail
end

--- 週の名前（2026-12-w4 = 12月の4番目）から、年、月、始まりの日、終わりの日。無い週なら nil
local function week(name)
  local y, m, n = name:match('^(%d%d%d%d)%-(%d%d)%-w(%d)$')
  y, m, n = tonumber(y), tonumber(m), tonumber(n)
  if not y or m < 1 or m > 12 then return end
  local at, days = weeks(y, m)
  if at[n] then return y, m, at[n], at[n + 1] and at[n + 1] - 1 or days end
end

--- 週の最後の日（2026-12-26）
function M.last_day(name)
  local y, m, _, to = week(name)
  return ('%04d-%02d-%02d'):format(y, m, to)
end

--- 名前をつけたファイル（gn）に使える名前か。数字4つで始まる名前は、日付のためにあける
function M.note_name(name)
  if name:match('^%d%d%d%d%d%d%d%d%d%d%d%d%d%d$') or name:match('^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%-%d+$') then return true end -- 作った日時
  return name ~= '' and not name:find('[/\\%(%)%[%]#<>:"|%?%*%c]') and not name:match('^[%. ]') and not name:match(' $') and not name:match('^%d%d%d%d')
end

--- 'day' | 'week' | 'month' | 'year' | 'index' | 'note' | nil
function M.kind(name)
  if name:match('^%d%d%d%d%-%d%d%-%d%d$') then return 'day' end
  if week(name) then return 'week' end
  if name:match('^%d%d%d%d%-%d%d$') then return 'month' end
  if name:match('^%d%d%d%d$') then return 'year' end
  if name == M.INDEX then return 'index' end
  if M.note_name(name) then return 'note' end
end

--- 新しい順に並べる時の比べ方。日付の後に名前をつけたファイル、index はいつも最後（年より上なので）
function M.newer(a, b)
  local function rank(n) return n == M.INDEX and 2 or M.kind(n) == 'note' and 1 or 0 end
  if rank(a) ~= rank(b) then return rank(a) < rank(b) end
  return a > b
end

--- 一つ上の名前
function M.parent(name)
  local kind = M.kind(name)
  if kind == 'day' then
    local y, m, d = name:match('(%d+)%-(%d+)%-(%d+)')
    local n = 0
    for i, at in ipairs((weeks(tonumber(y), tonumber(m)))) do
      if at <= tonumber(d) then n = i end
    end
    return ('%s-%s-w%d'):format(y, m, n)
  elseif kind == 'week' then
    return name:sub(1, 7)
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
  if kind == 'week' then return name:sub(1, 4) .. '年' .. tonumber(name:sub(6, 7)) .. '月 ' .. M.label(name) end
  if kind == 'month' then return name:sub(1, 4) .. '年' .. M.label(name) end
  if kind == 'index' or kind == 'note' then return name end
  return name .. '年'
end

--- 上のファイルの見出しに出す文字
function M.label(name)
  local kind = M.kind(name)
  if kind == 'day' then return name:sub(6) end
  if kind == 'month' then return tonumber(name:sub(6)) .. '月' end
  if kind == 'week' then
    local y, m, from, to = week(name)
    -- カレンダーの段で数える。端切れをくっつけた週は「第1〜2週」
    local at, _, head, tail = weeks(y, m)
    local n = tonumber(name:sub(-1))
    local a = n == 1 and 1 or n + (head and 1 or 0)
    local b = n + (head and 1 or 0) + ((tail and n == #at) and 1 or 0)
    return ('第%s週（%d/%d〜%d）'):format(a == b and a or a .. '〜' .. b, m, from, to)
  end
  if kind == 'year' then return name .. '年' end
  return name
end

return M
