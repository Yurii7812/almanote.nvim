-- URL のページから、タイトルとサムネイルの場所を取り出す
local M = {}
local fn = vim.fn

--- 貼られた文字が URL 1つだけなら、それを返す
function M.url(text)
  local url = vim.trim(text)
  if url:match('^https?://[^%s/]+%S*$') and not url:find('[<>"]') then return url end
end

local NAMED = { amp = '&', lt = '<', gt = '>', quot = '"', apos = "'", nbsp = ' ', ndash = '–', mdash = '—', hellip = '…', middot = '·', laquo = '«', raquo = '»', copy = '©', reg = '®', trade = '™', lsquo = '‘', rsquo = '’', ldquo = '“', rdquo = '”', bull = '•', times = '×' }

--- &amp; や &#x3042; を文字に戻す
local function decode(s)
  return (s:gsub('&(#?)(%w+);', function(num, name)
    if num == '' then return NAMED[name] end
    local n = tonumber(name:match('^[xX](%x+)$') or '', 16) or tonumber(name:match('^%d+$') or '')
    if n and n > 0 and n < 0x110000 and not (n >= 0xD800 and n < 0xE000) then return fn.nr2char(n, true) end
  end))
end

--- タグの from 文字目からの属性を読む
local function attributes(html, from)
  local out, i = {}, from
  while true do
    local _, e = html:find('^[%s/]*', i)
    i = e + 1
    local _, ne, name = html:find('^([^%s=/>]+)', i)
    if not name then return out end
    i = ne + 1
    local _, eq = html:find('^%s*=%s*', i)
    local value = ''
    if eq then
      i = eq + 1
      local q = html:sub(i, i)
      if q == '"' or q == "'" then
        local close = html:find(q, i + 1, true)
        if not close then return out end
        value, i = html:sub(i + 1, close - 1), close + 1
      else
        local _, ve, v = html:find('^([^%s>]*)', i)
        value, i = v, ve + 1
      end
    end
    out[name:lower()] = value
  end
end

--- 相対の場所を、ページの URL から見た URL にする
local function resolve(base, to)
  to = vim.trim(to)
  if to:match('^https?://') then return to end
  if to:match('^%a[%w+.-]*:') then return end -- data: など
  local scheme, host = base:match('^(https?:)//([^/?#]+)')
  if not scheme or to == '' then return end
  if to:sub(1, 2) == '//' then return scheme .. to end
  if to:sub(1, 1) == '/' then return scheme .. '//' .. host .. to end
  local dir = base:gsub('[?#].*$', ''):match('^https?://[^/]+(/.*/)') or base:gsub('[?#].*$', ''):match('^https?://[^/]+(/)') or '/'
  return scheme .. '//' .. host .. dir .. to
end

--- 本文に入れられる形のタイトル（リンクや目印を壊す文字は全角に）
function M.title(s)
  s = decode(s):gsub('[%c%s]+', ' ')
  s = vim.trim(s):gsub('%[', '［'):gsub('%]', '］'):gsub('<', '＜'):gsub('>', '＞')
  if fn.strchars(s) > 120 then s = fn.strcharpart(s, 0, 120) .. '…' end
  return s ~= '' and s or nil
end

--- html → { title, image }
function M.parse(html, url, charset)
  charset = charset or html:sub(1, 4096):match('[cC][hH][aA][rR][sS][eE][tT]%s*=%s*["\']?([%w_%-]+)')
  if charset and not charset:lower():match('^utf%-?8$') then
    local c = charset:lower()
    if c == 'shift_jis' or c == 'shift-jis' or c == 'sjis' or c == 'x-sjis' or c == 'windows-31j' then c = 'cp932' end
    local ok, conv = pcall(vim.iconv, html, c, 'utf-8')
    if ok and conv and conv ~= '' then html = conv end
  end
  html = html:gsub('<!%-%-.-%-%->', '')
  local meta, at = {}, 1
  while true do
    local _, e = html:find('<[mM][eE][tT][aA]%s', at)
    if not e then break end
    local a = attributes(html, e)
    local key = (a.property or a.name or ''):lower()
    if a.content and a.content:match('%S') and not meta[key] then meta[key] = a.content end
    at = e + 1
  end
  local title = meta['og:title'] or meta['twitter:title'] or html:match('<[tT][iI][tT][lL][eE][^>]*>(.-)</[tT][iI][tT][lL][eE]') or ''
  local image = meta['og:image'] or meta['og:image:url'] or meta['og:image:secure_url'] or meta['twitter:image'] or meta['twitter:image:src']
  return { title = M.title(title), image = image and resolve(url, decode(image)) or nil }
end

--- md のリンク
function M.link(title, url) return ('[%s](%s)'):format(title, (url:gsub('%(', '%%28'):gsub('%)', '%%29'))) end

local function encode(s) return (s:gsub('[^%w%-_.~]', function(c) return ('%%%02X'):format(c:byte()) end)) end

--- YouTube は、ページよりも確かな専用の入口を使う
local function special(url)
  local host = url:match('^https?://([^/?#]+)'):lower():gsub('^www%.', ''):gsub('^m%.', '')
  if host == 'youtu.be' or host == 'youtube.com' or host == 'music.youtube.com' then
    return 'https://www.youtube.com/oembed?format=json&url=' .. encode(url)
  end
end

local MAX = 3000000 -- 調べるのは頭の 3MB まで。タイトルは初めの方にある

--- done({ title, image }) か、URL の先が画像なら done({ picture = true })、だめなら done(nil)
function M.get(url, done)
  if fn.executable('curl') == 0 then return done(nil) end
  local function curl(to, cb)
    local tmp = fn.tempname()
    vim.system({ 'curl', '-fsSL', '--compressed', '--proto', '=http,https', '--max-time', '20', '--max-filesize', '20000000', '-A', 'Mozilla/5.0',
      '-H', 'Accept-Language: ja,en;q=0.8', '-o', tmp, '-w', '%{url_effective}\n%{content_type}', '--', to }, { text = true }, vim.schedule_wrap(function(r)
      local f = io.open(tmp, 'rb')
      local body = f and f:read(MAX) or ''
      if f then f:close() end
      os.remove(tmp)
      local at, kind = (r.stdout or ''):match('^(.-)\n(.*)$')
      -- 63 は大きすぎて途中で止めた時。それまでの分を調べる
      cb((r.code == 0 or r.code == 63) and body or nil, at, (kind or ''):lower())
    end))
  end
  local function page()
    curl(url, function(body, at, kind)
      if body and kind:match('^image/') then return done({ picture = true }) end
      if not body or not (kind == '' or kind:find('html', 1, true)) then return done(nil) end
      local ok, p = pcall(M.parse, body, at or url, kind:match('charset=["\']?([%w_%-]+)'))
      done(ok and p.title and p or nil)
    end)
  end
  local api_url = special(url)
  if not api_url then return page() end
  curl(api_url, function(body)
    local ok, j = pcall(vim.json.decode, body or '')
    local title = ok and type(j) == 'table' and type(j.title) == 'string' and M.title(j.title)
    if not title then return page() end
    done({ title = title, image = type(j.thumbnail_url) == 'string' and resolve(url, j.thumbnail_url) or nil })
  end)
end

return M
