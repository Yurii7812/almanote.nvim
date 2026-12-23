-- 書いている途中のファイルに、外（MCP など）の変更を合わせる
local M = {}

local function hunks(a, b)
  local function s(t) return #t == 0 and '' or table.concat(t, '\n') .. '\n' end
  return (vim.text and vim.text.diff or vim.diff)(s(a), s(b), { result_type = 'indices' })
end

--- base から theirs への変更を、mine に入れる編集の並び（下から順に使う）を返す。
--- 同じ所を両方が書き換えていたら nil
--- 編集 = { first, count, lines }: first 行目から count 行を lines に置き換える（1から数える）
function M.edits(base, mine, theirs)
  local own, out = hunks(base, mine), {}
  for _, t in ipairs(hunks(base, theirs)) do
    local s, c = t[1], t[2]
    local at = c == 0 and s or s - 1 -- この行より後ろが変わる
    local shift = 0
    for _, m in ipairs(own) do
      local ms, mc = m[1], m[2]
      local last = mc == 0 and ms or ms + mc - 1 -- mine の変更が済む行
      local before = mc == 0 and ms or ms - 1
      if last <= at then
        shift = shift + m[4] - mc
      elseif before < at + c or (c > 0 and mc == 0 and ms < at + c) then
        return nil
      end
    end
    table.insert(out, 1, { first = at + shift + 1, count = c, lines = vim.list_slice(theirs, t[3] + (t[4] == 0 and 1 or 0), t[3] + t[4] - 1 + (t[4] == 0 and 1 or 0)) })
    if t[4] == 0 then out[1].lines = {} end
  end
  return out
end

return M
