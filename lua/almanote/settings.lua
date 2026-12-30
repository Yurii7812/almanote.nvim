-- 設定。初めの値 ＜ ~/.config/almanote/config.lua（手で書く） ＜ settings.json（gT で変えたもの）
local M = {}
local fn, uv = vim.fn, vim.uv

M.DEFAULT = {
  lang = 'ja', -- 画面の言葉。ja・en・ru
  colors = 'vim', -- 色。vim は端末の色のまま。ほかは lua/almanote/colors.lua の名前
  font = 0, -- 文字の大きさ。0 なら端末のまま（変えられるのは Konsole・kitty・Alacritty）
  lines = 30, -- 何行ごとに区切るか
  write_at = 0.75, -- 書いている行を、画面の上からどのくらいの所に置くか（1 なら Vim の普通の動き）
  show_time = false, -- 行の先頭に、書いた時刻を出すか（gt の小さい窓で切り替え）
  left = 0.6, -- 書く画面（gm）の左の幅。0.5 で半分ずつ
  wrap = true, -- 長い文（音声入力など）を貼った時、句読点と改行・空行を入れるか（句読点は道具がある時）
  breaks = true, -- wrap の時、改行・空行も入れるか。false なら句読点だけ
  links = true, -- URL を貼った時、ページのタイトルとサムネイルを取ってくるか
  thumb = 12, -- サムネイルの高さ（行）
  image_width = 0.5, -- 画像を、窓の幅のどのくらいで出すか
  arrows = true, -- Ctrl＋矢印で、上下の階層・前後の日付へ動く（gt で切り替え）
  ime = true, -- ノーマルモードに戻ったら日本語入力を切る
  ai = true, -- AI（MCP）を使うか。false なら、外の AI からは何も読めず・書けず、入口も開かない
  web = false, -- 開いている間、外の AI（スマホなど）からの入口も開いておくか
  mcp = { read = true, add = true, fix = true, attach = true }, -- AI に許すこと
}

--- gT で変えられるもの。range は { 小さい方, 大きい方, 一押しの幅 }
M.ITEMS = {
  { section = '表示' },
  { key = 'lang', label = '言語', choices = { 'ja', 'en', 'ru' }, help = '画面の言葉。ノートの中身は書き換わりません' },
  { key = 'colors', label = '色', choices = require('almanote.colors').NAMES, list = true, help = 'Enter で一覧から選ぶ。vim は端末の色のまま、ほかは背景と文字の色も変わる' },
  { key = 'font', label = '文字の大きさ', range = { 8, 40, 1 }, from = 12, help = '←→ で変え、0 で端末のままに戻す。almanote を閉じると、端末の大きさも元に戻ります' },
  { key = 'left', label = '書く画面の左の幅', range = { 0.3, 0.8, 0.05 }, percent = true, help = 'gm の左の窓の幅' },
  { key = 'write_at', label = '書いている行の高さ', range = { 0.3, 1, 0.05 }, percent = true, help = '画面の上からどのくらいの所で書くか。100% で一番下' },
  { key = 'show_time', label = '書いた時刻', help = '行の先頭に時刻を出す。gt の小さい窓でも切り替えられます' },
  { key = 'image_width', label = '画像の幅', range = { 0.2, 1, 0.1 }, percent = true, help = '窓の幅のどのくらいで画像を出すか' },
  { key = 'thumb', label = 'サムネイルの高さ', range = { 4, 30, 2 }, help = 'ページの URL を貼った時のサムネイルの行数' },
  { section = '書く' },
  { key = 'lines', label = '1ブロックの行数', range = { 10, 100, 5 }, help = 'gr や AI がリンクする時の区切りです。gm では、見えている範囲が1ブロックになります' },
  { key = 'ime', label = '日本語入力を自動で切る', help = 'ノーマルモードに戻った時に、日本語入力を切る' },
  { key = 'wrap', label = '句読点と改行', help = 'Space でオン・オフ、←→ で「句読点」と「句読点・改行」。ジャーナルに長い文を貼ると（音声入力など）、、。？を足して、読みやすい所に空行を入れる。u で元に戻る。初めてオンにすると句読点の道具を入れる（約200MB）' },
  { key = 'links', label = 'URL のタイトルを取ってくる', help = 'URL を貼ると、そのページへアクセスして、タイトルとサムネイルを付ける' },
  { section = '場所' },
  { act = 'usb', label = 'スマホ（USB）', help = 'Enter で、USB でつないだスマホ（almanote lite）と合わせる' },
  { act = 'vault', label = 'vault', help = 'Enter で、書いたものを置くフォルダを変える' },
  { section = 'AI（MCP）' },
  { key = 'ai', label = 'AI（MCP）を使う', help = 'オフにすると、AI からは何もできません。入口も開かず、下の AI の設定も隠れます' },
  { act = 'connect', label = 'AI とつなぐ', help = 'Enter で、スマホやブラウザの AI（Claude など）とつなぐ。初めてなら、用意から案内します' },
  { key = 'web', label = '開いている間つないでおく', help = 'almanote を開くだけで、外の AI から使えるようにする' },
  { act = 'manual', label = '書き方のマニュアル', help = 'Enter で開いて書き換える。AI は入れる前に必ずこれを読みます' },
  { key = 'mcp.read', label = '読む・探す', help = 'AI がノートを読んだり、言葉で探したりする。オフなら、AI は書き込むだけで、中身は読めません' },
  { key = 'mcp.add', label = '入れる', help = 'AI が話した言葉を今日のジャーナルに足す' },
  { key = 'mcp.fix', label = '直す・取り消す', help = 'AI が、自分で入れた言葉を直したり、最後に入れた話を整え直したり、取り消したりする' },
  { key = 'mcp.attach', label = '添付', help = 'AI が画像や資料を今日のジャーナルに付ける' },
  { section = '使い方' },
  { act = 'tutorial', label = '練習', help = 'Enter で、練習用のノートを使って一通りやってみる（5分くらい）' },
}

--- gt で切り替えるもの（書いている間に、よく切り替えるもの）
M.QUICK = {
  { key = 'arrows', label = 'Ctrl＋矢印で移動' },
  { key = 'wrap', label = '句読点と改行' },
  { key = 'show_time', label = '書いた時刻' },
}

local function file() return fn.stdpath('config') .. '/settings.json' end

function M.get(conf, key)
  for k in key:gmatch('[^.]+') do
    if type(conf) ~= 'table' then return end
    conf = conf[k]
  end
  return conf
end

local function put(t, key, v)
  local a, b = key:match('^(.-)%.(.+)$')
  if a then
    t[a] = type(t[a]) == 'table' and t[a] or {}
    t[a][b] = v
  else t[key] = v end
end

--- その項目に入れてよい値か
local function fits(it, v)
  if it.choices then return vim.list_contains(it.choices, v) end
  if it.from and v == 0 then return true end
  if it.range then return type(v) == 'number' and v >= it.range[1] and v <= it.range[2] end
  return type(v) == 'boolean'
end

--- 覚えた値。読めない時は、AI に「読む」を許さない（オフにしていたかもしれないので）
local function saved()
  local shut = { mcp = { read = false } }
  local f = io.open(file(), 'r')
  if not f then return uv.fs_stat(file()) and shut or {} end
  local ok, t = pcall(vim.json.decode, f:read('*a'))
  f:close()
  return ok and type(t) == 'table' and t or shut
end

--- 今の設定と、config.lua を読めなかった時の理由。キーなど gT に無いものも入る
function M.load()
  local conf, err = {}, nil
  local p = fn.stdpath('config') .. '/config.lua'
  if uv.fs_stat(p) then
    local ok, r = pcall(dofile, p)
    if ok and type(r) == 'table' then conf = r else err = tostring(r) end
  end
  if type(conf.mcp) ~= 'table' then conf.mcp = nil end
  conf = vim.tbl_deep_extend('force', M.DEFAULT, conf)
  local s = saved()
  for _, t in ipairs({ conf, s }) do if t.colors == 'almanote' then t.colors = 'nvim' end end -- 前の名前
  if err then conf.mcp.read = false end -- config.lua でオフにしていたかもしれない
  for _, it in ipairs(vim.list_extend(vim.list_extend(vim.list_slice(M.ITEMS), M.QUICK), { { key = 'breaks' } })) do
    if it.key then
      local v = M.get(s, it.key)
      if it.key == 'mcp.read' and v ~= nil and type(v) ~= 'boolean' then v = false end
      if fits(it, v) then put(conf, it.key, v) end
      if type(M.get(conf, it.key)) ~= type(M.get(M.DEFAULT, it.key)) then put(conf, it.key, M.get(M.DEFAULT, it.key)) end
    end
  end
  return conf, err
end

--- gT で変えた値を覚える
function M.save(conf, key, v)
  put(conf, key, v)
  local s = saved()
  put(s, key, v)
  if key == 'wrap' and v == true then require('almanote.punct').ensure() end
  require('almanote.tree').write(file(), vim.json.encode(s) .. '\n')
end

--- gT か config.lua で、もう決めてあるか
function M.chosen(key)
  if M.get(saved(), key) ~= nil then return true end
  local ok, r = pcall(dofile, fn.stdpath('config') .. '/config.lua')
  return ok and type(r) == 'table' and M.get(r, key) ~= nil
end

--- 「句読点と改行」の行で変える物。side は ←→（オンなら種類、オフならまずオン）。無ければオン・オフ
function M.punct(conf, side)
  if side and conf.wrap then return 'breaks', not conf.breaks end
  return 'wrap', not conf.wrap
end

--- 次（前）の値
function M.step(it, v, dir)
  if it.choices then
    for i, c in ipairs(it.choices) do if c == v then return it.choices[(i - 1 + dir) % #it.choices + 1] end end
    return it.choices[1]
  end
  if it.from and v == 0 then return dir > 0 and it.from or 0 end -- 0 は「決めない」
  if it.from and v + dir * it.range[3] < it.range[1] then return 0 end
  if it.range then
    local n = math.floor((v + dir * it.range[3]) * 100 + 0.5) / 100
    return math.min(it.range[2], math.max(it.range[1], n))
  end
  return not v
end

return M
