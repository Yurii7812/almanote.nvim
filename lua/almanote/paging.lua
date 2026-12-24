-- 画面上のページだけを決める。ブロックの目印・本文・目次には触らない。
local M = {}

--- 各行の表示上の高さ（折り返しや画像も含む）からページの先頭を求める。
--- 入りきる行は分けず、1行だけで画面より長い時は画面の途中から続ける。
function M.starts(first, last, height, measure)
  height = math.max(1, height)
  local pages, used = {}, 0
  for row = first, last do
    local n = math.max(0, measure(row))
    if n > 0 then
      if n + used > height then used = 0 end
      if used == 0 then pages[#pages + 1] = { row = row, offset = 0 } end
      local offset = 0
      while n + used > height do
        local take = height - used
        offset, n, used = offset + take, n - take, 0
        pages[#pages + 1] = { row = row, offset = offset }
      end
      used = (used + n) % height
    end
  end
  if #pages == 0 then pages[1] = { row = first, offset = 0 } end
  return pages
end

return M
