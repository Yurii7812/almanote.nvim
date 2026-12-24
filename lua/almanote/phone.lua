-- 画面版でスマホとつないであれば、Neovim を開いている間も合わせる。受け口は画面版のもの（窓は出ない）。
-- つないでいなければ、向こうがすぐ終わる。Neovim が終わると、標準入力が閉じて終わる
local M = {}

function M.start()
  if vim.fn.has('win32') == 1 or #vim.api.nvim_list_uis() == 0 then return end
  local cmd = vim.fn.exepath('almanote-app')
  if cmd == '' then cmd = vim.fn.expand('~/.local/bin/almanote-app') end
  local f = io.open(cmd)
  if not f then return end
  -- 前の版の画面版は --sync を知らず、窓が開いてしまう
  local ok = (f:read(4096) or ''):find('--sync', 1, true)
  f:close()
  if ok then pcall(vim.fn.jobstart, { cmd, '--sync' }, { detach = true }) end
end

return M
