-- 練習。別の場所に作ったノートで、実際にやると次へ進む。自分の vault には触らない
local dates, doc = require('almanote.dates'), require('almanote.doc')
local T = require('almanote.lang').t
local M = {}
local api, fn, uv = vim.api, vim.fn, vim.uv
local ns = api.nvim_create_namespace('almanote.tutorial')

local on -- 練習している間の { dir, back, at, win, buf, timer }

local function name() return vim.fs.basename(api.nvim_buf_get_name(0)):match('^(.*)%.md$') or '' end
local function long(s) return fn.strchars(vim.trim(s)) >= 2 end

--- 今日のジャーナルに書いた行の数
local function written()
  local d = doc.parse(0)
  local n = 0
  for i = (d.journal or #d.lines) + 1, #d.lines do
    if not doc.is_mark(d.lines[i]) and long(d.lines[i]) then n = n + 1 end
  end
  return n
end

--- 目次か、週の箇条書きに、何か書いたか
local function listed(s)
  for _, l in ipairs(api.nvim_buf_get_lines(s.buf, 0, -1, false)) do
    local _, len = doc.item(l)
    if s.kind == 'up' then len = doc.bullet(l) end
    if len and long(l:sub(len + 1)) then return true end
  end
end

-- need: その操作ができる状態（n = 操作モード）。違っていたら、先に Esc を押すように出す
M.STEPS = {
  { text = 'ここは練習用のノートです。何でもいいので、2行ほど書いてください。', more = '保存は自動です。', done = function() return written() >= 2 end },
  { text = '書き終えたら Esc を押します。', more = '「書くモード」から「操作モード」に変わります。g で始まる操作は、操作モードの時だけ効きます。', done = function(_, mode) return mode == 'n' end },
  { text = 'もう一度書くには i を押します。', more = '迷ったら Esc で操作モード、i で書くモードです。', done = function(_, mode) return mode == 'i' end },
  { text = 'Esc を押してから、g m と続けて押します。', more = '目次を書く画面が開きます。', need = 'n', done = function(s) return s.kind == 'toc' end },
  { text = '左が今書いたもの、右が目次です。左を読んで、右に短く一言でまとめてください。', more = '長く書いた日は、Tab で左が続きへ進みます。', done = function(s) return s.kind == 'toc' and listed(s) end },
  { text = '書けたら Ctrl+Q で、この画面を終えます。', more = '（Ctrl を押しながら Q）', done = function(s) return not s.kind end },
  { text = '今度は g u で、一つ上の「週」へ上がります。', more = '日 → 週 → 月 → 年 と、上へ行くほど短くなります。', need = 'n', done = function() return dates.kind(name()) == 'week' end },
  { text = 'ここでも g m です。左にその日を見ながら、右にその日の結論を1行書いてください。', more = '月も年も、同じやり方です。', need = 'n', free = true, done = function(s) return s.kind == 'up' and listed(s) end },
  { text = 'Ctrl+Q で終えて、g j で今日に戻ります。', more = 'g j は、どこにいても今日のページの一番下へ行きます。', need = 'n', free = true, done = function(s) return not s.kind and name() == dates.today() end },
  { text = 'これで一通りです。Enter で練習を終えます。', more = 'アプリを閉じるには、Esc のあと :q と打って Enter。設定（g T）から、いつでもまた練習できます。', last = true, done = function() end },
}

--- 幅 w に収まるように折り返す。空白のある言葉では、単語の途中で切らない
local function wrap(text, w)
  local out, line = {}, ''
  local function push(piece)
    if line ~= '' and fn.strdisplaywidth(line .. (piece:gsub('%s+$', ''))) > w then
      out[#out + 1] = vim.trim(line)
      line = ''
    end
    line = line .. piece
  end
  for _, piece in ipairs(T('練習') == '練習' and fn.split(text, '\\zs') or fn.split(text, '\\s\\zs')) do push(piece) end
  out[#out + 1] = vim.trim(line)
  return out
end

local function draw(ok)
  local s = M.STEPS[on.at]
  local mode = fn.mode()
  local now = mode == 'i' and T('書くモード') or T('操作モード')
  local more = T(s.more)
  local warn = s.need and mode == 'i' and not (s.free and require('almanote')._state().kind)
  if warn then more = T('今は書くモードです。先に Esc を押してください。') end
  local W = vim.o.columns
  local w = math.max(20, math.min(96, W - 4))
  local lines = wrap((ok and '✓ ' or '') .. T(s.text), w - 2)
  local head = #lines
  vim.list_extend(lines, wrap(more, w - 2))
  local h = math.min(#lines, math.max(2, vim.o.lines - 8))
  local conf = { relative = 'editor', width = w, height = h, row = math.max(0, vim.o.lines - vim.o.cmdheight - 1 - h - 2), col = math.max(0, math.floor((W - w - 2) / 2)),
    border = 'rounded', zindex = 70, focusable = false,
    title = { { (' %s %d/%d '):format(T('練習'), on.at, #M.STEPS), 'AlmanotePrompt' }, { ' ' .. T('今: ') .. now .. ' ', mode == 'i' and 'AlmanoteH3' or 'AlmanoteH2' } },
    footer = { { ' ' .. T('Ctrl+C でやめる') .. ' ', 'AlmanoteDim' } }, footer_pos = 'right' }
  local sig = vim.inspect({ lines, conf })
  local alive = on.win and api.nvim_win_is_valid(on.win)
  if alive and sig == on.sig then return end
  on.sig = sig
  if not (on.buf and api.nvim_buf_is_valid(on.buf)) then
    on.buf = api.nvim_create_buf(false, true)
    vim.bo[on.buf].bufhidden = 'hide'
  end
  api.nvim_buf_set_lines(on.buf, 0, -1, false, vim.tbl_map(function(l) return ' ' .. l end, lines))
  api.nvim_buf_clear_namespace(on.buf, ns, 0, -1)
  for i, l in ipairs(lines) do
    local hl = i <= head and (ok and 'AlmanoteH3' or 'AlmanoteBold') or warn and 'AlmanoteHit' or 'AlmanoteInfo'
    api.nvim_buf_set_extmark(on.buf, ns, i - 1, 0, { end_col = #l + 1, hl_group = hl })
  end
  if alive then api.nvim_win_set_config(on.win, conf)
  else
    conf.style, conf.noautocmd = 'minimal', true
    on.win = api.nvim_open_win(on.buf, false, conf)
    local o = vim.wo[on.win][0]
    o.winhighlight, o.wrap = 'NormalFloat:Normal,FloatBorder:AlmanoteBorder', false
  end
  vim.cmd('redraw')
end

local function tick()
  if not on or fn.mode() == 'c' then return end
  local app = require('almanote')
  local s, mode = app._state(), fn.mode()
  if on.passed then
    if uv.now() - on.passed < 700 then return end
    on.passed, on.at = nil, on.at + 1
    if M.STEPS[on.at].last then
      vim.keymap.set({ 'n', 'i' }, '<CR>', function() vim.schedule(function()
        M.stop()
        M.after()
      end) end, { buffer = 0 })
    end
  elseif M.STEPS[on.at].done(s, mode) then
    on.passed = uv.now()
  end
  draw(on.passed ~= nil)
end

local function clean(dir)
  for _, b in ipairs(api.nvim_list_bufs()) do
    if vim.startswith(vim.fs.normalize(api.nvim_buf_get_name(b)), dir .. '/') then
      fn.delete(fn.undofile(api.nvim_buf_get_name(b)))
      pcall(api.nvim_buf_delete, b, { force = true })
    end
  end
  fn.delete(dir, 'rf')
end

--- やめて、自分のノートに戻る
function M.stop()
  if not on then return end
  local was = on
  on = nil
  was.timer:stop()
  was.timer:close()
  pcall(vim.keymap.del, { 'n', 'i' }, '<C-c>')
  if was.win and api.nvim_win_is_valid(was.win) then api.nvim_win_close(was.win, true) end
  if was.buf and api.nvim_buf_is_valid(was.buf) then api.nvim_buf_delete(was.buf, { force = true }) end
  local app = require('almanote')
  app.finish()
  app._switch(was.back)
  app.today()
  clean(was.dir)
end

--- 終わりまで来たら、続けて AI とつなぐか聞く
function M.after()
  if require('almanote.link').running() or require('almanote').config.ai == false then return end
  vim.cmd('stopinsert')
  local function wait() -- 書くモードを抜け切ってから聞く。急ぐと、後で書くモードに入れなくなる
    if fn.mode() ~= 'n' then return vim.defer_fn(wait, 20) end
    local yes = require('almanote.connect').offer()
    vim.schedule(yes and function()
      require('almanote').today()
      require('almanote').connect()
    end or require('almanote').today)
  end
  vim.defer_fn(wait, 50)
end

function M.running() return on ~= nil end

function M.start()
  if on then return end
  local app = require('almanote')
  local dir = require('almanote.vault').full(fn.stdpath('cache') .. '/tutorial')
  fn.delete(dir, 'rf')
  fn.mkdir(dir, 'p')
  on = { dir = dir, back = app.dir, at = 1, timer = uv.new_timer() }
  app.finish()
  app._switch(dir)
  app.today()
  vim.keymap.set({ 'n', 'i' }, '<C-c>', function() vim.schedule(M.stop) end)
  on.timer:start(100, 120, vim.schedule_wrap(tick))
end

--- 初めての起動で、練習するか聞く
function M.offer()
  local n = require('almanote.menu').choose({ T('使い方を練習しますか？（5分くらい）'), '', T('練習用のノートを使うので、自分のノートは汚れません。'), T('あとからでも、設定（g T）か almanote --tutorial でできます。') },
    { T('練習する'), T('すぐに書き始める') }, 1, T('↑↓ で選んで Enter'))
  return n == 1
end

return M
