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

-- 設定は gH で変える。手で書くなら ~/.config/almanote/config.lua（無くてもよい）: return { lines = 30 }
-- vault（置き場所）は初めての起動で決める。設定に dir があれば、そちらを使う
local conf, err = require('almanote.settings').load()
local lang = require('almanote.lang')
lang.set(conf.lang)
if err then vim.schedule(function() vim.notify('almanote: ' .. lang.t('設定を読めませんでした: ') .. err, vim.log.levels.ERROR) end) end
local almanote, vault = require('almanote'), require('almanote.vault')
local fixed = conf.dir ~= nil or vim.env.ALMANOTE_DIR ~= nil
local dir, missing = vault.find(conf)
conf.dir = dir or vault.legacy() or vault.DEFAULT
almanote.setup(conf)
almanote.fixed_dir = fixed

-- gj は「今日」に使うので、折り返した行の中の上下は j / k でできるようにする
for _, key in ipairs({ 'j', 'k' }) do
  vim.keymap.set({ 'n', 'x' }, key, function() return vim.v.count == 0 and 'g' .. key or key end, { expr = true })
end
-- 矢印も同じ（書いている途中でも）。候補の一覧が出ている時は、そちらを選ぶ
for key, to in pairs({ ['<Up>'] = 'gk', ['<Down>'] = 'gj' }) do
  vim.keymap.set({ 'n', 'x' }, key, to)
  vim.keymap.set('i', key, function() return vim.fn.pumvisible() == 1 and key or '<C-o>' .. to end, { expr = true })
end

almanote.bar()

vim.api.nvim_create_autocmd('VimEnter', { once = true, nested = true, callback = function()
  if vim.fn.argc() > 0 then return end
  local change, practice = vim.env.ALMANOTE_CHOOSE == '1', vim.env.ALMANOTE_TUTORIAL == '1'
  local msg
  local first = not dir and not missing and not vault.legacy() -- 初めての起動
  local settings = require('almanote.settings')
  if first and not settings.chosen('lang') then
    local code = require('almanote.menu').lang()
    if not code then return vim.cmd('qa!') end
    settings.save(almanote.config, 'lang', code)
    lang.set(code)
    almanote.bar()
  end
  if change and fixed then
    msg = lang.t('vault は設定（config.lua の dir か ALMANOTE_DIR）で決めてあります。そちらを変えてください')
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
  local toc = require('almanote.weeks').toc(almanote.dir) -- 前の形の目次を新しい形に
  msg = toc and (msg and msg .. ' / ' .. toc or toc) or msg
  if first then practice = require('almanote.tutorial').offer() end
  almanote.today()
  almanote.web()
  if practice then return require('almanote.tutorial').start() end
  if msg then
    -- 1行に収める（はみ出すと Enter を求められて止まる）
    msg = 'almanote: ' .. msg
    while vim.fn.strdisplaywidth(msg) > vim.o.columns - 14 do msg = vim.fn.strcharpart(msg, 0, vim.fn.strchars(msg) - 2) .. '…' end
    vim.schedule(function() vim.notify(msg) end)
   end
end })
-- 端末では Ctrl+Alt+Space（音声入力の Handy のキーなど）が空白のように届くので、何もしない
vim.keymap.set({ 'n', 'x', 'i', 'c', 't' }, '<M-C-Space>', '<Nop>')
