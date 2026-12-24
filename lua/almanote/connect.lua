-- 「AI とつなぐ」。ngrok を入れるところから、AI が実際に1つ入れるところまで、順に案内する
local lang = require('almanote.lang')
local link, tunnel = require('almanote.link'), require('almanote.tunnel')
local T = lang.t
local M = {}
local api, fn, uv = vim.api, vim.fn, vim.uv
local ns = api.nvim_create_namespace('almanote.connect')

local TOKEN_PAGE = 'https://dashboard.ngrok.com/get-started/your-authtoken'
local AI_PAGE = 'https://claude.ai/customize/connectors'
M.TOKEN_PAGE = TOKEN_PAGE

local on -- 開いている画面 { buf, step, note, err, back, conf, done }

--- ngrok の鍵らしい文字か
function M.token(s)
  s = vim.trim(s or '')
  s = s:match('add%-authtoken%s+["\']?([%w_]+)') or s
  return #s >= 40 and #s <= 90 and s:match('^%w+_%w+$') or nil
end

local function has_clip() return fn.has('clipboard') == 1 end
local function clip()
  if not has_clip() then return '' end
  local ok, s = pcall(fn.getreg, '+')
  return ok and s or ''
end
local function copy(s)
  if has_clip() then return pcall(fn.setreg, '+', s) end
  pcall(function() require('vim.ui.clipboard.osc52').copy('+')({ s }) end) -- 道具が無ければ、端末に頼む
end
local function browse(url) pcall(vim.ui.open, url) end

local STEPS = 4
local PAGES = {}

local function draw()
  if not on or not api.nvim_buf_is_valid(on.buf) then return end
  local out, marks = { '' }, {}
  local function add(s, hl)
    out[#out + 1] = s == '' and '' or '  ' .. s
    if hl and s ~= '' then marks[#marks + 1] = { #out - 1, hl } end
  end
  local p = PAGES[on.step]
  add(T('AI とつなぐ') .. (p.n and ('  %d/%d'):format(p.n, STEPS) or ''), 'AlmanotePrompt')
  add('')
  p.draw(add)
  if on.note then
    add('')
    add('! ' .. on.note, 'AlmanoteHit')
  end
  add('')
  add(p.foot(), 'AlmanoteInfo')
  local flat = {}
  local shift = {}
  for i, l in ipairs(out) do
    shift[i - 1] = #flat
    for _, s in ipairs(vim.split(l, '\n', { plain = true })) do flat[#flat + 1] = (#flat > shift[i - 1] and '  ' or '') .. s end
  end
  vim.bo[on.buf].modifiable = true
  api.nvim_buf_set_lines(on.buf, 0, -1, false, flat)
  vim.bo[on.buf].modifiable = false
  api.nvim_buf_clear_namespace(on.buf, ns, 0, -1)
  for _, m in ipairs(marks) do api.nvim_buf_set_extmark(on.buf, ns, shift[m[1]], 0, { end_row = shift[m[1] + 1] or #flat, hl_group = m[2] }) end
  vim.cmd('redraw')
end

local go

--- 止まった理由を、読んで分かる言葉にする
local function why(ev)
  local s = ev.why or ''
  if ev.event == 'busy' then return T('もう別の almanote がつないでいます。そちらを閉じてから、もう一度試してください。') end
  if s:find('ERR_NGROK_10[05789]') or s:find('authentication failed', 1, true) or s:find('ERR_NGROK_4018', 1, true) then return T('鍵（authtoken）が違うようです。もう一度コピーしてください。'), 'token' end
  if s:find('ERR_NGROK_334', 1, true) or s:find('already online', 1, true) then return T('同じ ngrok の入口が、ほかで動いています（別のパソコンや ylog など）。そちらを閉じてから、もう一度試してください。') end
  if s:find('verif', 1, true) and s:find('mail', 1, true) then return T('ngrok から届いたメールで、確認を済ませてください。') end
  if s:find('no such host', 1, true) or s:find('dial tcp', 1, true) or s:find('lookup ', 1, true) then return T('ネットにつながっていないようです。') end
  return T('つながりませんでした: ') .. (s:gsub('%s+', ' ')):sub(-300)
end

PAGES.intro = {
  draw = function(add)
    add(T('スマホやブラウザの AI（Claude など）に話すと、その言葉が今日のジャーナルに入るようになります。'))
    add('')
    add(T('・AI にできるのは、読む・入れる・自分が入れた言葉を直す・画像を付けるだけです。設定（g H）で1つずつ止められます。'))
    add(T('・almanote を開いている間だけつながります。'))
    add(T('・入口には、無料の ngrok を使います。メールか Google などのアカウントで登録します。'))
    add('')
    add(T('5分くらいで終わります。'))
  end,
  foot = function() return T('Enter 始める   Esc あとで（設定 g H からできます）') end,
  enter = function()
    if tunnel.have(on.conf) then return go('open') end
    go(tunnel.ngrok_exe() and 'token' or 'install')
  end,
}

PAGES.install = {
  n = 1,
  draw = function(add)
    add(T('ngrok を almanote の中に入れます（約10MB）。ほかの所は変えません。'))
    add('')
    add(on.busy and T('入れています…') or '')
  end,
  foot = function() return on.busy and T('Esc やめる') or T('Enter もう一度   Esc やめる') end,
  start = function()
    on.busy = true
    draw()
    local me = on
    tunnel.install_ngrok(function(ok, err)
      if on ~= me or on.step ~= 'install' then return end
      on.busy = nil
      if ok then return go('token') end
      on.note = err
      draw()
    end)
  end,
  enter = function() if not on.busy then go('install') end end,
}

local function take(s)
  local t = M.token(s)
  if not t or t == on.bad then return false end
  local ok, err = pcall(tunnel.save_token, t)
  if not ok then on.note = tostring(err) draw() return false end
  on.tried = t
  go('open')
  return true
end

PAGES.token = {
  n = 2,
  draw = function(add)
    add(T('ブラウザで ngrok のページを開きました。'))
    add('')
    add(T('1. 無料で登録する（登録してあれば、ログイン）'))
    add(T('2.「Your Authtoken」のページで、Copy を押す'))
    add('')
    add(has_clip() and T('コピーすると、自動で次へ進みます。') or T('コピーしたら、この画面に貼り付けてください（Ctrl+Shift+V）。'), 'AlmanoteBold')
    add('')
    add(T('ページが開かない時: ') .. TOKEN_PAGE)
    add(T('この鍵はパスワードと同じです。人に見せないでください。'))
  end,
  foot = function() return T('Enter 自分で貼る   o ページをもう一度開く   Esc やめる') end,
  start = function() browse(TOKEN_PAGE) end,
  tick = function() take(clip()) end,
  enter = function()
    if take(clip()) then return end
    local ok, s = pcall(fn.input, 'authtoken: ')
    vim.cmd('redraw')
    if ok and vim.trim(s) ~= '' and not take(s) and on then
      on.note = T('ngrok の鍵ではないようです。「Your Authtoken」の長い文字をコピーしてください。')
      draw()
    end
  end,
  open = function() browse(TOKEN_PAGE) end,
}

PAGES.open = {
  n = 3,
  draw = function(add)
    add(on.failed and '' or T('入口を開いています…'))
  end,
  foot = function() return on.failed and T('Enter もう一度   n ngrok の鍵を入れ直す   Esc やめる') or T('Esc やめる') end,
  start = function()
    on.failed = nil
    if link.state.url then return go('ai') end
    link.stop()
    if not link.start() then on.failed, on.note = true, T('動かせませんでした。') draw() end
  end,
  event = function(ev)
    if ev.event == 'url' then go('ai')
    elseif ev.event == 'need' then
      browse(ev.url)
      on.note = T('Tailscale の許可が要ります。開いたページで許可してください: ') .. ev.url
      draw()
    elseif ev.event == 'closed' or ev.event == 'busy' then
      local text, back = why(ev)
      if back == 'token' and on.tried then
        on.bad = on.tried
        go('token', text)
      else
        on.failed, on.note = true, text
        draw()
      end
    end
  end,
  enter = function() if on.failed then go('open') end end,
  key = function() if on.failed then go(tunnel.ngrok_exe() and 'token' or 'install') end end,
}

PAGES.ai = {
  n = 4,
  draw = function(add)
    add(has_clip() and T('入口ができました。URL はもうコピーしてあります。') or T('入口ができました。下の URL をコピーしてください。'), 'AlmanoteH3')
    add('')
    add(T('Claude の場合（無料でも、1つまで足せます）'), 'AlmanoteBold')
    add(T('1. 開いたページで、カスタムコネクタの追加（＋）を選ぶ'))
    add(T('2. 名前に almanote、URL の欄に貼り付け'))
    add(T('3. 追加を押す。認証を聞かれたら「なし」'))
    add('')
    add(T('一度足せば、スマホの Claude でも使えます。'))
    add(T('ChatGPT は、設定で開発者モードを使える時に、アプリとして同じ URL を足します。'))
    add('')
    add(T('URL には鍵が入っています。人に見せないでください。'))
    add(link.state.url or '', 'AlmanoteDim')
    add('')
    add(T('AI からの連絡を待っています…'), 'AlmanoteBold')
  end,
  foot = function() return T('o ページをもう一度開く   y URL をコピーし直す   Esc あとで') end,
  start = function()
    copy(link.state.url)
    if link.state.by then return go('try') end
    browse(AI_PAGE)
  end,
  event = function(ev)
    if ev.event == 'hello' then go('try')
    elseif ev.event == 'closed' then go('open', (why(ev))) on.failed = true draw() end
  end,
  open = function() browse(AI_PAGE) end,
  yank = function() copy(link.state.url) on.note = T('コピーしました。') draw() end,
}

PAGES.try = {
  n = 4,
  draw = function(add)
    add('✓ ' .. T('つながりました！') .. (link.state.by and '（' .. link.state.by .. '）' or ''), 'AlmanoteH3')
    add('')
    if on.done then
      add('✓ ' .. T('AI が、今日のジャーナルに入れました！'), 'AlmanoteH3')
      add('')
      add(T('これからは almanote を開いている間、いつでも話しかけられます。'))
    else
      add(T('試しに、AI の新しいチャットで、こう言ってみてください。'))
      add('')
      add('  ' .. T('「almanote のジャーナルに、テスト と入れて」'), 'AlmanoteBold')
      add('')
      add(T('AI が使ってよいか聞いてきたら、許可してください。'))
      add(T('入らない時は、チャットの ＋ のメニューで almanote がオンになっているか見てください。'))
    end
  end,
  foot = function() return T('Enter ジャーナルに戻る') end,
  start = function() require('almanote.settings').save(on.conf, 'web', true) end, -- 次からは、開くだけでつながる
  event = function(ev) if ev.event == 'added' then on.done = true draw() end end,
  enter = function() M.close() end,
}

go = function(step, note)
  if not on then return end
  on.step, on.note = step, note
  draw()
  if PAGES[step].start then PAGES[step].start() end
end

function M.running() return on ~= nil end

--- 画面を閉じる。つながっていなければ、入口も閉じる
function M.close()
  if not on then return end
  local was = on
  on = nil
  was.timer:stop()
  was.timer:close()
  vim.paste, vim.o.laststatus, vim.o.ruler = was.paste, was.last, was.ruler
  link.on('connect', nil)
  if not link.state.by and not was.conf.web then link.stop() end
  if api.nvim_buf_is_valid(was.buf) then pcall(api.nvim_buf_delete, was.buf, { force = true }) end
  if was.after then vim.schedule(was.after) end
end

--- conf = 今の設定、after = 閉じた後にすること
function M.open(conf, after)
  if on then return end
  local buf = api.nvim_create_buf(false, true)
  on = { buf = buf, step = 'intro', conf = conf, after = after, paste = vim.paste, last = vim.o.laststatus, ruler = vim.o.ruler, timer = uv.new_timer() }
  vim.cmd('stopinsert')
  api.nvim_win_set_buf(0, buf)
  vim.bo[buf].bufhidden = 'wipe'
  local w = vim.wo[0][0]
  w.number, w.wrap, w.linebreak, w.list, w.fillchars = false, true, lang.code ~= 'ja', false, 'eob: '
  w.breakindent = true
  vim.o.laststatus, vim.o.ruler = 0, false
  -- 端末の貼り付け（Ctrl+Shift+V など）でも、鍵を受け取る
  vim.paste = function(lines, phase)
    if on and api.nvim_get_current_buf() == buf and fn.mode() ~= 'c' then
      on.pasted = (phase <= 1 and '' or on.pasted or '') .. table.concat(lines, '\n')
      if (phase == -1 or phase == 3) and on.step == 'token' and not take(on.pasted) then
        on.note = T('ngrok の鍵ではないようです。「Your Authtoken」の長い文字をコピーしてください。')
        draw()
      end
      return true
    end
    return on and on.paste(lines, phase)
  end
  local function map(keys, name)
    for _, k in ipairs(keys) do
      vim.keymap.set('n', k, function()
        local f = on and PAGES[on.step][name]
        if f then f() end
      end, { buffer = buf, nowait = true, silent = true })
    end
  end
  map({ '<CR>', '<C-v>' }, 'enter')
  map({ 'o' }, 'open')
  map({ 'y' }, 'yank')
  map({ 'n' }, 'key')
  for _, k in ipairs({ '<Esc>', 'q', '<C-c>' }) do vim.keymap.set('n', k, M.close, { buffer = buf, nowait = true, silent = true }) end
  api.nvim_create_autocmd('BufWipeout', { buffer = buf, once = true, callback = function() vim.schedule(M.close) end })
  link.on('connect', function(ev)
    if not on then return end
    if ev.event == 'added' then on.done = true end
    local f = PAGES[on.step].event
    if f then f(ev) end
  end)
  on.timer:start(700, 700, vim.schedule_wrap(function()
    if on and PAGES[on.step].tick and fn.mode() ~= 'c' then PAGES[on.step].tick() end
  end))
  draw()
end

--- 練習の終わりに、続けてつなぐか聞く
function M.offer()
  return require('almanote.menu').choose({ T('スマホやブラウザの AI とつなぎますか？（5分くらい）'), '', T('AI に話した言葉が、そのまま今日のジャーナルに入るようになります。'), T('つながなくても、almanote は全部使えます。あとからでも、設定（g H）でできます。') },
    { T('つなぐ'), T('あとで') }, 1, T('↑↓ で選んで Enter')) == 1
end

return M
