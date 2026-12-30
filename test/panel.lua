-- nvim --headless -u NONE -l test/panel.lua
-- 設定（gT）を開き、全部の項目を左右に動かして、元に戻るか
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.ALMANOTE_NO_IME = '1'
local root = vim.fn.tempname()
-- スマホ（USB）の道具は偽物を置く
vim.fn.mkdir(root .. '/bin', 'p')
vim.fn.writefile({ '#!/bin/sh', 'echo "fake ${1:-sync} $ALMANOTE_DIR"' }, root .. '/bin/almanote-usb')
vim.fn.setfperm(root .. '/bin/almanote-usb', 'rwxr-xr-x')
vim.env.PATH = root .. '/bin:' .. vim.env.PATH
vim.env.XDG_CONFIG_HOME = root .. '/config'
vim.o.lines, vim.o.columns = 40, 110
local api, settings, M = vim.api, require('almanote.settings'), require('almanote')
vim.fn.mkdir(root .. '/v', 'p')
M.setup(vim.tbl_extend('force', settings.load(), { dir = root .. '/v' }))
M.web = function() end -- 外への入口は開かない
M.today()
vim.cmd('stopinsert')
local function key(k) api.nvim_feedkeys(api.nvim_replace_termcodes(k, true, false, true), 'xt', false) end
for _, code in ipairs({ 'ja', 'en', 'ru' }) do
  require('almanote.lang').set(code)
  M.settings()
  local win = api.nvim_get_current_win()
  assert(api.nvim_win_get_config(win).relative == 'editor')
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
  assert(text:find('vim', 1, true) and not text:find('nil', 1, true), text)
  local n = 0
  for i, it in ipairs(settings.ITEMS) do
    if it.key and it.key ~= 'font' and it.key ~= 'lang' then
      n = n + 1
      while api.nvim_win_get_cursor(0)[1] > i do key('k') end -- 前に閉じた所から始まる
      while api.nvim_win_get_cursor(0)[1] < i do key('j') end
      assert(api.nvim_win_get_cursor(0)[1] == i, it.key)
      local k = it.key == 'wrap' and 'breaks' or it.key -- この行の ←→ は種類（Space がオン・オフ）
      local was = settings.get(M.config, k)
      local go, back = 'l', 'h'
      if was == (it.range or {})[2] then go, back = 'h', 'l' end
      key(go)
      assert(settings.get(M.config, k) ~= was, it.key .. ' が変わらない')
      key(back)
      assert(vim.deep_equal(settings.get(M.config, k), was), it.key .. ' が戻らない')
      assert(vim.v.errmsg == '', vim.v.errmsg)
    end
  end
  assert(n >= 14, n)
  key('<Esc>')
  assert(not api.nvim_win_is_valid(win))
end
-- 色の一覧：動かすとその場で変わり、Esc で戻り、Enter で覚える
local at
for i, it in ipairs(settings.ITEMS) do if it.key == 'colors' then at = i end end
local function bg() local h = api.nvim_get_hl(0, { name = 'Normal' }) return h.bg and ('#%06x'):format(h.bg) end
local function list()
  M.settings()
  while api.nvim_win_get_cursor(0)[1] > at do key('k') end
  while api.nvim_win_get_cursor(0)[1] < at do key('j') end
  key('<CR>')
end
local C = require('almanote.colors')
local function names() return table.concat(C.NAMES, ' ') end
local sorted = vim.deepcopy(C.NAMES)
table.sort(sorted)
assert(names() == table.concat(sorted, ' ') and #C.NAMES == 14)
local first = vim.fn.index(C.NAMES, 'vim') + 1
list()
assert(api.nvim_buf_line_count(0) == #C.NAMES and api.nvim_win_get_cursor(0)[1] == first)
for i = 1, #C.NAMES - 1 do
  key('j')
  local n = C.NAMES[(first - 1 + i) % #C.NAMES + 1]
  assert(M.config.colors == n)
  if C.PALETTE[n] then
    assert(bg() == C.PALETTE[n].bg, n)
    assert(vim.o.background == (C.PALETTE[n].light and 'light' or 'dark'))
  end
end
key('<Esc>') -- やめる。設定に戻る
assert(M.config.colors == 'vim' and bg() == nil and vim.o.background == 'dark')
key('<Esc>')
assert(settings.load().colors == 'vim')
list()
key('j<CR>') -- 一番下の次は、一番上
key('<Esc>')
assert(settings.load().colors == C.NAMES[1] and bg() == C.PALETTE[C.NAMES[1]].bg)
settings.save(M.config, 'colors', 'almanote') -- 前の名前で覚えていた分
assert(settings.load().colors == 'nvim')
assert(vim.v.errmsg == '', vim.v.errmsg)
-- AI（MCP）を使わない：AI の項目が隠れ、AI からは何もできない
settings.save(M.config, 'ai', false)
M.settings()
local off = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
require('almanote.lang').set('ja')
assert(not off:find('MCP で', 1, true))
key('<Esc>')
local mcp = require('almanote.mcp').new({ dir = root .. '/v', state = root .. '/s.json', today = function() return '2026-12-22' end, conf = function() return M.config end })
assert(#mcp.rpc({ id = 1, method = 'tools/list' }).result.tools == 0)
assert(mcp.rpc({ id = 2, method = 'tools/call', params = { name = 'read_journal' } }).result.isError)
assert(mcp.rpc({ id = 3, method = 'initialize' }).result.instructions:find('オフ', 1, true))
settings.save(M.config, 'ai', true)

-- スマホ（USB）：開くと状態を聞き、Enter で合わせる
require('almanote.lang').set('ja')
require('almanote.usb').open(root .. '/v', function() end)
local function shows(x) return vim.wait(3000, function() return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n'):find(x, 1, true) ~= nil end) end
assert(shows('fake status ' .. root .. '/v'), 'status')
key('<CR>')
assert(shows('fake sync ' .. root .. '/v'), 'sync')
key('<Esc>')
vim.fn.delete(root, 'rf')

print('設定: ok')
os.exit(0)
