-- 改行の無い長い行（音声入力など）を、読みやすい所で改行し、空行を入れる。文字は1つも変えない。
-- 画面版（almanote の core/wrap.ts）と同じ結果になる
local M = {}

local IDEAL, MAX, LONG = 22, 32, 40 -- LONG を超える行だけ
local STOP = { 'かも', 'かな', 'だよね', 'よね', 'ちゃうね', 'だね', 'だろう', 'っていう話', 'でいい', '感じ', 'しれない', '書かない', 'する', 'です', 'ます', 'だ', 'た' }
local MID = { 'けど', 'けれど', 'から', 'ので', 'なくても', 'ても', 'って', 'のは', 'たら', 'し', 'うーん' }
local HEAD = { 'うーん', 'でも', 'ただ', 'だから', 'そして', 'あくまで', 'どうだろう', 'つまり', 'そういえば', 'そういうのは', 'まあ', 'あと', 'それで', 'じゃあ', 'それと', 'それから', 'ところで', '次に', 'さて', 'ちなみに' }
local BEFORE = { 'うーん', 'どうだろう', 'でも', 'ただ', 'だから', 'そして', 'あくまで', 'つまり', 'そういえば', 'そういうのは', 'じゃあ' } -- この前で切ってよい
local AFTER = { 'けど', 'けれど', 'っていう話', 'だよね', 'ちゃうね', 'かも', 'うーん', 'だろう', '。', '？', '、' } -- この後で切ってよい
local NOT = { ['でも'] = { ['、'] = true, ['。'] = true }, ['ただ'] = { ['の'] = true, ['で'] = true, ['い'] = true } } -- 後ろがこれなら別の言葉
local DEMO = { 'けど', 'けれど', 'うーん', 'ね', 'よ', 'かな', 'かも', 'だ', 'た', 'い', 'る' }

local function ends(s, list) for _, w in ipairs(list) do if s:sub(-#w) == w then return true end end return false end
local function starts(s, list) for _, w in ipairs(list) do if vim.startswith(s, w) then return true end end return false end
local function chars(s) local o = {} for c in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do o[#o + 1] = c end return o end

local model, total
--- 文節の境の位置（バイト）
local function phrases(c, cut)
  if not model then
    model, total = require('almanote.budoux_ja'), 0
    for _, g in pairs(model) do for _, v in pairs(g) do total = total + v end end
  end
  local m, at = model, 0
  for i = 1, #c - 1 do -- c[i] と c[i + 1] の間
    at = at + #c[i]
    local a3, a2, a1, b1, b2, b3 = c[i - 2], c[i - 1], c[i], c[i + 1], c[i + 2], c[i + 3]
    local s = (m.UW3[a1] or 0) + (m.UW4[b1] or 0) + (m.BW2[a1 .. b1] or 0)
    if a3 then s = s + (m.UW1[a3] or 0) + (m.TW1[a3 .. a2 .. a1] or 0) end
    if a2 then s = s + (m.UW2[a2] or 0) + (m.BW1[a2 .. a1] or 0) + (m.TW2[a2 .. a1 .. b1] or 0) end
    if b2 then s = s + (m.UW5[b2] or 0) + (m.BW3[b1 .. b2] or 0) + (m.TW3[a1 .. b1 .. b2] or 0) end
    if b3 then s = s + (m.UW6[b3] or 0) + (m.TW4[b1 .. b2 .. b3] or 0) end
    if 2 * s > total then cut[at] = true end
  end
end

local function cp(s) return vim.fn.char2nr(s, true) end
--- 前の字にくっつく字か（濁点・異体字など）。この前では切らない
local function joins(ch, prev)
  local n = cp(ch)
  return n == 0x200d or cp(prev) == 0x200d or n == 0x3099 or n == 0x309a or n == 0x200c or n == 0xff9e or n == 0xff9f
    or (n >= 0x300 and n <= 0x36f) or (n >= 0xfe00 and n <= 0xfe0f) or (n >= 0x1f3fb and n <= 0x1f3ff) or (n >= 0xe0100 and n <= 0xe01ef)
end

local function pieces(t, c)
  local cut = { [0] = true, [#t] = true }
  phrases(c, cut)
  local at = {} -- 字の始まり
  do local p = 0 for i, ch in ipairs(c) do at[i] = p p = p + #ch end end
  local function scan(list, hit)
    local skip = 0
    for i = 1, #c do
      if at[i] >= skip then
        for _, w in ipairs(list) do
          if t:sub(at[i] + 1, at[i] + #w) == w then
            local e = at[i] + #w
            local after = vim.fn.matchstr(t:sub(e + 1), '^.')
            if hit(w, at[i], e, after) then skip = e break end
          end
        end
      end
    end
  end
  scan(BEFORE, function(w, s, _, after)
    if NOT[w] and (after == '' or NOT[w][after]) then return false end
    if w ~= 'でも' or ends(t:sub(1, s), DEMO) then cut[s] = true end
    return true
  end)
  scan(AFTER, function(w, _, e, after)
    if w == 'かも' and after == 'し' then return false end
    cut[e] = true
    return true
  end)
  for s in t:gmatch('()っていう') do cut[s - 1 + 3], cut[s - 1 + 6] = nil, nil end
  for i = 2, #c do if joins(c[i], c[i - 1]) then cut[at[i]] = nil end end
  cut[0], cut[#t] = nil, nil
  local out, from = {}, 0
  local all = vim.tbl_keys(cut)
  table.sort(all)
  all[#all + 1] = #t
  for _, e in ipairs(all) do out[#out + 1], from = t:sub(from + 1, e), e end
  return out
end

local function score(a, b)
  local s = 0
  if ends(a, STOP) then s = s + 5 end
  if ends(a, MID) then s = s + 4 end
  if starts(b, HEAD) then s = s + 6 end
  if starts(b, { 'っていう', 'という', '思っ' }) then s = s - 8 end
  if ends(a, { 'も' }) and starts(b, { 'いい' }) then s = s - 8 end
  if ends(a, { '。', '？' }) then s = s + 8 elseif ends(a, { '、' }) then s = s + 4 end
  return s
end

--- 1行を、読みやすい長さの行に分ける
function M.line(t)
  local c = chars(t)
  if #c <= LONG or t:find('https?://') or t:find('](', 1, true) then return { t } end
  local head = t:gsub('^[ \t]+', '')
  if head:find('^%[') or head:find('^!%[') or head:find('^https?:') or head:find('^[|<>`]') or head:find('^%d+[.)] ') or head:find('^[-*+#] ') then return { t } end
  local ja = false
  for _, ch in ipairs(c) do
    local n = cp(ch)
    if (n >= 0x3041 and n <= 0x3093) or (n >= 0x30a1 and n <= 0x30f6) or (n >= 0x4e00 and n <= 0x9fa0) then ja = true break end
  end
  if not ja then return { t } end
  local p = pieces(t, c)
  local size = {}
  for i, x in ipairs(p) do size[i] = #chars(x) end
  local best = { [0] = { 0, 0 } }
  for j = 1, #p do
    best[j] = { -math.huge, j - 1 }
    local n, b = 0, table.concat(p, '', j + 1, math.min(#p, j + 3))
    for i = j - 1, 0, -1 do
      n = n + size[i + 1]
      if n > MAX and i < j - 1 then break end
      local s = best[i][1] - ((n - IDEAL) / 6) ^ 2 - 1
      if j < #p then s = s + score(table.concat(p, '', i + 1, j), b) end
      if s > best[j][1] then best[j] = { s, i } end
    end
  end
  local out, j = {}, #p
  while j > 0 do
    table.insert(out, 1, table.concat(p, '', best[j][2] + 1, j))
    j = best[j][2]
  end
  return out
end

--- 改行した行の間に、空行を入れる。言い出しの言葉の前と、文が終わって何行か続いた所
local function space(l)
  local out, n = { l[1] }, 1
  for i = 2, #l do
    local a = l[i - 1]
    local tail = #chars(table.concat(l, '', i)) < 15
    if (n >= 2 and starts(l[i], HEAD)) or (not tail and ((n >= 3 and (ends(a, STOP) or ends(a, { '。', '？' }))) or (n >= 5 and ends(a, MID)))) then out[#out + 1], n = '', 0 end
    out[#out + 1] = l[i]
    n = n + 1
  end
  return out
end

function M.wrap(text)
  local out = {}
  for _, l in ipairs(vim.split(text, '\n', { plain = true })) do vim.list_extend(out, space(M.line(l))) end
  return table.concat(out, '\n')
end

return M
