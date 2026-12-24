-- nvim -l test/vimdata.lua [write]
-- Vim 版が使う表（autoload/almanote/data.json）を、Neovim 版の表から作る。write が無ければ、同じかを確かめるだけ
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local C, L = require('almanote.colors'), require('almanote.lang')
local colors = {}
for _, n in ipairs(C.NAMES) do
  local g, light = C.groups(n)
  local out = vim.empty_dict()
  for k, c in pairs(g or {}) do
    out[k] = { c[1] or '', c[2] or '', c[3] or '', c[1] and tostring(C.near(c[1])) or '', c[2] and tostring(C.near(c[2])) or '' }
  end
  local own
  if n == 'nvim' then
    own = {}
    for bg, t in pairs(C.OWN) do
      own[bg] = { AlmanotePick = { '', bg == 'dark' and '#363b54' or '#dde3f0', '', '', bg == 'dark' and '237' or '254' } }
      for k, x in pairs(t) do own[bg]['Almanote' .. k] = { x[1], '', x[3] or '', tostring(x[2]), '' } end
    end
  end
  colors[#colors + 1] = { own = own, name = n, light = light or false, groups = out }
end
-- 鍵の順がいつも同じになるように、自分で並べる
local function enc(v)
  if type(v) ~= 'table' then return vim.json.encode(v) end
  if vim.islist(v) and #v > 0 then return '[' .. table.concat(vim.tbl_map(enc, v), ',') .. ']' end
  local o = {}
  for k, x in vim.spairs(v) do o[#o + 1] = vim.json.encode(k) .. ':' .. enc(x) end
  return '{' .. table.concat(o, ',') .. '}'
end
local s = enc({ budoux = require('almanote.budoux_ja'), text = L.TEXT, colors = colors }) .. '\n'
local p = 'autoload/almanote/data.json'
if _G.arg[1] == 'write' then
  local f = assert(io.open(p, 'wb'))
  f:write(s)
  f:close()
end
local f = assert(io.open(p, 'rb'))
assert(f:read('*a') == s, 'data.json が古い。nvim -l test/vimdata.lua write で作り直す')
f:close()
print('Vim 版の表: ok')
