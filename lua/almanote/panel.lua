-- gT: 設定の画面と、書き方のマニュアル
local settings = require('almanote.settings')
local lang = require('almanote.lang')
local media = require('almanote.media')
local T = lang.t
local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace('almanote.panel')
local at = 2 -- 前に選んでいた項目

local function width(s) return fn.strdisplaywidth(s) end
local function pad(s, n) return s .. (' '):rep(math.max(0, n - width(s))) end

--- 幅 n に収まるように分ける
local function fold(s, n)
  local out, line = {}, ''
  for w in s:gmatch('%S+%s*') do
    if line ~= '' and width(line .. vim.trim(w)) > n then out[#out + 1] = line line = '' end
    for _, c in ipairs(fn.split(w, '\\zs')) do
      if width(line .. c) > n and c ~= ' ' then out[#out + 1] = line line = '' end
      line = line .. c
    end
  end
  out[#out + 1] = line
  return out
end

--- 真ん中に浮かぶ窓。閉じたら画像を元に戻す
local function float(buf, title, foot, w, h, right)
  local function place()
    local W, H = vim.o.columns, vim.o.lines - vim.o.cmdheight - 1
    local ww, hh = math.max(20, math.min(w, W - 4)), math.max(5, math.min(h, H - 2))
    return { relative = 'editor', width = ww, height = hh, row = math.max(0, math.floor((H - hh - 2) / 2)), col = math.max(0, right and W - ww - 2 or math.floor((W - ww - 2) / 2)),
      border = 'rounded', title = { { ' ' .. title .. ' ', 'AlmanotePrompt' } }, footer = { { ' ' .. foot .. ' ', 'AlmanoteDim' } }, footer_pos = 'right', zindex = 60 }
  end
  media.hidden = true
  media.schedule(true)
  local win = api.nvim_open_win(buf, true, vim.tbl_extend('force', place(), { style = 'minimal' }))
  vim.wo[win][0].winhighlight = 'NormalFloat:Normal,FloatBorder:AlmanoteBorder,CursorLine:AlmanotePick'
  local g = api.nvim_create_augroup('almanote.panel', { clear = true })
  api.nvim_create_autocmd('VimResized', { group = g, callback = function() if api.nvim_win_is_valid(win) then api.nvim_win_set_config(win, place()) end end })
  api.nvim_create_autocmd('WinClosed', { group = g, pattern = tostring(win), once = true, callback = function()
    media.hidden = false
    media.schedule(true)
  end })
  return win
end

local function shown(it, conf, dir)
  if it.act == 'vault' then return fn.fnamemodify(dir, ':~') end
  if it.act == 'connect' then local l = require('almanote.link') return l.state.url and T('つながっています') or T('開く') end
  if it.act == 'manual' or it.act == 'tutorial' or it.act == 'usb' then return T('開く') end
  local v = settings.get(conf, it.key)
  if it.key == 'wrap' then return T(not v and 'オフ' or conf.breaks and '句読点・改行' or '句読点') end
  if type(v) == 'boolean' then return v and T('オン') or T('オフ') end
  if it.key == 'lang' then return lang.NAMES[v] end
  if it.choices then return tostring(v) end
  if it.from then return v == 0 and T('端末のまま') or tostring(v) end
  if it.percent then return ('%d%%'):format(math.floor(v * 100 + 0.5)) end
  return T('%d行'):format(v)
end

--- o = { conf, dir, changed = function(key), vault = function() 決めたら true か言葉, ime = function }
function M.open(o)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  -- スマホ（USB）は、道具（almanote-usb）がある時だけ出す
  -- AI（MCP）を使わない時は、その下の AI の項目も出さない
  local function shown_items()
    return vim.tbl_filter(function(it)
      if it.act == 'usb' then return require('almanote.usb').command() ~= nil end
      return o.conf.ai ~= false or not (it.act == 'connect' or it.act == 'manual' or it.key == 'web' or (it.key or ''):match('^mcp%.'))
    end, settings.ITEMS)
  end
  local items, win = shown_items(), nil
  local note

  local function draw()
    local left = 0
    for _, it in ipairs(items) do if it.label then left = math.max(left, width(T(it.label))) end end
    local lines = {}
    for i, it in ipairs(items) do
      lines[i] = it.section and ' ' .. T(it.section) or '   ' .. pad(T(it.label), left + 3) .. shown(it, o.conf, o.dir)
    end
    -- 説明は一番下。入りきらない時は、選んでいる項目のすぐ下
    local help = fold(note or T(items[at].help or ''), (win and api.nvim_win_get_width(win) or 86) - 5)
    local hl, below = note and 'AlmanoteHit' or 'AlmanoteInfo', {}
    local fits = not win or #items + 1 + #help <= api.nvim_win_get_height(win)
    if fits then
      lines[#lines + 1] = ''
      for _, h in ipairs(help) do lines[#lines + 1] = ' ' .. h end
    else
      for _, h in ipairs(help) do below[#below + 1] = { { '     ' .. h, hl } } end
    end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for i, it in ipairs(items) do
      local from = it.section and 0 or #('   ' .. pad(T(it.label), left + 3))
      local off = it.key and settings.get(o.conf, it.key) == false
      api.nvim_buf_set_extmark(buf, ns, i - 1, from, { end_col = #lines[i], hl_group = it.section and 'AlmanoteH2' or off and 'AlmanoteDim' or 'AlmanoteLabel' })
    end
    for i = #items + 2, #lines do api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #lines[i], hl_group = hl }) end
    if #below > 0 then api.nvim_buf_set_extmark(buf, ns, at - 1, 0, { virt_lines = below }) end
    if win then
      api.nvim_win_set_cursor(win, { at, 0 })
      -- 選んだ項目と、その下の説明が見える所まで送る
      local h = api.nvim_win_get_height(win)
      api.nvim_win_call(win, function()
        local top = fn.line('w0')
        if fits then top = 1 elseif at + #below - top + 1 > h then top = at + #below - h + 1 elseif at <= top then top = math.max(1, at - 1) end
        fn.winrestview({ topline = top })
      end)
    end
  end
  local function head() return T('設定'), T('↑↓ 選ぶ  ←→ 変える  Enter 開く・変える  Esc 閉じる') end

  local function close() if win and api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end end
  local function move(d)
    local i = at + d
    while items[i] and items[i].section do i = i + d end
    if items[i] then at, note = i, nil end
    draw()
  end
  local function change(d, reset)
    local it = items[at]
    note = nil
    if it.act == 'vault' then
      if d ~= 0 then return end
      close()
      return o.vault()
    elseif it.act == 'manual' then
      if d ~= 0 then return end
      close()
      return M.manual(o)
    elseif it.act == 'tutorial' or it.act == 'connect' or it.act == 'usb' then
      if d ~= 0 then return end
      close()
      return o[it.act]()
    end
    if it.list and d == 0 then
      close()
      return M.choose(o, it)
    end
    local v = settings.step(it, settings.get(o.conf, it.key), d == 0 and 1 or d)
    if it.key == 'font' then
      if d == 0 then return draw() end -- Enter は「これでいい」。元に戻すのは 0
      if reset then v = 0
      elseif o.conf.font == 0 then -- 今見えている大きさから始める。変わったのが分かるように
        local b = require('almanote.font').base()
        if b then v = math.min(it.range[2], math.max(it.range[1], b + d)) end
      end
      if v == o.conf.font then return draw() end
      -- 端末が聞いてくれた時だけ覚える（keep は、開き直せば効く時）
      return require('almanote.font').set(v, function(why, keep)
        if not why or keep then
          local ok, e = pcall(settings.save, o.conf, 'font', v)
          if not ok then why = T('設定を保存できませんでした: ') .. tostring(e) end
        end
        note = why
        if api.nvim_buf_is_valid(buf) then draw() end
      end)
    end
    local key = it.key
    if key == 'wrap' then key, v = settings.punct(o.conf, d ~= 0) end
    local ok, why = pcall(settings.save, o.conf, key, v)
    if not ok then note = T('設定を保存できませんでした: ') .. tostring(why) end
    o.changed(it.key)
    if it.key == 'ai' then items = shown_items() end
    if it.key == 'lang' then
      local t, f = head()
      api.nvim_win_set_config(win, { title = { { ' ' .. t .. ' ', 'AlmanotePrompt' } }, footer = { { ' ' .. f .. ' ', 'AlmanoteDim' } }, footer_pos = 'right' })
    end
    draw()
  end

  local t, f = head()
  win = float(buf, t, f, 86, #items + 3)
  local wo = vim.wo[win][0]
  wo.cursorline, wo.wrap, wo.linebreak, wo.breakindent = true, true, false, true
  wo.scrolloff = 0
  draw()
  api.nvim_create_autocmd('VimResized', { group = 'almanote.panel', callback = function() if api.nvim_buf_is_valid(buf) and api.nvim_win_is_valid(win) then draw() end end })
  local function map(keys, cb) for _, k in ipairs(keys) do vim.keymap.set('n', k, cb, { buffer = buf, silent = true, nowait = true }) end end
  map({ 'j', '<Down>', '<Tab>' }, function() move(1) end)
  map({ 'k', '<Up>', '<S-Tab>' }, function() move(-1) end)
  map({ 'l', '<Right>' }, function() change(1) end)
  map({ 'h', '<Left>' }, function() change(-1) end)
  map({ '<CR>', '<Space>' }, function() change(0) end)
  map({ '0' }, function() if items[at].key == 'font' then change(-1, true) end end)
  map({ '<Esc>', 'q', '<BS>', '<C-q>', '<C-c>', 'gT' }, close)
  map({ 'gj', 'gi', 'gs', 'gr', 'gm', 'gu', 'gg', 'G' }, function() end)
end

--- gt: よく切り替えるものだけの、小さい窓
function M.quick(o)
  local buf, items, k = api.nvim_create_buf(false, true), settings.QUICK, 1
  vim.bo[buf].bufhidden = 'wipe'
  local w = 0
  for _, it in ipairs(items) do w = math.max(w, width(T(it.label))) end
  local win
  local function draw()
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, vim.tbl_map(function(it) return ' ' .. pad(T(it.label), w + 3) .. shown(it, o.conf, o.dir) end, items))
    vim.bo[buf].modifiable = false
    if win then api.nvim_win_set_cursor(win, { k, 0 }) end
  end
  draw()
  win = float(buf, 'gt', T('Space オン・オフ  ←→ 種類  Esc 閉じる'), math.max(w + 10, width(T('Space オン・オフ  ←→ 種類  Esc 閉じる')) + 4), #items)
  api.nvim_win_set_config(win, { height = #items })
  vim.wo[win][0].cursorline = true
  local function map(keys, cb) for _, x in ipairs(keys) do vim.keymap.set('n', x, cb, { buffer = buf, silent = true, nowait = true }) end end
  local function move(d) return function() k = math.max(1, math.min(#items, k + d)) draw() end end
  map({ 'j', '<Down>', '<Tab>' }, move(1))
  map({ 'k', '<Up>', '<S-Tab>' }, move(-1))
  local function change(side)
    return function()
      local key, v = items[k].key, not settings.get(o.conf, items[k].key)
      if key == 'wrap' then key, v = settings.punct(o.conf, side) end
      local ok, why = pcall(settings.save, o.conf, key, v)
      if not ok then vim.notify('almanote: ' .. T('設定を保存できませんでした: ') .. tostring(why), vim.log.levels.WARN) end
      if ok and o.changed then o.changed(key) end
      draw()
    end
  end
  map({ '<CR>', '<Space>' }, change(false))
  map({ 'h', 'l', '<Left>', '<Right>' }, change(true))
  map({ '<Esc>', 'q', '<BS>', '<C-q>', '<C-c>', 'gt' }, function() if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end end)
  map({ 'gj', 'gi', 'gs', 'gr', 'gm', 'gu', 'gT', 'gg', 'G' }, function() end)
end

--- 一覧から選ぶ。動かすと、その場で試せる。右に寄せて、書いたものが見えるようにする
function M.choose(o, it)
  local was, done = settings.get(o.conf, it.key), false
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.tbl_map(function(c) return '  ' .. c end, it.choices))
  vim.bo[buf].modifiable = false
  local win = float(buf, T(it.label), T('↑↓ 選ぶ  Enter 決める  Esc やめる'), 36, #it.choices, true)
  vim.wo[win][0].cursorline, vim.wo[win][0].wrap = true, false
  for i, c in ipairs(it.choices) do if c == was then api.nvim_win_set_cursor(win, { i, 0 }) end end
  local function try(v)
    if o.conf[it.key] == v then return end
    o.conf[it.key] = v
    o.changed(it.key)
  end
  local function move(d)
    local i = (api.nvim_win_get_cursor(win)[1] - 1 + d) % #it.choices + 1
    api.nvim_win_set_cursor(win, { i, 0 })
    try(it.choices[i])
  end
  api.nvim_create_autocmd('WinClosed', { pattern = tostring(win), once = true, callback = function() if not done then try(was) end end })
  local function back()
    if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    M.open(o)
  end
  local function map(keys, cb) for _, k in ipairs(keys) do vim.keymap.set('n', k, cb, { buffer = buf, silent = true, nowait = true }) end end
  map({ 'j', '<Down>', '<Tab>' }, function() move(1) end)
  map({ 'k', '<Up>', '<S-Tab>' }, function() move(-1) end)
  map({ '<CR>', '<Space>' }, function()
    done = true
    local ok, why = pcall(settings.save, o.conf, it.key, it.choices[api.nvim_win_get_cursor(win)[1]])
    if not ok then vim.notify('almanote: ' .. T('設定を保存できませんでした: ') .. tostring(why), vim.log.levels.ERROR) end
    back()
  end)
  map({ '<Esc>', 'q', '<BS>', '<C-q>', '<C-c>' }, back)
  map({ 'gj', 'gi', 'gs', 'gr', 'gm', 'gu', 'gT', 'gg', 'G' }, function() end)
end

--- マニュアルを書き換える。保存は自動
function M.manual(o)
  local buf = fn.bufadd(require('almanote.manual').prepare(o.conf.lang))
  fn.bufload(buf)
  vim.bo[buf].buflisted, vim.bo[buf].autoread = false, true
  api.nvim_buf_call(buf, function() vim.cmd('silent! checktime') end)
  local win = float(buf, T('書き方のマニュアル'), T('保存は自動  Ctrl+Q 設定へ戻る'), 90, 40)
  local wo = vim.wo[win][0]
  wo.wrap, wo.linebreak, wo.breakindent = true, false, true
  local function save()
    if not api.nvim_buf_is_valid(buf) or not vim.bo[buf].modified then return end
    local ok, why = pcall(require('almanote.tree').write, api.nvim_buf_get_name(buf), table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), '\n') .. '\n')
    if not ok then return vim.notify('almanote: ' .. T('保存できませんでした: ') .. tostring(why), vim.log.levels.ERROR) end
    vim.bo[buf].modified = false
  end
  local function paint()
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for i, l in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
      local hl = l:match('^#+ ') and 'AlmanoteH2' or l:match('^%-%-%-+$') and 'AlmanoteRule'
      if hl then api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #l, hl_group = hl }) end
    end
  end
  local g = api.nvim_create_augroup('almanote.manual', { clear = true })
  api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, { group = g, buffer = buf, callback = paint })
  api.nvim_create_autocmd({ 'InsertLeave', 'TextChanged', 'BufLeave', 'WinLeave', 'FocusLost' }, { group = g, buffer = buf, callback = save })
  api.nvim_create_autocmd('BufWriteCmd', { group = g, buffer = buf, callback = save })
  api.nvim_create_autocmd('ExitPre', { group = g, callback = save })
  api.nvim_create_autocmd('InsertLeave', { group = g, buffer = buf, callback = function() if o.conf.ime then o.ime() end end })
  vim.keymap.set('i', '<C-q>', '<Esc><C-q>', { buffer = buf, silent = true, remap = true }) -- 書くのを終えてから戻る
  vim.keymap.set('n', '<C-q>', function()
    save()
    if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    M.open(o)
  end, { buffer = buf, silent = true })
  for _, k in ipairs({ 'gj', 'gi', 'gs', 'gT' }) do vim.keymap.set('n', k, function() end, { buffer = buf }) end
  paint()
end

return M
