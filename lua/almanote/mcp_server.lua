-- almanote mcp       パソコンの AI アプリが起動する（標準入出力）
-- almanote mcp web   スマホなど外の AI から使う。bin/almanote が setup（入口の用意）→ serve（待つ）の順に動かす
local here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
package.path = here .. '/?.lua;' .. here .. '/?/init.lua;' .. package.path
local uv = vim.uv
local mode = _G.arg[1]

local conf = {}
local cfile = vim.fn.stdpath('config') .. '/config.lua'
if uv.fs_stat(cfile) then
  local ok, r = pcall(dofile, cfile)
  if ok and type(r) == 'table' then conf = r end
end
local vault = require('almanote.vault')
local dir, missing = vault.find(conf)
dir = dir or not missing and vault.legacy()
if not dir then
  io.stderr:write(missing and 'almanote: vault が見つかりません: ' .. missing .. '\n' or 'almanote: 先に almanote を起動して、vault（置き場所）を決めてください。\n')
  os.exit(1)
end
if mode ~= 'setup' then
  local moved = require('almanote.weeks').migrate(dir)
  if moved then io.stderr:write('almanote: ' .. moved .. '\n') end
end
local srv = require('almanote.mcp').new({
  dir = dir,
  state = vim.fn.stdpath('state') .. '/mcp-added.json',
  lines = conf.lines,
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

if mode == 'setup' then os.exit(require('almanote.tunnel').setup(conf) and 0 or 1) end

if mode ~= 'serve' then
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
local port = tonumber(vim.env.ALMANOTE_MCP_PORT or conf.mcp_port) or 47831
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
  io.stderr:write(('almanote: ポート %d を開けません（%s）。もう動いていませんか。\n'):format(port, tostring(why)))
  os.exit(1)
end

-- Ctrl+C は bin/almanote が受けて、SIGUSR2 で知らせてくる（Neovim は SIGINT をもらうとすぐ落ちて、入口が残るため）
local stop = false
local sig = uv.new_signal()
sig:start('sigusr2', function() stop = true end)

say('外への入口を開いています…')
local tunnel = require('almanote.tunnel').open(conf, port, {
  opened = function(base)
    say('\nつながります。AI アプリのコネクタに、この URL を入れてください（鍵が入っているので、人に見せないでください）:\n\n  ' .. base .. '/mcp/' .. k)
    say('\nこの画面を開いている間だけ使えます。止めるには Ctrl+C。')
  end,
  need = function(url) say('\nTailscale の許可が要ります。この URL をブラウザで開いて、許可してください（1回だけ）:\n\n  ' .. url) end,
  closed = function(why)
    if not stop then io.stderr:write('\nalmanote: 入口が閉じました。' .. why .. '\n') end
    stop = true
  end,
})
while not stop do vim.wait(300, function() return stop end) end
tunnel.close()
os.exit(0)
