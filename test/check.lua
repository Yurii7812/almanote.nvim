-- nvim -l test/check.lua : gc と Space のチェックボックス
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
vim.fn.writefile({ '# 2026年12月 第5週', '[12月](2026-12.md)', '', '# [12-31](2026-12-31.md)', 'りんごを買う', '- 傘', '  - 長靴', '', '' }, dir .. '/2026-12-w5.md')
local a = require('almanote')
a.setup({ dir = dir, ime = false })
local api = vim.api
local function eq(x, y) assert(vim.deep_equal(x, y), vim.inspect(x) .. ' ≠ ' .. vim.inspect(y)) end
local function key(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function at(a_, b) return api.nvim_buf_get_lines(0, a_ - 1, b or a_, false) end
a._edit(dir .. '/2026-12-w5.md')
api.nvim_win_set_cursor(0, { 5, 0 })
key('gc') eq(at(5), { '- [ ] りんごを買う' })
key('<Space>') eq(at(5), { '- [x] りんごを買う' })
key('<Space>') eq(at(5), { '- [ ] りんごを買う' })
key('gc') eq(at(5), { '- りんごを買う' })
key('0') key('<Space>') eq({ at(5)[1], api.nvim_win_get_cursor(0)[2] }, { '- りんごを買う', 1 }) -- ほかの行の Space は今までどおり
api.nvim_win_set_cursor(0, { 4, 0 })
key('gc') eq(at(4), { '# [12-31](2026-12-31.md)' })
key('Vjjjgc') eq(at(4, 7), { '# [12-31](2026-12-31.md)', '- [ ] りんごを買う', '- [ ] 傘', '  - [ ] 長靴' })
api.nvim_win_set_cursor(0, { 5, 0 })
key('Vjjgc') eq(at(5, 7), { '- りんごを買う', '- 傘', '  - 長靴' })
api.nvim_win_set_cursor(0, { 8, 0 })
key('gcぱん<Esc>') eq(at(8), { '- [ ] ぱん' })
api.nvim_buf_set_lines(0, 0, -1, false, { '# 見出し', '', '----', '', '<a id="1"></a>', '一つ目', '二行目', '', '---', '', '次の話' })
for _, row in ipairs({ 6, 7, 3 }) do
  vim.fn.setreg('"', '')
  api.nvim_win_set_cursor(0, { row, 0 })
  key('gb') eq(vim.fn.getreg('"'), '一つ目\n二行目')
end
api.nvim_win_set_cursor(0, { 11, 0 })
key('gb') eq(vim.fn.getreg('"'), '次の話')
print('チェックボックスと gb: ok')
