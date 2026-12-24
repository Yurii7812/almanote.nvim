-- AI やスマホから届いた画像・資料を attachments/ に置く。開いた時に動いてしまう種類（プログラムやページ）は受け取らない
local media = require('almanote.media')
local T = require('almanote.lang').t
local M = {}
local uv, fn = vim.uv, vim.fn

M.MAX = 50 * 1024 * 1024

local DOC = {}
for e in ('pdf txt md csv tsv json rtf doc docx xls xlsx ppt pptx odt ods odp pages numbers key epub zip mp3 m4a aac wav ogg opus flac mp4 mov m4v webm mkv'):gmatch('%S+') do DOC[e] = true end
local TYPE = { ['application/pdf'] = 'pdf', ['text/plain'] = 'txt', ['text/markdown'] = 'md', ['text/csv'] = 'csv', ['application/json'] = 'json', ['application/epub+zip'] = 'epub', ['application/zip'] = 'zip', ['audio/mpeg'] = 'mp3', ['audio/mp4'] = 'm4a', ['video/mp4'] = 'mp4', ['image/heic'] = 'heic', ['image/svg+xml'] = 'svg' }

local function ext_of(name) return (name:match('%.(%w+)$') or ''):lower() end
local function ok_ext(e) return DOC[e] == true or media.is_image('x.' .. e) end

--- 本文やファイル名に使える形にした名前
function M.name(s)
  s = vim.fs.basename((tostring(s or ''):gsub('\\', '/'))):gsub('[%c<>]', ''):gsub('^[%.%s]+', '')
  local stem, ext = s:match('^(.-)(%.%w+)$')
  stem, ext = stem or s, ext or ''
  if fn.strchars(stem) > 60 then stem = fn.strcharpart(stem, 0, 60) end
  return (stem == '' and 'file' or stem) .. ext
end

--- tmp（中身）を name として置き、本文に入れる行を返す。だめなら nil, 理由
function M.put(root, tmp, name)
  local st = uv.fs_stat(tmp)
  if not st or st.type ~= 'file' or st.size == 0 then return nil, T('中身がありません') end
  if st.size > M.MAX then return nil, T('大きすぎます（50MB まで）') end
  name = M.name(name)
  local real = media.kind_of(tmp) -- 画像は、名前より中身を信じる
  local ext = ext_of(name)
  if real and ext ~= real and not (real == 'jpg' and ext == 'jpeg') then name = name:gsub('%.%w+$', '') .. '.' .. real end
  if not ok_ext(ext_of(name)) then return nil, name .. T(' は付けられない種類です（画像・PDF・文書・音声・動画だけ）') end
  local dir = fn.tempname()
  fn.mkdir(dir, 'p')
  local line, why
  local ok, err = uv.fs_copyfile(tmp, dir .. '/' .. name)
  if ok then line, why = media.add_file(root, dir .. '/' .. name) else why = tostring(err) end
  os.remove(dir .. '/' .. name)
  uv.fs_rmdir(dir)
  return line, why
end

--- 家の中（このパソコンや LAN）の宛先か
function M.private(ip)
  ip = ip:lower():gsub('^::ffff:', '')
  local a, b = ip:match('^(%d+)%.(%d+)%.')
  a, b = tonumber(a), tonumber(b)
  if a then
    return a == 0 or a == 10 or a == 127 or a >= 224 or (a == 169 and b == 254) or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) or (a == 100 and b >= 64 and b <= 127)
  end
  return ip == '' or ip == '::' or ip == '::1' or ip:match('^f[cd]') ~= nil or ip:match('^fe[89ab]') ~= nil
end

--- URL の画像や資料を取ってくる
function M.url(root, url, inside)
  if not url:match('^https?://[^%s]+$') then return nil, T('url は http か https の URL にしてください') end
  if fn.executable('curl') == 0 then return nil, T('curl がありません') end
  local tmp = fn.tempname()
  local r = vim.system({ 'curl', '-fsSL', '--proto', '=http,https', '--max-redirs', '5', '--max-time', '40', '--max-filesize', tostring(M.MAX), '-A', 'Mozilla/5.0',
    '-o', tmp, '-w', '%{remote_ip}\n%{content_type}\n%{url_effective}', '--', url }, { text = true }):wait(45000)
  local ip, kind, last = (r.stdout or ''):match('^(.-)\n(.-)\n(.*)$')
  local line, why
  if r.code ~= 0 then why = T('取ってこられませんでした')
  elseif not inside and not vim.env.HTTPS_PROXY and not vim.env.https_proxy and M.private(ip or '') then why = T('このパソコンや家の中の URL からは取ってこられません')
  else
    kind = kind:lower():match('^[^;%s]*') or ''
    if kind:find('html', 1, true) then why = T('ページの URL です。画像やファイルそのものの URL を渡すか、ページならリンクとして文章に入れてください')
    else
      local name = last:gsub('[?#].*$', ''):gsub('^%a+://[^/]*/?', ''):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)
      name = M.name(name)
      if not ok_ext(ext_of(name)) and TYPE[kind] then name = name .. '.' .. TYPE[kind] end
      line, why = M.put(root, tmp, name)
    end
  end
  os.remove(tmp)
  return line, why
end

--- このパソコンの中のファイル。隠しフォルダ（鍵などがある）の中は断る
function M.path(root, path)
  path = path:gsub('^file://', '')
  if path:sub(1, 2) == '~/' then path = uv.os_homedir() .. path:sub(2) end
  local real = (path:sub(1, 1) == '/' or path:match('^%a:[/\\]')) and uv.fs_realpath(path)
  if real then real = vim.fs.normalize(real) end
  if not real then return nil, T('ファイルが見つかりません。path は / から始まる場所にしてください') end
  if real:find('/%.') then return nil, T('隠しフォルダや隠しファイルは付けられません') end
  return M.put(root, real, vim.fs.basename(path))
end

return M
