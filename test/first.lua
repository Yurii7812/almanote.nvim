-- nvim -l test/first.lua
-- 初めての起動（言葉 → vault → 練習）を、中の Neovim を操作して最後まで試す。実物の vault は使わない
local fn = vim.fn
local root, src = vim.fs.normalize(fn.tempname()), vim.fs.normalize(fn.getcwd())
fn.mkdir(root, 'p')
local env = { NVIM_APPNAME = 'almanote', ALMANOTE_NO_IME = '1', LANG = 'C', LC_ALL = '' }
for _, k in ipairs({ 'CONFIG', 'DATA', 'STATE', 'CACHE' }) do env['XDG_' .. k .. '_HOME'] = root .. '/' .. k end
local ch
local function call(name, ...) return vim.rpcrequest(ch, 'nvim_' .. name, ...) end
local function lua(s) return call('exec_lua', s, {}) end
local function open()
  ch = fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', src .. '/init.lua' }, { rpc = true, env = env })
end
local function until_(what, f)
  assert(vim.wait(15000, function()
    local m = call('get_mode')
    return not m.blocking and f() or false
  end, 50), what)
end
local function keys(k)
  vim.wait(300)
  call('input', k)
end
--- 練習の窓に出ている「3/10」の番号
local function at(n)
  until_('練習 ' .. n, function()
    return lua([[for _, w in ipairs(vim.api.nvim_list_wins()) do local t = vim.api.nvim_win_get_config(w).title
      if t then for _, c in ipairs(t) do local n = c[1]:match('(%d+)/10') if n then return tonumber(n) end end end end]]) == n
  end)
end
local vault = root .. '/ノート'

open()
vim.wait(1500)
call('input', '1') -- 日本語
vim.wait(700)
call('input', '<C-u>' .. vault .. '<CR>')
vim.wait(700)
call('input', '<CR>') -- 練習する
at(1)
assert(lua("return require('almanote').dir"):find('tutorial', 1, true))
keys('きょうは雪<CR>お茶をのんだ') at(2)
keys('<Esc>') at(3)
keys('i') at(4)
keys('<Esc>gm') at(5)
keys('雪とお茶') at(6)
keys('<C-q>') at(7)
keys('<Esc>gu') at(8)
keys('gm')
vim.wait(500)
keys('寒い日は温かく') at(9)
keys('<C-q>')
vim.wait(300)
keys('<Esc>gj') at(10)
local practice = lua("return require('almanote').dir")
keys('<CR>')
vim.wait(1500)
call('input', '2') -- AI とつなぐのは、あとで
until_('自分の vault に戻る', function() return lua("return require('almanote').dir") == vault end)
vim.wait(500)
assert(fn.isdirectory(practice) == 0, '練習のノートが残っている')
assert(#fn.glob(vault .. '/*', true, true) == 0, '自分の vault に練習の中身が混ざった')
assert(lua("return vim.api.nvim_buf_get_name(0)"):gsub('\\', '/'):find(vault, 1, true))
keys('ほんもの')
keys('<Esc>')
until_('保存', function() return fn.filereadable(vault .. '/' .. os.date('%Y-%m-%d') .. '.md') == 1 end)
-- 練習で一度作った週も、自分の vault にちゃんと作られる
until_('親', function() return fn.filereadable(vault .. '/index.md') == 1 end)
assert(lua("return require('almanote.settings').load().lang") == 'ja')
-- 設定の画面からもう一度。Ctrl+C でやめられる
lua("require('almanote.tutorial').start()")
at(1)
keys('<C-c>')
until_('やめる', function() return lua("return require('almanote').dir") == vault end)
fn.jobstop(ch)
vim.wait(500)
-- 2回目の起動では、何も聞かずに今日が開く
open()
until_('今日が開く', function() return lua("return vim.api.nvim_buf_get_name(0)"):find(os.date('%Y-%m-%d'), 1, true) ~= nil end)
fn.jobstop(ch)
vim.wait(300)
fn.delete(root, 'rf')
print('初めての起動: ok')
