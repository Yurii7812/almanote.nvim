-- almanote mcp       パソコンの AI アプリが起動する（標準入出力）
-- almanote mcp web   スマホなど外の AI から使う。bin/almanote が setup（入口の用意）→ serve（待つ）の順に動かす
local here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
package.path = here .. '/?.lua;' .. here .. '/?/init.lua;' .. package.path
local uv = vim.uv
local mode = _G.arg[1]

local settings, lang = require('almanote.settings'), require('almanote.lang')
local conf = settings.load()
lang.set(conf.lang)
local T = lang.t
if mode and vim.fn.has('win32') == 1 then
  io.stderr:write('almanote: ' .. T('Windows では、スマホなど外からの接続（mcp web）はまだ使えません。') .. '\n')
  os.exit(1)
end
local vault = require('almanote.vault')
local dir, missing = vault.find(conf)
dir = dir or not missing and vault.legacy()
if not dir then
  io.stderr:write(missing and 'almanote: ' .. T('vault が見つかりません: ') .. missing .. '\n' or 'almanote: ' .. T('先に almanote を起動して、vault（置き場所）を決めてください。\n'))
  os.exit(1)
end
if mode ~= 'setup' then
  local moved = require('almanote.weeks').migrate(dir)
  if moved then io.stderr:write('almanote: ' .. moved .. '\n') end
end
local base, upload -- 外から見える URL と、送るページ（mcp web の時だけ）
local srv = require('almanote.mcp').new({
  dir = dir,
  state = vim.fn.stdpath('state') .. '/mcp-added.json',
  conf = function() return (settings.load()) end,
  files = mode ~= 'serve',
  page = function() return base and base .. upload.create() end,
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

local http = require('almanote.http')
--- 鍵（32 バイトの乱数。本人だけが読めるファイル）
local function key()
  local p = vim.fn.stdpath('config') .. '/mcp-key'
  local f = io.open(p, 'r')
  local k = f and vim.trim(f:read('*a')) or ''
  if f then f:close() end
  if #k >= 64 then return k end
  k = http.token()
  vim.fn.mkdir(vim.fn.stdpath('config'), 'p')
  local fd = assert(uv.fs_open(p, 'w', 384))
  uv.fs_write(fd, k)
  uv.fs_close(fd)
  uv.fs_chmod(p, 384)
  return k
end

local k = key()
local port = tonumber(vim.env.ALMANOTE_MCP_PORT or conf.mcp_port) or 47831
upload = require('almanote.upload').new(srv.receive, http.token)
local bound, why = http.listen({ port = port, key = k, handle = handle, upload = upload })
if not bound then
  io.stderr:write(('almanote: ' .. T('ポート %d を開けません（%s）。もう動いていませんか。\n')):format(port, tostring(why)))
  os.exit(1)
end

-- Ctrl+C は bin/almanote が受けて、SIGUSR2 で知らせてくる（Neovim は SIGINT をもらうとすぐ落ちて、入口が残るため）
local stop = false
local sig = uv.new_signal()
sig:start('sigusr2', function() stop = true end)

say(T('外への入口を開いています…'))
local tunnel = require('almanote.tunnel').open(conf, port, {
  opened = function(url)
    base = url
    say(T('\nつながります。AI アプリのコネクタに、この URL を入れてください（鍵が入っているので、人に見せないでください）:\n\n  ') .. base .. '/mcp/' .. k)
    say(T('\nこの画面を開いている間だけ使えます。止めるには Ctrl+C。'))
  end,
  need = function(url) say(T('\nTailscale の許可が要ります。この URL をブラウザで開いて、許可してください（1回だけ）:\n\n  ') .. url) end,
  closed = function(why)
    if not stop then io.stderr:write('\nalmanote: ' .. T('入口が閉じました。') .. why .. '\n') end
    stop = true
  end,
})
while not stop do vim.wait(300, function() return stop end) end
tunnel.close()
os.exit(0)
