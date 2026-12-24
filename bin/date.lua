-- 開いた日の日付を、年・月・日が縦に流れる形で出す（真ん中が今日）。almanote コマンドが、開く前に使う。
--   nvim -l date.lua 横の文字数 縦の行数 [2026-12-24]
-- 端末に入らない時は、1行だけにする。
local cols, rows = tonumber(arg[1]) or 0, tonumber(arg[2]) or 0
local y, m, d = (arg[3] or os.date('%Y-%m-%d')):match('(%d+)-(%d+)-(%d+)')
y, m, d = tonumber(y), tonumber(m), tonumber(d)
local MONTH = { 'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC' }
local OFF = '\27[0m'
local INK = { '\27[38;5;240m', '\27[39m', '\27[38;5;203m' } -- 前後（灰色）、今日（端末の文字の色）、日（赤）
local W, H = 57, 30 -- 30点 = 15行

io.stdout:setvbuf('full')
if cols < W + 4 or rows < H / 2 + 3 then
  io.write(('\n  \27[1m%d %s %s%02d%s\n\n'):format(y, MONTH[m], INK[3], d, OFF))
  return
end

local FONT = {
  ['0'] = '###|# #|# #|# #|###', ['1'] = ' # |## | # | # |###', ['2'] = '###|  #|###|#  |###', ['3'] = '###|  #|###|  #|###', ['4'] = '# #|# #|###|  #|  #',
  ['5'] = '###|#  |###|  #|###', ['6'] = '###|#  |###|# #|###', ['7'] = '###|  #|  #|  #|  #', ['8'] = '###|# #|###|# #|###', ['9'] = '###|# #|###|  #|###',
  A = ' ## |#  #|####|#  #|#  #', B = '### |#  #|### |#  #|### ', C = ' ###|#   |#   |#   | ###', D = '### |#  #|#  #|#  #|### ', E = '####|#   |### |#   |####',
  F = '####|#   |### |#   |#   ', G = ' ###|#   |# ##|#  #| ###', J = '  ##|   #|   #|#  #| ## ', L = '#   |#   |#   |#   |####', M = '#   #|## ##|# # #|#   #|#   #',
  N = '#  #|## #|# ##|#  #|#  #', O = ' ## |#  #|#  #|#  #| ## ', P = '### |#  #|### |#   |#   ', R = '### |#  #|### |# # |#  #', S = ' ###|#   | ## |   #|### ',
  T = '####| ## | ## | ## | ## ', U = '#  #|#  #|#  #|#  #| ## ', V = '#  #|#  #|#  #|#  #| ## ', Y = '#  #|#  #| ###|   #|### ',
}

local dot = {}
for r = 0, H do dot[r] = {} end

--- 文字列 t を x 列目から置く。上下の真ん中から k * gap ずらす。sx・sy は1点の大きさで、縦の1点は半行
local function put(t, x, sx, sy, k, gap, ink)
  local top = math.floor((H - 5 * sy) / 2) + k * gap
  for ch in t:gmatch('.') do
    local r, w = 0, 0
    for line in FONT[ch]:gmatch('[^|]+') do
      w = #line
      for c = 1, w do
        if line:sub(c, c) == '#' then
          for a = 0, sy - 1 do
            local at = top + r * sy + a
            if at >= 0 and at < H then for b = 0, sx - 1 do dot[at][x + (c - 1) * sx + b] = ink end end
          end
        end
      end
      r = r + 1
    end
    x = x + w * sx + 1
  end
end

for k = -1, 1 do put(tostring(y + k), 0, 2, 3, k, 18, k == 0 and 2 or 1) end
for k = -2, 2 do
  put(MONTH[(m + k - 1) % 12 + 1], 31, 1, 1, k, 7, k == 0 and 2 or 1)
  put(os.date('%d', os.time({ year = y, month = m, day = d + k, hour = 12 })), 50, 1, 1, k, 7, k == 0 and 3 or 1)
end

io.write('\n')
for r = 0, H - 1, 2 do
  local out, now, wide = { '  ' }, 0, 0
  for c = 0, W - 1 do
    local a, b = dot[r][c], dot[r + 1][c]
    if a or b then
      out[#out + 1] = (' '):rep(c - wide)
      wide = c + 1
      if (a or b) ~= now then
        now = a or b
        out[#out + 1] = INK[now]
      end
      out[#out + 1] = a and b and '█' or a and '▀' or '▄'
    end
  end
  io.write(table.concat(out), OFF, '\n')
end
io.write('\n')
