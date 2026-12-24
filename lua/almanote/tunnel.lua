-- 外（スマホなど）の AI からパソコンの almanote に来るための入口。
-- 使うもの: 設定した ngrok（almanote か ylog で） ＞ 動いている Tailscale ＞ almanote（か ylog）の中に入れた Tailscale
local uv = vim.uv
local T = require('almanote.lang').t
local M = {}

local share = vim.fs.dirname(vim.fn.stdpath('data')) -- ~/.local/share
local config = vim.fs.dirname(vim.fn.stdpath('config')) -- ~/.config

local function say(s) io.write(s, '\n') io.flush() end
local function slurp(p)
  local f = io.open(p, 'r')
  if not f then return end
  local s = f:read('*a')
  f:close()
  return s
end
local function exe(p) return vim.fn.executable(p) == 1 end
local function run(cmd, ms)
  local ok, r = pcall(function() return vim.system(cmd, { text = true }):wait(ms or 10000) end)
  return ok and r or { code = 1, stdout = '', stderr = tostring(r) }
end

---------------------------------------------------------------------------
-- ngrok（authtoken がある時だけ。無料でも、決まった URL が1つ自動で付く）
---------------------------------------------------------------------------
local function token_file() return vim.fn.stdpath('config') .. '/ngrok-token' end

function M.ngrok_exe()
  for _, p in ipairs({ vim.fn.stdpath('data') .. '/ngrok/ngrok' .. (vim.fn.has('win32') == 1 and '.exe' or ''), share .. '/ordoch/ngrok/ngrok', 'ngrok', vim.fn.expand('~/.local/bin/ngrok') }) do
    if exe(p) then return p end
  end
end

local function ngrok(conf)
  local ok, y = pcall(vim.json.decode, slurp(config .. '/ordoch/settings.json') or '')
  local ym = ok and type(y) == 'table' and type(y.mcp) == 'table' and y.mcp or {}
  local mine = vim.trim(slurp(token_file()) or '')
  local domain = conf.ngrok_domain
  local token = mine
  if mine == '' then -- ylog の鍵は、ylog で決めたドメインと一緒に使う
    token = vim.trim(slurp(config .. '/ordoch/mcp-ngrok-token') or '')
    domain = domain or (ym.tunnel ~= 'funnel' and ym.domain) or ''
    if domain == '' then return end
  end
  local p = M.ngrok_exe()
  if token == '' or not p then return end
  return { exe = p, domain = type(domain) == 'string' and domain ~= '' and domain:gsub('^https://', ''):gsub('/$', '') or nil, token = token }
end

--- 公式の配布物を almanote の中に入れる。done(true) か done(nil, 理由)
function M.install_ngrok(done)
  local dir = vim.fn.stdpath('data') .. '/ngrok'
  local win, mac = vim.fn.has('win32') == 1, vim.fn.has('mac') == 1
  local machine = (uv.os_uname().machine or ''):lower()
  local arch = (machine:match('aarch64') or machine:match('arm64')) and 'arm64' or 'amd64'
  local name = ('ngrok-v3-stable-%s-%s.%s'):format(win and 'windows' or mac and 'darwin' or 'linux', arch, (win or mac) and 'zip' or 'tgz')
  local file = dir .. '/' .. name
  local function fail(why, r)
    os.remove(file)
    done(nil, why .. vim.trim(r and r.stderr or ''):sub(-200))
  end
  if not exe('curl') then return done(nil, T('curl がありません')) end
  vim.fn.mkdir(dir, 'p')
  vim.system({ 'curl', '-fsSL', '--proto', '=https', '--max-time', '600', '-o', file, 'https://bin.ngrok.com/c/bNyj1mQVY4c/' .. name }, { text = true }, vim.schedule_wrap(function(r)
    if r.code ~= 0 then return fail(T('ngrok をダウンロードできませんでした。ネットにつながっているか確かめてください。') .. ' ', r) end
    -- Mac と Windows の tar は、zip も開ける
    local tar = win and (vim.env.SystemRoot or 'C:/Windows') .. '/System32/tar.exe' or 'tar'
    local ok, err = pcall(vim.system, { tar, '-xf', file, '-C', dir }, { text = true }, vim.schedule_wrap(function(u)
      if u.code ~= 0 then return fail(T('展開できませんでした。') .. ' ', u) end
      os.remove(file)
      if not M.ngrok_exe() then return fail(win and T('ngrok が見つかりません。Windows のセキュリティに消されたかもしれません。保護の履歴で許可してから、もう一度試してください。') or T('展開できませんでした。')) end
      done(true)
    end))
    if not ok then fail(T('展開できませんでした。') .. tostring(err)) end
  end))
end

--- 鍵を、本人だけが読めるファイルに置く
function M.save_token(token)
  vim.fn.mkdir(vim.fn.stdpath('config'), 'p')
  local fd = assert(uv.fs_open(token_file(), 'w', 384))
  uv.fs_write(fd, token .. '\n')
  uv.fs_close(fd)
  uv.fs_chmod(token_file(), 384)
end

---------------------------------------------------------------------------
-- Tailscale
---------------------------------------------------------------------------
--- { cmd, dir }。dir があれば、中に入れたもの（tailscaled も自分で動かす）
local function tailscales()
  local out = {}
  if exe('tailscale') then out[1] = { cmd = { 'tailscale' } } end
  for _, d in ipairs({ share .. '/almanote/tailscale', share .. '/ordoch/tailscale' }) do
    if exe(d .. '/tailscale') and exe(d .. '/tailscaled') then
      out[#out + 1] = { dir = d, cmd = { d .. '/tailscale', '--socket=' .. d .. '/tailscaled.sock' } }
    end
  end
  return out
end

local function with(ts, args) return vim.list_extend(vim.deepcopy(ts.cmd), args) end

--- 状態（Running・NeedsLogin など）と、このパソコンの名前
local function status(ts)
  local ok, j = pcall(vim.json.decode, run(with(ts, { 'status', '--json' })).stdout or '')
  if not ok or type(j) ~= 'table' then return end
  local name = type(j.Self) == 'table' and type(j.Self.DNSName) == 'string' and j.Self.DNSName:gsub('%.$', '') or nil
  return j.BackendState, name
end

--- 中に入れた方の tailscaled を動かす（もう動いていれば何もしない）
local function daemon(ts)
  if not ts.dir or status(ts) then return end
  vim.fn.mkdir(ts.dir .. '/state', 'p')
  local p = vim.system({ ts.dir .. '/tailscaled', '--tun=userspace-networking',
    '--state=' .. ts.dir .. '/state/tailscaled.state', '--socket=' .. ts.dir .. '/tailscaled.sock' }, { stdout = false, stderr = false })
  vim.wait(20000, function()
    local st = status(ts)
    return st ~= nil and st ~= 'NoState' and st ~= 'Starting'
  end, 500)
  return p
end

local function kill(p) if p then pcall(function() p:kill(15) p:wait(3000) end) end end

--- もう入口に使えるものがあるか（動くかどうかは、開いてみないと分からない）
function M.have(conf) return ngrok(conf) ~= nil or #tailscales() > 0 end

--- ログイン済みの Tailscale と、その名前、動かした tailscaled
local function ready()
  for _, ts in ipairs(tailscales()) do
    local d = daemon(ts)
    local st, name = status(ts)
    if st == 'Running' and name then return ts, name, d end
    kill(d)
  end
end

--- 公式の配布物を almanote の中に入れる
local function install()
  if vim.fn.has('mac') == 1 then return nil, T('Mac では、Tailscale のアプリを入れてください: https://tailscale.com/download') end
  local dir = share .. '/almanote/tailscale'
  local arch = (uv.os_uname().machine or ''):match('aarch64') and 'arm64' or 'amd64'
  local base = 'https://pkgs.tailscale.com/stable/'
  local ok, j = pcall(vim.json.decode, run({ 'curl', '-fsSL', base .. '?mode=json' }, 30000).stdout or '')
  local name = ok and type(j) == 'table' and type(j.Tarballs) == 'table' and j.Tarballs[arch]
  if not name then return nil, T('ダウンロード先が分かりませんでした。ネットにつながっているか確かめてください。') end
  vim.fn.mkdir(dir, 'p')
  local tgz = dir .. '/tailscale.tgz'
  if run({ 'curl', '-fsSL', '-o', tgz, base .. name }, 600000).code ~= 0 then return nil, T('ダウンロードできませんでした。') end
  local want = (run({ 'curl', '-fsSL', base .. name .. '.sha256' }, 30000).stdout or ''):match('%x+')
  local got = (run({ 'sha256sum', tgz }, 60000).stdout or ''):match('^%x+')
  if not want or #want ~= 64 or want ~= got then
    os.remove(tgz)
    return nil, T('ファイルが壊れています（sha256 が合いません）。')
  end
  local u = run({ 'tar', '-xzf', tgz, '-C', dir, '--strip-components=1' }, 120000)
  os.remove(tgz)
  if u.code ~= 0 then return nil, T('展開できませんでした。') end
  return { dir = dir, cmd = { dir .. '/tailscale', '--socket=' .. dir .. '/tailscaled.sock' } }
end

--- ブラウザで1回ログインする
local function login(ts)
  local d = daemon(ts)
  local shown = false
  local function out(_, data)
    local url = data and data:match('https://login%.tailscale%.com/%S+')
    if url and not shown then
      shown = true
      vim.schedule(function()
        say(T('\nこの URL をブラウザで開いて、Tailscale にログインしてください（Google や GitHub のアカウントで入れます）:\n\n  ') .. url .. T('\n\n待っています…'))
        pcall(vim.ui.open, url)
      end)
    end
  end
  local errs, done = '', nil
  vim.system(with(ts, { 'up', '--timeout=600s' }), { text = true, stdout = out, stderr = function(e, x) errs = errs .. (x or '') out(e, x) end },
    function(r) done = r.code end)
  vim.wait(620000, function() return done ~= nil end, 200)
  local st = status(ts)
  kill(d)
  if st == 'Running' then return true end
  return nil, T('ログインできませんでした。') .. (ts.dir and '' or T('sudo tailscale up を試してください。')) .. vim.trim(shown and '' or errs)
end

--- 入口を使えるようにする（要る時だけ聞く）
function M.setup(conf)
  if ngrok(conf) then return true end
  if vim.fn.has('win32') == 1 then
    say(T('先に、almanote を開いて g H の「AI とつなぐ」で用意してください。'))
    return false
  end
  local ts, _, d = ready()
  kill(d)
  if ts then return true end
  ts = tailscales()[1]
  local why
  if not ts then
    if uv.os_uname().sysname ~= 'Linux' then
      say(T('外の AI から使うには Tailscale が要ります。https://tailscale.com/download からアプリを入れてログインし、もう一度 almanote mcp web を動かしてください。'))
      return false
    end
    io.write(T('外の AI から使うには、入口になる Tailscale（無料）が要ります。\nalmanote の中に入れます。管理者権限は要らず、このコマンドの間だけ動きます。入れますか？ [Y/n] '))
    io.flush()
    local a = io.read('*l')
    if not a or a:lower():match('^%s*n') then say(T('やめました。')) return false end
    say(T('Tailscale を入れています…'))
    ts, why = install()
    if not ts then say(why) return false end
  end
  local ok
  ok, why = login(ts)
  if not ok then say(why) return false end
  say(T('ログインしました。'))
  return true
end

--- 入口を開く。cb.opened(https://…)・cb.need(url)・cb.closed(理由)
function M.open(conf, port, cb)
  local procs = {}
  local errs = ''
  local function closed() vim.schedule(function() cb.closed(vim.trim(errs):sub(-400)) end) end
  local ng = ngrok(conf)
  if ng then
    local rest = ''
    local cmd = { ng.exe, 'http', 'http://127.0.0.1:' .. port, '--log=stdout', '--log-format=json' }
    if ng.domain then cmd[#cmd + 1] = '--url=https://' .. ng.domain end
    procs[1] = vim.system(cmd, {
      text = true, env = { NGROK_AUTHTOKEN = ng.token }, stderr = function(_, x) errs = errs .. (x or '') end,
      stdout = function(_, data)
        rest = rest .. (data or '')
        for line in rest:gmatch('([^\n]*)\n') do
          local ok, j = pcall(vim.json.decode, line)
          if ok and type(j) == 'table' then
            if j.msg == 'started tunnel' and j.url then vim.schedule(function() cb.opened((j.url:gsub('/$', ''))) end)
            elseif type(j.err) == 'string' and j.err ~= '<nil>' then errs = j.err end
          end
        end
        rest = rest:match('[^\n]*$')
      end,
    }, closed)
  else
    local ts, name, d = ready()
    if d then procs[1] = d end
    if not ts then
      cb.closed(T('Tailscale につながりませんでした。'))
    else
      local seen, open = false, false
      local function out(_, data)
        if not data then return end
        errs = (errs .. data):sub(-2000)
        local url = errs:match('https://login%.tailscale%.com/%S+')
        if url and not seen then
          seen = true
          vim.schedule(function() cb.need(url) end)
        end
        if not open and errs:find('https://' .. name, 1, true) then
          open = true
          vim.schedule(function() cb.opened('https://' .. name) end)
        end
      end
      table.insert(procs, 1, vim.system(with(ts, { 'funnel', tostring(port) }), { text = true, stdout = out, stderr = out }, closed))
      -- 表示の形が変わっていても、閉じずに動いていれば開いたと見る
      vim.defer_fn(function()
        if not open and not seen and not procs[1]:is_closing() then
          open = true
          cb.opened('https://' .. name)
        end
      end, 10000)
    end
  end
  return { close = function() for _, p in ipairs(procs) do kill(p) end end }
end

return M
