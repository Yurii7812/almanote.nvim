-- 文字の大きさ。決めているのは端末なので、頼める端末（Konsole・kitty・Alacritty）にだけ頼む。閉じる時に元へ戻す
local T = require('almanote.lang').t
local M = {}
local env = vim.env

local changed = false
local waiting -- kitty の返事を待っている cb

local function kind()
  if env.TMUX or env.STY or env.SSH_TTY then return end -- 間に別のものがあると、どの窓か分からない
  if env.TERM == 'xterm-kitty' then return 'kitty' end
  if env.ALACRITTY_SOCKET and env.ALACRITTY_WINDOW_ID then return 'alacritty' end
  if env.TERM_PROGRAM then return end -- Konsole から開いた、別の端末
  if (env.KONSOLE_DBUS_SERVICE or '') ~= '' and (env.KONSOLE_DBUS_SESSION or '') ~= '' then return 'konsole' end
  if env.KITTY_WINDOW_ID then return 'kitty' end
end
M.kind = kind

--- 頼めない時に出す言葉
function M.why(k)
  if k == 'konsole' then return T('Konsole に頼めませんでした。Ctrl と + か - で変えてください') end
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

-- Konsole は、起動した時に置いてあったプロファイルにしか切り替えられない。
-- 初めに全部の大きさを作っておき、開き直してもらうのを1回で済ませる
local MIN, MAX = 8, 40
local orig -- 切り替える前のプロファイルの名前

local function konsole(method, arg)
  local to, obj, m = env.KONSOLE_DBUS_SERVICE, env.KONSOLE_DBUS_SESSION, 'org.kde.konsole.Session.' .. method
  local c
  for _, b in ipairs({ 'qdbus6', 'qdbus', 'qdbus-qt6', 'qdbus-qt5' }) do
    if not c and vim.fn.executable(b) == 1 then c = { b, to, obj, m, arg } end
  end
  c = c or { 'dbus-send', '--session', '--print-reply=literal', '--dest=' .. to, obj, m, arg and 'string:' .. arg }
  local ok, r = pcall(function() return vim.system(c, { text = true }):wait(3000) end)
  return ok and r.code == 0 and vim.trim(r.stdout or '') or nil
end

local function ini(p, key)
  if vim.fn.filereadable(p) == 0 then return end
  for _, l in ipairs(vim.fn.readfile(p)) do
    local v = l:match('^' .. key .. '=(.+)$')
    if v then return v end
  end
end

local function data_home() return (env.XDG_DATA_HOME or '') ~= '' and env.XDG_DATA_HOME or vim.fn.expand('~/.local/share') end
local function config_home() -- almanote が自分用に変えていることがあるので、KDE のほうを見る
  local x = env.XDG_CONFIG_HOME or ''
  return x ~= '' and vim.fn.filereadable(x .. '/konsolerc') == 1 and x or vim.fn.expand('~/.config')
end

local function profile_file(name)
  local dirs = { data_home() }
  vim.list_extend(dirs, vim.split((env.XDG_DATA_DIRS or '') ~= '' and env.XDG_DATA_DIRS or '/usr/local/share:/usr/share', ':'))
  for _, d in ipairs(dirs) do
    for _, f in ipairs(vim.fn.glob(d .. '/konsole/*.profile', true, true)) do
      if name and ini(f, 'Name') == name or not name and vim.fs.basename(f) == ini(config_home() .. '/konsolerc', 'DefaultProfile') then return f end
    end
  end
end

local function base_font(base) -- 元のプロファイルのファイルと、その文字
  local file = profile_file(base ~= '' and base or nil)
  local font, p, seen = nil, file, 0
  while p and not font and seen < 5 do -- 親に書いてあることもある
    font, p, seen = ini(p, 'Font'), ini(p, 'Parent'), seen + 1
    if p and not p:match('^/') then p = nil end
  end
  font = font or ini(config_home() .. '/kdeglobals', 'fixed') or 'Monospace,10,-1,5,50,0,0,0,0,0'
  return file, font
end

--- 端末の今の大きさ。分かる時だけ
function M.base()
  if kind() ~= 'konsole' or changed then return end
  local now = konsole('profile')
  if not now then return end
  local _, font = base_font(now:match('^almanote%-%d+$') and '' or now)
  local n = tonumber(font:match('^[^,]*,([%d.]+)'))
  return n and n > 0 and math.floor(n + 0.5) or nil
end

local function write_profiles(base)
  local dir = data_home() .. '/konsole'
  local file, font = base_font(base)
  vim.fn.mkdir(dir, 'p')
  for n = MIN, MAX do
    local out = { '[Appearance]', 'Font=' .. font:gsub('^([^,]*),[^,]*', '%1,' .. n), '', '[General]', 'Name=almanote-' .. n, 'Parent=' .. (file or 'FALLBACK/') }
    local to = ('%s/almanote-%d.profile'):format(dir, n)
    if vim.fn.filereadable(to) == 0 or not vim.deep_equal(vim.fn.readfile(to), out) then vim.fn.writefile(out, to) end
  end
end

-- 戻り値: できない理由, それでも覚えておくか
local function set_konsole(n)
  if n == 0 then M.restore() return end
  local now = konsole('profile')
  if not now then return M.why('konsole') end
  if not orig then orig = now:match('^almanote%-%d+$') and '' or now end
  local name = 'almanote-' .. n
  local ok = pcall(write_profiles, orig)
  if not ok then return M.why('konsole') end
  konsole('setProfile', name)
  if konsole('profile') ~= name then return T('Konsole を全部閉じて開き直すと、この大きさになります（初めの1回だけ）'), true end
  changed = true
end

--- n = 0 で端末のまま。cb(理由, 覚えるか) は、できたら nil
function M.set(n, cb)
  cb = cb or function() end
  local k = kind()
  if not k then return cb(M.why()) end
  if k == 'konsole' then return cb(set_konsole(n)) end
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
  if kind() == 'konsole' then
    local f = orig == '' and profile_file() -- 名前の無い初めのものは、既定のプロファイルに当たる
    konsole('setProfile', f and ini(f, 'Name') or orig or '')
    return
  end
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
