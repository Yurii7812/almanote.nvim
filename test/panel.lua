-- nvim --headless -u NONE -l test/panel.lua
-- 設定（gH）を開き、全部の項目を左右に動かして、元に戻るか
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.ALMANOTE_NO_IME = '1'
local root = vim.fn.tempname()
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
      local was = settings.get(M.config, it.key)
      local go, back = 'l', 'h'
      if was == (it.range or {})[2] then go, back = 'h', 'l' end
      key(go)
      assert(settings.get(M.config, it.key) ~= was, it.key .. ' が変わらない')
      key(back)
      assert(vim.deep_equal(settings.get(M.config, it.key), was), it.key .. ' が戻らない')
      assert(vim.v.errmsg == '', vim.v.errmsg)
    end
  end
  assert(n >= 14, n)
  key('<Esc>')
  assert(not api.nvim_win_is_valid(win))
end
vim.fn.delete(root, 'rf')
print('設定: ok')
os.exit(0)
