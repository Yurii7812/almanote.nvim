-- 外の AI（MCP）と、スマホの送信ページを受ける、小さな HTTP の入口。127.0.0.1 だけで待つ
local uv = vim.uv
local M = {}

local ORIGINS = { ['https://claude.ai'] = true, ['https://chatgpt.com'] = true }
local MCP_MAX = 2 * 1024 * 1024

--- 長さと中身を、かかる時間が変わらないように比べる
local function same(a, b)
  if #a ~= #b then return false end
  local r = 0
  for i = 1, #a do r = bit.bor(r, bit.bxor(a:byte(i), b:byte(i))) end
  return r == 0
end

function M.token() return (uv.random(32):gsub('.', function(c) return ('%02x'):format(c:byte()) end)) end

--- o = { port, key, handle = function(body) → 返事, upload = upload.new() の戻り値 }
function M.listen(o)
  local server = uv.new_tcp()
  local ok, why = server:bind('127.0.0.1', o.port)
  if ok then ok, why = server:listen(32, function()
    local c = uv.new_tcp()
    server:accept(c)
    local head, len, got, parts = nil, 0, 0, {}
    local first = ''
    local function send(code, text, kind, extra)
      if c:is_closing() then return end
      c:write(('HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n%s\r\n%s'):format(code, kind or 'application/json', #(text or ''), extra or '', text or ''),
        function() if not c:is_closing() then c:close() end end)
    end
    local method, path, up
    local function finish()
      c:read_stop()
      local body = table.concat(parts):sub(1, len)
      vim.schedule(function()
        local good, a, b, k, e = pcall(function()
          if up then return o.upload.serve(up, method, head, body) end
          local res = o.handle(body)
          return res and '200 OK' or '202 Accepted', res
        end)
        if not good then return send('400 Bad Request') end
        send(a, b, k, e)
      end)
    end
    c:read_start(function(err, chunk)
      if err or not chunk then if not c:is_closing() then c:close() end return end
      if not head then
        first = first .. chunk
        local e = first:find('\r\n\r\n', 1, true)
        if not e then if #first > 65536 then c:close() end return end
        head = first:sub(1, e - 1)
        method, path = head:match('^(%u+)%s+([^%s?]+)')
        path = path or ''
        len = tonumber(head:lower():match('\ncontent%-length:%s*(%d+)')) or 0
        local token = path:match('^/up/(%x+)$')
        up = token and o.upload and o.upload.find(token, same)
        if not up then
          local origin = head:match('\n[Oo]rigin:%s*([^\r\n]+)')
          if not same(path, '/mcp/' .. o.key) or (origin and not ORIGINS[origin]) then c:read_stop() return send('404 Not Found') end
          if method ~= 'POST' then c:read_stop() return send('405 Method Not Allowed') end
        end
        if len > (up and require('almanote.attach').MAX or MCP_MAX) then c:read_stop() return send('413 Content Too Large') end
        chunk = first:sub(e + 4)
      end
      parts[#parts + 1] = chunk
      got = got + #chunk
      if got >= len then finish() end
    end)
  end) end
  if not ok then return nil, why end
  return server
end

return M
