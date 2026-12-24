-- スマホの写真や資料を送るページ。AI が頼まれた時にだけ作り、15分で使えなくなる
local lang = require('almanote.lang')
local T = lang.t
local M = {}

M.LIFE = 15 * 60
M.COUNT = 20 -- 1回のページで送れる数

local PAGE = [=[<!doctype html><html lang="%LANG%"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="no-referrer"><title>almanote</title>
<style>:root{color-scheme:light dark}body{font:17px/1.6 system-ui,sans-serif;max-width:30rem;margin:0 auto;padding:2rem 1.25rem}h1{font-size:1.3rem}label{display:block;border:2px dashed #888;border-radius:14px;padding:2.2rem 1rem;text-align:center;font-weight:600}input{position:absolute;opacity:0;width:1px;height:1px}input:focus+span{outline:2px solid}li{overflow-wrap:anywhere}ul{padding-left:1.2rem}</style>
<h1>%TITLE%</h1><label><input id="f" type="file" multiple><span>%PICK%</span></label><ul id="l" aria-live="polite"></ul><p>%NOTE%</p>
<script>const f=document.getElementById('f'),l=document.getElementById('l'),T=%WORDS%;let q=Promise.resolve();
f.onchange=()=>{for(const x of f.files){const li=document.createElement('li');li.textContent=x.name+' … '+T.sending;l.append(li);
q=q.then(async()=>{let m;try{const r=await fetch(location.href,{method:'POST',headers:{'X-Name':encodeURIComponent(x.name),'Content-Type':'application/octet-stream'},body:x});m=r.ok?T.done:(r.status==413?T.big:(await r.text()||T.failed))}catch(e){m=T.failed}li.textContent=x.name+' … '+m})}f.value=''}</script></html>]=]

--- receive(ファイル, 名前) → 入れた行か nil, 理由
function M.new(receive, token)
  local self, pages = {}, {}

  --- 新しいページを作って、その道（/up/…）を返す
  function self.create()
    for t, p in pairs(pages) do if p.till < os.time() then pages[t] = nil end end
    local t = token()
    pages[t] = { till = os.time() + M.LIFE, left = M.COUNT }
    return '/up/' .. t
  end

  function self.find(t, same)
    for k, p in pairs(pages) do
      if same(k, t) then return p.till >= os.time() and p or nil end
    end
  end

  function self.serve(p, method, head, body)
    if method == 'GET' then
      local words = { sending = T('送っています'), done = T('入りました'), big = T('大きすぎます（50MB まで）'), failed = T('送れませんでした') }
      local v = { LANG = lang.code, TITLE = T('almanote に送る'), PICK = T('写真やファイルを選ぶ'), NOTE = T('選ぶとすぐに、今日のジャーナルの一番下に付きます。このページは15分で使えなくなります。'), WORDS = vim.json.encode(words) }
      return '200 OK', (PAGE:gsub('%%(%u+)%%', v)), 'text/html; charset=utf-8',
        "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'\r\nX-Content-Type-Options: nosniff\r\n"
    end
    if method ~= 'POST' then return '405 Method Not Allowed' end
    local plain = 'text/plain; charset=utf-8'
    if p.left <= 0 then return '429 Too Many Requests', T('このページで送れる数を超えました'), plain end
    local name = (head:match('\n[Xx]%-[Nn]ame:%s*([^\r\n]+)') or ''):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)
    local tmp = vim.fn.tempname()
    local f = assert(io.open(tmp, 'wb'))
    f:write(body)
    f:close()
    local ok, line, why = pcall(receive, tmp, name)
    os.remove(tmp)
    if not ok or not line then return '400 Bad Request', ok and why or T('送れませんでした'), plain end
    p.left = p.left - 1
    return '200 OK', 'ok', plain
  end

  return self
end

return M
