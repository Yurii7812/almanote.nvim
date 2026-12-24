-- 色の見本。vim は端末の色のまま、almanote は専用の色（init.lua）。ほかは背景と文字の色も決める
local M = {}

M.NAMES = { 'vim', 'almanote', 'gruvbox-dark', 'gruvbox-light', 'tokyonight', 'catppuccin-dark', 'catppuccin-light', 'nord', 'dracula', 'solarized-dark', 'solarized-light', 'paper', 'mono-dark', 'mono-light' }

--- 背景 文字 薄い字 選んだ所 下のバー 赤 橙 黄 緑 水 青 紫
local function p(light, s)
  local k, out = { 'bg', 'fg', 'dim', 'sel', 'bar', 'red', 'orange', 'yellow', 'green', 'cyan', 'blue', 'purple' }, { light = light }
  local i = 0
  for c in s:gmatch('%x+') do i = i + 1 out[k[i]] = '#' .. c end
  return out
end
M.PALETTE = {
  ['gruvbox-dark'] = p(false, '282828 ebdbb2 928374 504945 504945 fb4934 fe8019 fabd2f b8bb26 8ec07c 83a598 d3869b'),
  ['gruvbox-light'] = p(true, 'fbf1c7 3c3836 928374 ebdbb2 d5c4a1 9d0006 af3a03 b57614 79740e 427b58 076678 8f3f71'),
  tokyonight = p(false, '1a1b26 c0caf5 656f9c 283457 3b4261 f7768e ff9e64 e0af68 9ece6a 7dcfff 7aa2f7 bb9af7'),
  ['catppuccin-dark'] = p(false, '1e1e2e cdd6f4 7f849c 45475a 45475a f38ba8 fab387 f9e2af a6e3a1 94e2d5 89b4fa cba6f7'),
  ['catppuccin-light'] = p(true, 'eff1f5 4c4f69 8c8fa1 ccd0da ccd0da d20f39 c94f08 a86a10 338022 127a80 1e66f5 8839ef'),
  nord = p(false, '2e3440 d8dee9 7b88a1 434c5e 4c566a d57780 d08770 ebcb8b a3be8c 88c0d0 81a1c1 b48ead'),
  dracula = p(false, '282a36 f8f8f2 7f8cbf 44475a 44475a ff5555 ffb86c f1fa8c 50fa7b 8be9fd bd93f9 ff79c6'),
  ['solarized-dark'] = p(false, '002b36 93a1a1 657b83 0d4350 0d4350 dc322f cb4b16 b58900 859900 2aa198 268bd2 6c71c4'),
  ['solarized-light'] = p(true, 'fdf6e3 586e75 93a1a1 eee8d5 ddd6c1 dc322f cb4b16 9a7500 6f8000 1f8a82 268bd2 6c71c4'),
  paper = p(true, 'f4eee0 3b342b 9a8f7d e4d9c2 d9cdb4 a33b2e a05a1c 86661a 57702b 2f7069 35618e 7a4a80'),
  ['mono-dark'] = p(false, '111111 d0d0d0 777777 333333 3a3a3a ffffff e6e6e6 bdbdbd c8c8c8 dcdcdc d0d0d0 a0a0a0'),
  ['mono-light'] = p(true, 'fafafa 222222 8c8c8c dddddd d0d0d0 000000 111111 555555 333333 222222 2a2a2a 666666'),
}

--- 端末が256色の時に使う、一番近い番号
function M.near(hex)
  local r, g, b = tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16)
  local best, least
  local function try(i, x, y, z)
    local d = (x - r) ^ 2 + (y - g) ^ 2 + (z - b) ^ 2
    if not least or d < least then best, least = i, d end
  end
  local step = { 0, 95, 135, 175, 215, 255 }
  for i = 0, 215 do try(16 + i, step[math.floor(i / 36) + 1], step[math.floor(i / 6) % 6 + 1], step[i % 6 + 1]) end
  for i = 0, 23 do try(232 + i, 8 + i * 10, 8 + i * 10, 8 + i * 10) end
  return best
end

--- 名前 → { 組の名前 = { fg, bg, 飾り } }。vim と almanote は nil
function M.groups(name)
  local c = M.PALETTE[name]
  if not c then return end
  local out = {
    Normal = { c.fg, c.bg }, NormalFloat = { c.fg, c.bg }, StatusLine = { c.fg, c.bar }, StatusLineNC = { c.dim, c.bar },
    Visual = { nil, c.sel }, EndOfBuffer = { c.dim }, NonText = { c.dim }, WinSeparator = { c.dim }, VertSplit = { c.dim, c.bg }, Folded = { c.dim, c.bg },
    Search = { c.bg, c.yellow }, CurSearch = { c.bg, c.orange }, IncSearch = { c.bg, c.orange }, MatchParen = { nil, c.sel, 'bold' },
    ErrorMsg = { c.red, c.bg, 'bold' }, WarningMsg = { c.orange }, MoreMsg = { c.green }, Question = { c.green }, ModeMsg = { c.fg, nil, 'bold' },
    Pmenu = { c.fg, c.bar }, PmenuSel = { c.bg, c.blue },
    AlmanoteH1 = { c.orange, nil, 'bold' }, AlmanoteH2 = { c.cyan, nil, 'bold' }, AlmanoteH3 = { c.green, nil, 'bold' }, AlmanoteRule = { c.purple },
    AlmanoteB1 = { c.red, nil, 'bold' }, AlmanoteB2 = { c.blue, nil, 'bold' }, AlmanoteB3 = { c.green, nil, 'bold' }, AlmanoteB4 = { c.orange, nil, 'bold' },
    AlmanoteLink = { c.cyan, nil, 'underline' }, AlmanoteQuote = { c.yellow, nil, 'italic' }, AlmanoteCode = { c.orange }, AlmanoteBold = { c.fg, nil, 'bold' },
    AlmanoteDim = { c.dim }, AlmanoteHit = { c.red, nil, 'bold' }, AlmanoteLabel = { c.blue }, AlmanotePrompt = { c.blue, nil, 'bold' }, AlmanoteInfo = { c.yellow },
    AlmanotePointer = { c.red }, AlmanoteBorder = { c.dim }, AlmanotePick = { nil, c.sel },
  }
  return out, c.light
end

return M
