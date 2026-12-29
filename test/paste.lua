-- 長い文を貼った時の改行。画面なしの Neovim を本当に動かして確かめる（gm.lua と同じ形）
--   nvim -l test/paste.lua
local here = vim.fn.getcwd()
local T = vim.fn.tempname()
for _, d in ipairs({ 'v', 'c', 'd', 's', 'k' }) do vim.fn.mkdir(T .. '/' .. d, 'p') end
local n = vim.fn.jobstart({ vim.v.progpath, '--headless', '--embed', '-u', here .. '/init.lua', '--cmd', 'set rtp^=' .. here }, { rpc = true, env = {
  HOME = T, XDG_CONFIG_HOME = T .. '/c', XDG_DATA_HOME = T .. '/d', XDG_STATE_HOME = T .. '/s', XDG_CACHE_HOME = T .. '/k', NVIM_APPNAME = 'almanote', ALMANOTE_DIR = T .. '/v', ALMANOTE_NO_IME = '1' } })
vim.rpcrequest(n, 'nvim_ui_attach', 100, 40, {})
vim.wait(1500)
local function lua(s, ...) return vim.rpcrequest(n, 'nvim_exec_lua', s, { ... }) end
local function keys(k) vim.rpcrequest(n, 'nvim_input', k) vim.wait(200) end
local function body()
  local l = lua('return vim.api.nvim_buf_get_lines(0, 0, -1, false)')
  for i, x in ipairs(l) do if x == '# ジャーナル' then return (vim.trim(table.concat(vim.list_slice(l, i + 1), '\n')):gsub('^%-%-%-\n\n', '', 1)) end end
end
local function ruled() return lua('return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\\n")'):find('# ジャーナル\n\n---\n\nうーん', 1, true) end
local function eq(a, b) if a ~= b then error(('\n--- 出た\n%s\n--- 欲しい\n%s'):format(a, b), 2) end end
package.path = here .. '/lua/?.lua;' .. package.path
local long = 'うーん傘どうしよう降るかもって言ってたけど今は晴れてるしどうしようかなでもまあ荷物になるくらいなら濡れてもいいかそういえばりんごが安かった'
local want = require('almanote.wrap').wrap(long)
assert(want:find('\n\n') and want:gsub('\n', '') == long)
local function fresh()
  keys('<Esc>')
  lua([[local l = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    for i, x in ipairs(l) do if x == '# ジャーナル' then vim.api.nvim_buf_set_lines(0, i, -1, false, { '', '' }) end end
    vim.cmd('normal! G')]])
  keys('i')
end
-- 端末の貼り付け
fresh()
vim.rpcrequest(n, 'nvim_paste', long, false, -1)
eq(body(), want)
keys('続き')
eq(body(), want .. '続き')
keys('<Esc>u')
eq(body(), want)
keys('u')
eq(body(), long) -- u で、貼ったままの1行に戻る
assert(ruled())
-- 分けて届いた時
fresh()
vim.rpcrequest(n, 'nvim_paste', long:sub(1, 60), false, 1)
vim.rpcrequest(n, 'nvim_paste', long:sub(61, 90), false, 2)
vim.rpcrequest(n, 'nvim_paste', long:sub(91), false, 3)
eq(body(), want)
-- ノーマルモードで、分けて届いた時も
fresh()
keys('<Esc>')
vim.rpcrequest(n, 'nvim_paste', long:sub(1, 60), false, 1)
vim.rpcrequest(n, 'nvim_paste', long:sub(61, 90), false, 2)
vim.rpcrequest(n, 'nvim_paste', long:sub(91), false, 3)
eq(body(), want)
-- Ctrl+V（Handy など）。書きかけの行の途中でも
lua([[local t = ... vim.fn.getreg = (function(f) return function(r, ...) if r == '+' then return t end return f(r, ...) end end)(vim.fn.getreg)]], long)
fresh()
keys('えっと、')
lua([[package.loaded['almanote.media'].from_clipboard = function() end]])
keys('<C-v>')
eq(body(), 'えっと、' .. want)
-- 短い文・箇条書きの中・設定がオフの時は、そのまま
fresh()
vim.rpcrequest(n, 'nvim_paste', '短い文', false, -1)
eq(body(), '短い文')
fresh()
keys('- ')
vim.rpcrequest(n, 'nvim_paste', long, false, -1)
eq(body(), '- ' .. long)
lua([[require('almanote').config.wrap = false]])
fresh()
vim.rpcrequest(n, 'nvim_paste', long, false, -1)
eq(body(), long)
vim.fn.jobstop(n)
print('貼り付け: ok')
os.exit(0)
