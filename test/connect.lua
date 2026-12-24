-- nvim -l test/connect.lua
-- 「AI とつなぐ」を、偽の ngrok で最後まで試す。ネットには出ない。偽物は ALMANOTE_FAKE_NGROK（無ければその場で作る。Windows では要る）
local fn = vim.fn
if fn.executable('curl') == 0 and not vim.env.ALMANOTE_FAKE_NGROK then return print('つなぐ: 飛ばした') end
local root, src = vim.fs.normalize(fn.tempname()), vim.fs.normalize(fn.getcwd())
local win = fn.has('win32') == 1
local PORT = 47997
fn.mkdir(root .. '/bin', 'p')
if vim.env.ALMANOTE_FAKE_NGROK then vim.uv.fs_copyfile(vim.env.ALMANOTE_FAKE_NGROK, root .. '/bin/ngrok' .. (win and '.exe' or ''))
else
  fn.writefile({ '#!/bin/sh', 'echo $$ > ' .. root .. '/pid', 'echo "$@" > ' .. root .. '/args',
    [[case "$NGROK_AUTHTOKEN" in *bad) echo '{"lvl":"eror","msg":"failed","err":"authentication failed ERR_NGROK_107"}'; exit 1;; esac]],
    [[echo '{"lvl":"info","msg":"started tunnel","url":"https://fake-name.ngrok-free.dev"}']], 'exec sleep 600' }, root .. '/bin/ngrok')
  vim.uv.fs_chmod(root .. '/bin/ngrok', 493)
end
local env = { NVIM_APPNAME = 'almanote', ALMANOTE_NO_IME = '1', ALMANOTE_CLIPBOARD = '0', ALMANOTE_MCP_PORT = tostring(PORT), PATH = root .. '/bin' .. (win and ';' or ':') .. vim.env.PATH, NO_PROXY = '*' }
for _, k in ipairs({ 'CONFIG', 'DATA', 'STATE', 'CACHE' }) do env['XDG_' .. k .. '_HOME'] = root .. '/' .. k end
local conf = root .. '/CONFIG/almanote'
fn.mkdir(conf, 'p')
fn.mkdir(root .. '/vault', 'p')
fn.writefile({ root .. '/vault', 'keep' }, conf .. '/vault')
fn.writefile({ '{"lang":"ja"}' }, conf .. '/settings.json')

local ch
local function call(name, ...) return vim.rpcrequest(ch, 'nvim_' .. name, ...) end
local function lua(s) return call('exec_lua', s, {}) end
local function screen() return table.concat(call('buf_get_lines', 0, 0, -1, false), '\n') end
local function sees(text)
  assert(vim.wait(20000, function() return screen():find(text, 1, true) ~= nil end, 50), text .. '\n--- 出ていたもの ---\n' .. screen())
end
local function start()
  ch = fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', src .. '/init.lua' }, { rpc = true, env = env })
  vim.wait(800)
  lua('opened = {} vim.ui.open = function(u) table.insert(opened, u) end')
end
--- 外の AI の代わりに話しかける
local id = 0
local function ai(method, params)
  id = id + 1
  local key = fn.readfile(conf .. '/mcp-key')[1]
  local body = vim.json.encode({ jsonrpc = '2.0', id = id, method = method, params = params })
  local got
  local c = vim.uv.new_tcp()
  local out = ''
  c:connect('127.0.0.1', PORT, function(err)
    if err then got = '' return c:close() end
    c:write(('POST /mcp/%s HTTP/1.1\r\nHost: x\r\nContent-Length: %d\r\n\r\n%s'):format(key, #body, body))
    c:read_start(function(_, d) if d then out = out .. d else got = out if not c:is_closing() then c:close() end end end)
  end)
  vim.wait(8000, function() return got ~= nil end)
  return got or ''
end

local tok = ('2abcDEF'):rep(4) .. '_' .. ('9xyz'):rep(5)
start()
lua("require('almanote').connect()")
sees('無料の ngrok')
call('input', '<CR>')
sees('Your Authtoken')
assert(lua('return opened[1]') == 'https://dashboard.ngrok.com/get-started/your-authtoken')
call('paste', 'ちがう文字', false, -1)
sees('ngrok の鍵ではないようです')
call('paste', tok .. 'bad', false, -1)
sees('鍵（authtoken）が違うようです')
call('paste', '  ngrok config add-authtoken ' .. tok .. '\n', false, -1)
sees('入口ができました')
assert(fn.readfile(conf .. '/ngrok-token')[1] == tok)
sees('https://fake-name.ngrok-free.dev/mcp/')
assert(ai('initialize', { protocolVersion = '2025-06-18', clientInfo = { name = 'Claude' } }):find('almanote', 1, true))
sees('つながりました！（Claude）')
local add = { name = 'add_journal', arguments = { topics = { 'テスト' } } }
ai('tools/call', add) -- 初めはマニュアルが返る
assert(not screen():find('今日のジャーナルに入れました', 1, true))
ai('tools/call', add)
sees('今日のジャーナルに入れました')
call('input', '<CR>')
sees('テスト') -- 今日のジャーナルに戻っていて、入った言葉が見える
assert(lua("return require('almanote.settings').load().web") == true)
-- almanote を終わると、入口も ngrok も閉じる
local function closed() return ai('ping') == '' end
assert(not closed())
fn.jobstop(ch)
assert(vim.wait(15000, closed, 300), '入口が残っている')
if not win then assert(vim.wait(5000, function() return vim.uv.kill(tonumber(fn.readfile(root .. '/pid')[1]), 0) ~= 0 end, 100), 'ngrok が残っている') end
-- 次に開くと、何もしなくてもつながる。設定で切れる
start()
assert(vim.wait(15000, function() return not closed() end, 300), '開いただけではつながらない')
lua("local a = require('almanote') a.config.web = false a.web()")
assert(vim.wait(15000, closed, 300), '切れない')
fn.jobstop(ch)
vim.wait(300)
fn.delete(root, 'rf')
print('つなぐ: ok')
