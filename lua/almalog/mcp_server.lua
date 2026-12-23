-- almalog mcp       パソコンの AI アプリが起動する（標準入出力）
-- almalog mcp web   スマホなど外の AI から使う（鍵付きの HTTP。Tailscale があれば外に開く）。Ctrl+C で止まる
local here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
package.path = here .. '/?.lua;' .. here .. '/?/init.lua;' .. package.path
local uv = vim.uv
local web = _G.arg[1] == 'web'

local conf = {}
local cfile = vim.fn.stdpath('config') .. '/config.lua'
if uv.fs_stat(cfile) then
  local ok, r = pcall(dofile, cfile)
  if ok and type(r) == 'table' then conf = r end
end
local dir = vim.env.ALMALOG_DIR or conf.dir or '~/almalog'
local srv = require('almalog.mcp').new({
  dir = (vim.fs.normalize(vim.fn.fnamemodify(vim.fn.expand(dir), ':p')):gsub('/$', '')),
  state = vim.fn.stdpath('state') .. '/mcp-added.json',
  today = function() return os.date('%Y-%m-%d') end,
})

local function handle(body)
  local ok, msg = pcall(vim.json.decode, body, { luanil = { object = true, array = true } })
  if not ok then return vim.json.encode({ jsonrpc = '2.0', id = vim.NIL, error = { code = -32700, message = 'parse error' } }) end
  local out
  if vim.islist(msg) and #msg > 0 then
    out = {}
    for _, m in ipairs(msg) do out[#out + 1] = srv.rpc(m) end
    if #out == 0 then out = nil end
  else
    out = srv.rpc(msg)
  end
  return out and vim.json.encode(out)
end

if not web then
  for line in io.lines() do
    if line:match('%S') then
      local res = handle(line)
      if res then io.write(res, '\n') io.flush() end
    end
  end
  return
end

local function say(s) io.write(s, '\n') io.flush() end

--- 鍵（32 バイトの乱数。本人だけが読めるファイル）
local function key()
  local p = vim.fn.stdpath('config') .. '/mcp-key'
  local f = io.open(p, 'r')
  local k = f and vim.trim(f:read('*a')) or ''
  if f then f:close() end
  if #k >= 64 then return k end
  k = uv.random(32):gsub('.', function(c) return ('%02x'):format(c:byte()) end)
  vim.fn.mkdir(vim.fn.stdpath('config'), 'p')
  local fd = assert(uv.fs_open(p, 'w', 384))
  uv.fs_write(fd, k)
  uv.fs_close(fd)
  uv.fs_chmod(p, 384)
  return k
end

local k = key()
local port = tonumber(vim.env.ALMALOG_MCP_PORT or conf.mcp_port) or 47831
local ORIGINS = { ['https://claude.ai'] = true, ['https://chatgpt.com'] = true }

local function same(a, b)
  if #a ~= #b then return false end
  local r = 0
  for i = 1, #a do r = bit.bor(r, bit.bxor(a:byte(i), b:byte(i))) end
  return r == 0
end

local server = uv.new_tcp()
local bound, why = server:bind('127.0.0.1', port)
if bound then bound, why = server:listen(32, function()
  local c = uv.new_tcp()
  server:accept(c)
  local buf = ''
  c:read_start(function(err, chunk)
    if err or not chunk then if not c:is_closing() then c:close() end return end
    buf = buf .. chunk
    local he = buf:find('\r\n\r\n', 1, true)
    if not he then if #buf > 65536 then c:close() end return end
    local head = buf:sub(1, he - 1)
    local len = tonumber(head:lower():match('\ncontent%-length:%s*(%d+)')) or 0
    if len > 2 * 1024 * 1024 then return c:close() end
    if #buf < he + 3 + len then return end
    c:read_stop()
    local body = buf:sub(he + 4, he + 3 + len)
    local method, path = head:match('^(%u+)%s+([^%s?]+)')
    local origin = head:match('\n[Oo]rigin:%s*([^\r\n]+)')
    local function send(code, text)
      c:write(('HTTP/1.1 %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s'):format(code, #(text or ''), text or ''), function() c:close() end)
    end
    if not same(path or '', '/mcp/' .. k) or (origin and not ORIGINS[origin]) then return send('404 Not Found') end
    if method ~= 'POST' then return send('405 Method Not Allowed') end
    vim.schedule(function()
      local ok, res = pcall(handle, body)
      if not ok then return send('400 Bad Request') end
      if not res then return send('202 Accepted') end
      send('200 OK', res)
    end)
  end)
end) end
if not bound then
  io.stderr:write(('almalog: ポート %d を開けません（%s）。もう動いていませんか。\n'):format(port, tostring(why)))
  os.exit(1)
end

local procs, stop = {}, false
for _, s in ipairs({ 'sigint', 'sigterm', 'sighup' }) do uv.new_signal():start(s, function() stop = true end) end

--- 使える tailscale（元からあるもの、無ければ ylog が入れたもの）と、このパソコンの名前
local function tailscale()
  local function status(cmd)
    local ok, r = pcall(function() return vim.system(vim.list_extend(vim.deepcopy(cmd), { 'status', '--json' }), { text = true }):wait(8000) end)
    local okj, j = pcall(vim.json.decode, ok and r.stdout or '')
    if okj and type(j) == 'table' and j.BackendState == 'Running' and j.Self and j.Self.DNSName then return (j.Self.DNSName:gsub('%.$', '')) end
  end
  if vim.fn.executable('tailscale') == 1 then
    local name = status({ 'tailscale' })
    if name then return { 'tailscale' }, name end
  end
  local own = vim.fs.dirname(vim.fn.stdpath('data')) .. '/ordoch/tailscale'
  if vim.fn.executable(own .. '/tailscale') == 0 then return end
  local cmd = { own .. '/tailscale', '--socket=' .. own .. '/tailscaled.sock' }
  local name = status(cmd)
  if not name then
    procs[#procs + 1] = vim.system({ own .. '/tailscaled', '--tun=userspace-networking', '--state=' .. own .. '/state/tailscaled.state', '--socket=' .. own .. '/tailscaled.sock' }, { stdout = false, stderr = false })
    vim.wait(20000, function() name = status(cmd) return name ~= nil or stop end, 1000)
  end
  if name then return cmd, name end
end

say('準備しています…')
local cmd, name = tailscale()
if cmd then
  local function out(_, data)
    local url = data and data:match('https://login%.tailscale%.com/%S+')
    if url then vim.schedule(function() say('\nTailscale で外に開く許可が要ります。この URL を開いてください:\n  ' .. url) end) end
  end
  local errs = ''
  procs[#procs + 1] = vim.system(vim.list_extend(cmd, { 'funnel', tostring(port) }), {
    text = true, stdout = out, stderr = function(e, d) errs = errs .. (d or '') out(e, d) end,
  }, function(r)
    if not stop then
      stop = true
      io.stderr:write('almalog: Tailscale の入口が閉じました。' .. vim.trim(errs) .. '\n')
    end
  end)
  say('\nAI アプリのコネクタに、この URL を入れてください（鍵が入っているので、人に見せないでください）:\n  https://' .. name .. '/mcp/' .. k)
else
  say('\nTailscale が見つからないか、ログインしていないので、まだ外からは使えません。')
  say('このパソコンの中だけの URL:\n  http://127.0.0.1:' .. port .. '/mcp/' .. k)
  say('ngrok を使うなら、別の画面で:\n  ngrok http ' .. port .. '\nで出た https://… の後ろに /mcp/（上と同じ鍵）を付けたものが、コネクタの URL です。')
end
say('\nこの画面を開いている間だけ使えます。止めるには Ctrl+C。')
while not stop do vim.wait(300, function() return stop end) end
for _, p in ipairs(procs) do pcall(function() p:kill(15) p:wait(2000) end) end
os.exit(0)
