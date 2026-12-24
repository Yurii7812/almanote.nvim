-- 画面いっぱいに出す、選ぶだけの画面（初めての起動で使う）
local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace('almanote.menu')

--- lines の下に items を並べて、選んだ番号を返す。やめたら nil。foot は一番下の説明
function M.choose(lines, items, at, foot)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  api.nvim_win_set_buf(0, buf)
  local win = vim.wo[0][0]
  win.number, win.wrap, win.linebreak, win.list = false, true, true, false
  win.fillchars = 'eob: '
  local last, ruler = vim.o.laststatus, vim.o.ruler
  vim.o.laststatus, vim.o.ruler = 0, false
  at = at or 1
  local picked
  while true do
    local out, first = { '', '  almanote', '' }, nil
    for _, l in ipairs(lines) do out[#out + 1] = l == '' and '' or '  ' .. l end
    out[#out + 1] = ''
    first = #out
    for i, it in ipairs(items) do out[#out + 1] = (i == at and '  ▸ ' or '    ') .. i .. '  ' .. it end
    vim.list_extend(out, { '', '  ' .. foot })
    api.nvim_buf_set_lines(buf, 0, -1, false, out)
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    api.nvim_buf_set_extmark(buf, ns, first + at - 1, 0, { line_hl_group = 'AlmanotePick', end_col = #out[first + at], hl_group = 'AlmanotePrompt' })
    api.nvim_buf_set_extmark(buf, ns, #out - 1, 0, { end_col = #out[#out], hl_group = 'AlmanoteInfo' })
    api.nvim_win_set_cursor(0, { first + at, 0 })
    vim.cmd('redraw!')
    local ok, key = pcall(fn.getcharstr)
    local name = ok and fn.keytrans(key) or '<C-C>'
    local n = tonumber(name) or tonumber((name:gsub('１', '1'):gsub('２', '2'):gsub('３', '3')))
    if name == '<Down>' or name == 'j' or name == '<Tab>' then at = at % #items + 1
    elseif name == '<Up>' or name == 'k' or name == '<S-Tab>' then at = (at - 2) % #items + 1
    elseif name == '<CR>' or name == '<NL>' then picked = at break
    elseif n and items[n] then picked = n break
    elseif name == '<Esc>' or name == '<C-C>' then break end
  end
  vim.o.laststatus, vim.o.ruler = last, ruler
  return picked
end

--- 言葉を選ぶ。返すのは ja・en・ru か nil
function M.lang()
  local codes = { 'ja', 'en', 'ru' }
  local names = require('almanote.lang').NAMES
  local here = (vim.env.LC_ALL or vim.env.LC_MESSAGES or vim.env.LANG or vim.v.lang or ''):lower()
  if here == '' or here == 'c' or here:match('^c%.') or here == 'posix' then here = vim.v.lang:lower() end
  local at = here:match('^ja') and 1 or here:match('^ru') and 3 or 2
  local n = M.choose({ '言葉を選んでください', 'Choose your language', 'Выберите язык' }, vim.tbl_map(function(c) return names[c] end, codes), at, '↑↓  Enter')
  return n and codes[n]
end

return M
