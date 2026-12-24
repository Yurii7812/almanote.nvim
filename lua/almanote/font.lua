-- 文字の大きさ。決めているのは端末なので、頼める端末（kitty・Alacritty）にだけ頼む。閉じる時に元へ戻す
local T = require('almanote.lang').t
local M = {}
local env = vim.env

local changed = false
local waiting -- kitty の返事を待っている cb

local function kind()
  if env.TMUX or env.STY or env.SSH_TTY then return end -- 間に別のものがあると、どの窓か分からない
  if env.TERM == 'xterm-kitty' or env.KITTY_WINDOW_ID then return 'kitty' end
  if env.ALACRITTY_SOCKET and env.ALACRITTY_WINDOW_ID then return 'alacritty' end
end
M.kind = kind

--- 頼めない時に出す言葉
function M.why(k)
  if k == 'kitty' then return T('kitty.conf に「allow_remote_control socket-only」と「listen_on unix:/tmp/kitty」を足して、kitty を開き直すと変えられます') end
  if vim.fn.has('mac') == 1 then return T('この端末では、ここから変えられません。Cmd と + か - で変えてください') end
  return T('この端末では、ここから変えられません。Ctrl と + か - で変えてください')
end

local function command(k, n)
  if k == 'alacritty' then
    local c = { 'alacritty', 'msg', 'config', '-w', env.ALACRITTY_WINDOW_ID }
    c[#c + 1] = n == 0 and '--reset' or 'font.size=' .. n
    return c
  end
  if env.KITTY_LISTEN_ON then
    return { vim.fn.executable('kitten') == 1 and 'kitten' or 'kitty', '@', '--to', env.KITTY_LISTEN_ON, 'set-font-size', tostring(n) }
  end
end

local function escape(n, quiet)
  local j = vim.json.encode({ cmd = 'set-font-size', version = { 0, 20, 0 }, no_response = quiet, payload = { size = n, all = false } })
  vim.api.nvim_ui_send('\27P@kitty-cmd' .. j .. '\27\\')
end

--- n = 0 で端末のまま。cb(理由) は、できたら nil
function M.set(n, cb)
  cb = cb or function() end
  local k = kind()
  if not k then return cb(M.why()) end
  local function done(ok)
    if ok then changed = n ~= 0 end
    cb(not ok and M.why(k) or nil)
  end
  local c = command(k, n)
  if c then
    local ok = pcall(vim.system, c, { timeout = 3000 }, vim.schedule_wrap(function(r) done(r.code == 0) end))
    return not ok and done(false) or nil
  end
  if not vim.api.nvim_ui_send then return done(false) end
  local me = {}
  waiting = { me = me, done = done }
  escape(n)
  vim.defer_fn(function() if waiting and waiting.me == me then waiting = nil done(false) end end, 1500)
end

function M.restore()
  if not changed then return end
  changed = false
  local c = command(kind(), 0)
  if c then pcall(function() vim.system(c):wait(1000) end) else escape(0, true) end
end

function M.setup(n)
  local g = vim.api.nvim_create_augroup('almanote.font', { clear = true })
  vim.api.nvim_create_autocmd('TermResponse', { group = g, callback = function(a)
    local s = type(a.data) == 'table' and a.data.sequence or ''
    local j = s:match('^\27P@kitty%-cmd(.*)$')
    if not j or not waiting then return end
    local w = waiting
    waiting = nil
    w.done(j:find('"ok":%s*true') ~= nil)
  end })
  vim.api.nvim_create_autocmd('VimLeavePre', { group = g, callback = M.restore })
  if n > 0 then
    if vim.v.vim_did_enter == 1 then M.set(n)
    else vim.api.nvim_create_autocmd('VimEnter', { group = g, once = true, callback = function() M.set(n) end }) end
  end
end

return M
