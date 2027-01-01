-- nvim -l test/calendar.lua : gi / gI の一覧
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
local function write(name, lines) vim.fn.writefile(lines, dir .. '/' .. name .. '.md') end
write('2026-12-31', { '# 2026-12-31（木）', '[第5週](2026-12-w5.md)', '', '# 目次', '', '- [大晦日の話](#1)', '  - [続き](#1)', '', '# ジャーナル', '', '----', '', '<a id="1"></a>', 'そば', '' })
write('2026-12-w5', { '# 2026年12月 第5週', '[12月](2026-12.md)', '', '# [12-31](2026-12-31.md)', '- 週の結論', '' })
write('2026-12', { '# 2026年12月', '[2026年](2026.md)', '', '# [第5週](2026-12-w5.md)', '![絵](attachments/a.png)', '' })
write('2026', { '# 2026年', '[index](index.md)', '', '# [12月](2026-12.md)', '' })
write('index', { '# index', '', '# [2026年](2026.md)', '' })
local a = require('almanote')
a.setup({ dir = dir, ime = false })
local api = vim.api
local function eq(x, y) assert(vim.deep_equal(x, y), vim.inspect(x) .. ' ≠ ' .. vim.inspect(y)) end
local function key(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function lines() return api.nvim_buf_get_lines(0, 0, -1, false) end
a._edit(dir .. '/2026-12-31.md')
local was = api.nvim_get_current_buf()
key('gi')
local l = lines()
eq({ l[2], l[3] }, { '- 大晦日の話', '  - 続き' })
assert(vim.tbl_contains(l, '- 週の結論') and vim.tbl_contains(l, '![絵](attachments/a.png)'), vim.inspect(l))
assert(not table.concat(l, '\n'):find('2026年 のまとめ', 1, true), '中身の無いまとめは出さない')
eq(api.nvim_win_get_cursor(0)[1], 1) -- 今いるファイルの所
key('<Tab>') assert(api.nvim_win_get_cursor(0)[1] > 1) -- Tab は次の行（リンク）へ
key('<S-Tab>')
key('<Space>') eq(vim.fs.basename(api.nvim_buf_get_name(0)), 'index.md')
key('<Space>') eq(lines()[2], '- 大晦日の話')
api.nvim_win_set_cursor(0, { 2, 0 })
key('<CR>')
eq(vim.fs.basename(api.nvim_buf_get_name(0)), '2026-12-31.md')
assert(api.nvim_get_current_line():find('そば', 1, true), api.nvim_get_current_line())
key('gi') key('q') eq(vim.fs.basename(api.nvim_buf_get_name(0)), '2026-12-31.md')
key('gI') eq(#api.nvim_list_wins(), 2)
api.nvim_win_set_cursor(0, { 2, 0 })
key('<CR>') eq(#api.nvim_list_wins(), 2) eq(vim.fs.basename(api.nvim_buf_get_name(0)), '2026-12-31.md')
vim.cmd('wincmd p')
key('gI') eq(#api.nvim_list_wins(), 1)
print('暦の一覧: ok')
