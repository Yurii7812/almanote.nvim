-- almalog コマンドの入口。普段の Neovim とは別の、専用の環境で動かす
vim.go.loadplugins = false
vim.g.did_load_filetypes = 1
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
vim.opt.runtimepath:prepend(root)
vim.g.mapleader = ' '

local o = vim.o
o.termguicolors = vim.env.COLORTERM ~= nil
o.swapfile, o.undofile = false, true
o.ignorecase, o.smartcase = true, true
o.clipboard = 'unnamedplus'
o.laststatus = 3
o.autoread = true
o.expandtab, o.shiftwidth, o.tabstop = true, 2, 2
o.showmode = true

-- 設定は ~/.config/almalog/config.lua（無くてもよい）: return { dir = '~/almalog', lines = 30 }
local file, conf = vim.fn.stdpath('config') .. '/config.lua', {}
if vim.uv.fs_stat(file) then
  local ok, r = pcall(dofile, file)
  if ok and type(r) == 'table' then conf = r
  else vim.schedule(function() vim.notify('almalog: 設定を読めませんでした: ' .. tostring(r), vim.log.levels.ERROR) end) end
end
local almalog = require('almalog')
almalog.setup(conf)

-- gj は「今日」に使うので、折り返した行の中の上下は j / k でできるようにする
for _, key in ipairs({ 'j', 'k' }) do
  vim.keymap.set({ 'n', 'x' }, key, function() return vim.v.count == 0 and 'g' .. key or key end, { expr = true })
end

local k = almalog.config.keys
o.statusline = (' %%{expand("%%:t:r")}%%{%%v:lua.require\'almalog\'.hint()%%}%%<%%=%s 今日  %s 書く  %s 上  %s/%s 前後  %s 年  %s 検索  %s リンク '):format(k.today, k.write, k.up, k.prev, k.next, k.top, k.search, k.block)

vim.api.nvim_create_autocmd('VimEnter', { once = true, nested = true, callback = function()
  if vim.fn.argc() == 0 then almalog.today() end
end })
