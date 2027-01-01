-- 設定の「スマホ（USB）」。仕事は almanote-usb（almanote lite の道具）がして、ここは実行して結果を見せるだけ
local T = require('almanote.lang').t
local M = {}
local api, fn = vim.api, vim.fn

M.ITEMS = { { '合わせる' }, { '自動で合わせる（オン・オフ）', 'auto' }, { 'アプリを入れる・新しくする', 'install' }, { '控えを開く', 'backup' } }

--- 道具の場所。無ければ nil
function M.command()
  if fn.executable('almanote-usb') == 1 then return 'almanote-usb' end
  local p = fn.expand('~/.local/bin/almanote-usb')
  return fn.executable(p) == 1 and p or nil
end

--- vault = 合わせるノート。save = 合わせる前に書きかけを保存する
function M.open(vault, save)
  local cmd = M.command()
  if not cmd then return end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  local k, info, busy = 1, { T('確かめています…') }, false
  local w = math.min(76, vim.o.columns - 4)
  local win = api.nvim_open_win(buf, true, { relative = 'editor', style = 'minimal', border = 'rounded', width = w, height = 10,
    row = math.max(0, math.floor((vim.o.lines - 12) / 2)), col = math.max(0, math.floor((vim.o.columns - w) / 2)),
    title = ' ' .. T('スマホ（USB）') .. ' ', footer = ' ' .. T('↑↓ 選ぶ  Enter 実行  Esc 閉じる') .. ' ', footer_pos = 'right', zindex = 60 })
  vim.wo[win][0].winhighlight = 'NormalFloat:Normal,FloatBorder:AlmanoteBorder,CursorLine:AlmanotePick'
  vim.wo[win][0].cursorline, vim.wo[win][0].wrap = true, true
  local function draw()
    if not api.nvim_buf_is_valid(buf) then return end
    local lines = {}
    for i, it in ipairs(M.ITEMS) do lines[i] = '   ' .. T(it[1]) end
    lines[#lines + 1] = ''
    for _, l in ipairs(info) do lines[#lines + 1] = ' ' .. l end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    if api.nvim_win_is_valid(win) then api.nvim_win_set_cursor(win, { k, 0 }) end
  end
  local function run(args, keep)
    busy = true
    vim.system(vim.list_extend({ cmd }, args), { text = true, env = { ALMANOTE_DIR = vault } }, vim.schedule_wrap(function(r)
      busy = false
      local out = vim.split(vim.trim((r.stdout or '') .. (r.stderr or '')), '\n', { trimempty = true })
      info = keep and vim.list_extend(keep, out) or out
      draw()
      vim.cmd('silent! checktime')
    end))
  end
  draw()
  run({ 'status' })
  local function map(keys, f) for _, x in ipairs(keys) do vim.keymap.set('n', x, f, { buffer = buf, silent = true, nowait = true }) end end
  local function move(d) return function() k = math.max(1, math.min(#M.ITEMS, k + d)) draw() end end
  map({ 'j', '<Down>', '<Tab>' }, move(1))
  map({ 'k', '<Up>', '<S-Tab>' }, move(-1))
  map({ '<CR>', '<Space>' }, function()
    if busy then return end
    local it = M.ITEMS[k]
    if it[2] ~= 'backup' then save() end
    info = { T('実行中…') }
    draw()
    run(it[2] and { it[2] } or {}, {})
  end)
  map({ '<Esc>', 'q', '<BS>', '<C-q>', '<C-c>', 'gT' }, function() if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end end)
  map({ 'gj', 'gi', 'gI', 'gs', 'gn', 'gr', 'gm', 'gu', 'gt', 'gg', 'G' }, function() end)
end

return M
