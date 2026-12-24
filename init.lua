-- almanote コマンドの入口。普段の Neovim とは別の、専用の環境で動かす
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

-- 設定は ~/.config/almanote/config.lua（無くてもよい）: return { lines = 30 }
-- vault（置き場所）は初めての起動で決める。設定に dir があれば、そちらを使う
local file, conf = vim.fn.stdpath('config') .. '/config.lua', {}
if vim.uv.fs_stat(file) then
  local ok, r = pcall(dofile, file)
  if ok and type(r) == 'table' then conf = r
  else vim.schedule(function() vim.notify('almanote: 設定を読めませんでした: ' .. tostring(r), vim.log.levels.ERROR) end) end
end
local almanote, vault = require('almanote'), require('almanote.vault')
local fixed = conf.dir ~= nil or vim.env.ALMANOTE_DIR ~= nil
local dir, missing = vault.find(conf)
conf.dir = dir or vault.legacy() or vault.DEFAULT
almanote.setup(conf)

-- gj は「今日」に使うので、折り返した行の中の上下は j / k でできるようにする
for _, key in ipairs({ 'j', 'k' }) do
  vim.keymap.set({ 'n', 'x' }, key, function() return vim.v.count == 0 and 'g' .. key or key end, { expr = true })
end

local k = almanote.config.keys
o.statusline = (' %%{expand("%%:t:r")}%%{%%v:lua.require\'almanote\'.hint()%%}%%<%%=%s 今日  %s 書く  %s 上  %s/%s 前後  %s index  %s 検索  %s リンク '):format(k.today, k.write, k.up, k.prev, k.next, k.top, k.search, k.block)

vim.api.nvim_create_autocmd('VimEnter', { once = true, nested = true, callback = function()
  if vim.fn.argc() > 0 then return end
  local change = vim.env.ALMANOTE_CHOOSE == '1'
  local msg
  if change and fixed then
    msg = 'vault は設定（config.lua の dir か ALMANOTE_DIR）で決めてあります。そちらを変えてください'
  elseif change or not dir or not fixed and vault.renamed(dir) then
    local to, text = vault.choose({ now = dir, missing = missing, old = not change and dir or nil })
    if not to and not dir then return vim.cmd('qa!') end
    if to then
      almanote.set_dir(to)
      msg = text
    end
  end
  local moved = require('almanote.weeks').migrate(almanote.dir)
  msg = moved and (msg and msg .. ' / ' .. moved or moved) or msg
  almanote.today()
  if msg then
    -- 1行に収める（はみ出すと Enter を求められて止まる）
    msg = 'almanote: ' .. msg
    while vim.fn.strdisplaywidth(msg) > vim.o.columns - 14 do msg = vim.fn.strcharpart(msg, 0, vim.fn.strchars(msg) - 2) .. '…' end
    vim.schedule(function() vim.notify(msg) end)
   end
end })
