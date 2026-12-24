-- 画像やファイルの添付と、画像の表示
--   ・ファイルは <置き場>/attachments/ に写す。本文には普通の md（![](…)・[名前](…)）を1行入れる
--   ・画像は、その行のすぐ下に高さ分の空きを取り、kitty の画像の決まりで端末に直接描く
--     （Konsole・kitty・WezTerm・Ghostty）。ほかの端末では名前だけを出す
local doc = require('almanote.doc')
local T = require('almanote.lang').t
local M = {}
local api, fn, uv = vim.api, vim.fn, vim.uv
local ns = api.nvim_create_namespace('almanote.images')

M.width = 0.5 -- 窓の幅のどのくらいで出すか
M.thumb = 12 -- サムネイルの高さ（行）
M.cell = 0.5 -- 文字1つの横 ÷ 縦

local IMAGE = { png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, avif = true, heic = true, svg = true, tif = true, tiff = true }

function M.is_image(name) return IMAGE[(name:match('%.(%w+)$') or ''):lower()] == true end

--- 画像だけの行なら、そのファイル（attachments/…）
function M.image_line(line) return line:match('^%s*!%[[^%]]*%]%(([^)]+)%)%s*$') end

function M.supported()
  if vim.env.ALMANOTE_IMAGES then return vim.env.ALMANOTE_IMAGES ~= '0' end
  if fn.has('win32') == 1 then return false end -- Windows の端末には、画像が届かない
  if not api.nvim_ui_send or #api.nvim_list_uis() == 0 then return false end
  local e = vim.env
  return (e.KONSOLE_VERSION or e.KITTY_WINDOW_ID or e.WEZTERM_PANE or e.GHOSTTY_RESOURCES_DIR or (e.TERM or ''):find('kitty')) ~= nil
end

---------------------------------------------------------------------------
-- 添付
---------------------------------------------------------------------------
local function unescape(s) return (s:gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)) end

--- 貼られた文字が、このパソコンのファイルの場所だけなら、その並び（端末にファイルを落とした時など）
function M.paths(text)
  text = vim.trim((text:gsub('\r', '')))
  if text == '' or #text > 20000 then return end
  local function file(p)
    p = p:match('^file://[^/]*(/.*)$') and unescape(p:match('^file://[^/]*(/.*)$')) or p
    if fn.has('win32') == 1 then p = p:gsub('^/(%a:)', '%1') end
    if p:sub(1, 1) ~= '/' and not p:match('^%a:[/\\]') then return end
    local st = uv.fs_stat(p)
    return st and st.type == 'file' and p or nil
  end
  if file(text) then return { file(text) } end
  local out, i = {}, 1
  while i <= #text do
    local _, e = text:find('^%s+', i)
    if e then i = e + 1 end
    local word, q = {}, nil
    while i <= #text do
      local c = text:sub(i, i)
      if q then
        if c == q then q = nil else word[#word + 1] = c end
      elseif c == "'" or c == '"' then q = c
      elseif c == '\\' and fn.has('win32') == 0 then i = i + 1 word[#word + 1] = text:sub(i, i)
      elseif c:match('%s') then break
      else word[#word + 1] = c end
      i = i + 1
    end
    local p = file(table.concat(word))
    if not p then return end
    out[#out + 1] = p
  end
  return #out > 0 and out or nil
end

--- attachments/ の中の、まだ無い名前
local function free(dir, name)
  -- md のリンクが切れる文字は _ にする
  name = name:gsub('[%s()%[%]<>#?%%"\'\\]', '_'):gsub('^%.+', '')
  if name == '' then name = 'file' end
  local stem, ext = name:match('^(.+)(%.[^.]+)$')
  stem, ext = stem or name, ext or ''
  local try, n = name, 1
  while uv.fs_stat(dir .. '/' .. try) do
    n = n + 1
    try = stem .. '-' .. n .. ext
  end
  return try
end

local function attachments(root)
  local dir = root .. '/attachments'
  fn.mkdir(dir, 'p')
  return dir
end

--- ファイルを写して、本文に入れる行を返す。だめなら nil, 理由
function M.add_file(root, path)
  local dir, title = attachments(root), vim.fs.basename(path)
  local name = free(dir, title)
  local ok, err = uv.fs_copyfile(path, dir .. '/' .. name, { excl = true })
  if not ok then return nil, title .. T(' を写せませんでした: ') .. tostring(err) end
  if M.is_image(name) then return '![](attachments/' .. name .. ')' end
  return ('[%s](attachments/%s)'):format(title:gsub('[%[%]]', '_'), name)
end

local function add_data(root, data, ext)
  local dir = attachments(root)
  local name = free(dir, os.date('%Y%m%d%H%M%S') .. '.' .. ext)
  local f, err = io.open(dir .. '/' .. name, 'wb')
  if not f then return nil, tostring(err) end
  f:write(data)
  f:close()
  return '![](attachments/' .. name .. ')'
end

--- 中身の頭から、画像の種類を知る（名前の拡張子と中身が違うことがあるため）
function M.kind_of(path)
  local f = io.open(path, 'rb')
  if not f then return end
  local h = f:read(16) or ''
  f:close()
  if h:sub(1, 4) == '\137PNG' then return 'png' end
  if h:sub(1, 3) == '\255\216\255' then return 'jpg' end
  if h:sub(1, 4) == 'GIF8' then return 'gif' end
  if h:sub(1, 4) == 'RIFF' and h:sub(9, 12) == 'WEBP' then return 'webp' end
  if h:sub(5, 12) == 'ftypavif' then return 'avif' end
end

--- 貼られた文字が、画像の URL 1つだけなら、それを返す
function M.image_url(text)
  local url = vim.trim(text)
  if url:match('^https?://%S+$') and M.is_image((url:gsub('[?#].*$', ''))) then return url end
end

--- URL の画像を取ってきて attachments/ に置く。done(本文に入れる行) か done(nil, 理由)
function M.fetch(root, url, done)
  local dir = attachments(root)
  local tmp = dir .. '/.get-' .. uv.hrtime()
  -- 変える道具が無ければ、「webp に変えて」という指定（Discord など）を外して、元の形のままもらう
  local try = { url }
  if not M.can_convert() then
    local plain = url:gsub('([?&])format=webp&?', '%1'):gsub('([?&])quality=lossless&?', '%1'):gsub('[?&]$', '')
    if plain ~= url then table.insert(try, 1, plain) end
  end
  local function finish(why)
    os.remove(tmp)
    done(nil, why)
  end
  local function get(i)
    if fn.executable('curl') == 0 then return finish(T('curl がありません')) end
    vim.system({ 'curl', '-fsSL', '--proto', '=http,https', '--max-time', '30', '--max-filesize', '50000000', '-A', 'Mozilla/5.0', '-o', tmp, '--', try[i] }, {}, vim.schedule_wrap(function(r)
      local ext = r.code == 0 and M.kind_of(tmp)
      if not ext then
        if try[i + 1] then return get(i + 1) end
        return finish(r.code == 0 and T('URL の中身が画像ではありませんでした') or T('画像を取ってこられませんでした'))
      end
      local stem = vim.fs.basename((url:gsub('[?#].*$', ''))):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end):gsub('/', '_'):gsub('%.%w+$', '')
      if fn.strchars(stem) > 60 then stem = fn.strcharpart(stem, 0, 60) end
      local name = free(dir, stem .. '.' .. ext)
      if not uv.fs_rename(tmp, dir .. '/' .. name) then return finish(T('画像を置けませんでした')) end
      done('![](attachments/' .. name .. ')')
    end))
  end
  get(1)
end

--- Mac: 元からある osascript で取り出す
local function mac_clipboard()
  local function run(...) return vim.system({ 'osascript', ... }, { text = true }):wait(10000).stdout or '' end
  local info = run('-e', 'clipboard info')
  if info:find('furl', 1, true) then
    return { ['text/uri-list'] = true }, function()
      return 'file://' .. (vim.trim(run('-e', 'POSIX path of (the clipboard as «class furl»)')):gsub('%%', '%%25'))
    end
  elseif info:find('PNGf', 1, true) or info:find('TIFF', 1, true) then
    return { ['image/png'] = true }, function()
      local tmp = fn.tempname() .. '.png'
      run('-e', ('set f to open for access POSIX file "%s" with write permission'):format(tmp), '-e', 'write (the clipboard as «class PNGf») to f', '-e', 'close access f')
      local f = io.open(tmp, 'rb')
      local s = f and f:read('*a') or ''
      if f then f:close() end
      os.remove(tmp)
      return s
    end
  end
  return {}
end

--- クリップボードにある種類と、取り出す関数
local function clipboard()
  if vim.env.ALMANOTE_CLIPBOARD == '0' then return {} end
  local list, get
  if vim.env.WAYLAND_DISPLAY and fn.executable('wl-paste') == 1 then
    list, get = { 'wl-paste', '--list-types' }, function(t) return { 'wl-paste', '--no-newline', '--type', t } end
  elseif vim.env.DISPLAY and fn.executable('xclip') == 1 then
    list = { 'xclip', '-selection', 'clipboard', '-t', 'TARGETS', '-o' }
    get = function(t) return { 'xclip', '-selection', 'clipboard', '-t', t, '-o' } end
  elseif fn.has('mac') == 1 then
    return mac_clipboard()
  elseif fn.has('win32') == 1 then
    return require('almanote.windows').clipboard()
  else
    return {}
  end
  local types = {}
  for t in (vim.system(list, { text = true }):wait(3000).stdout or ''):gmatch('[^\n]+') do types[t] = true end
  return types, function(t) return vim.system(get(t)):wait(15000).stdout or '' end
end

--- クリップボードの画像を取り出す道具があるか。無ければ、入れ方
function M.missing_tool()
  if vim.env.ALMANOTE_CLIPBOARD == '0' or fn.has('mac') == 1 or fn.has('win32') == 1 then return end
  local wl, x = vim.env.WAYLAND_DISPLAY and fn.executable('wl-paste') == 1, vim.env.DISPLAY and fn.executable('xclip') == 1
  if not wl and not x then return 'sudo apt install ' .. (vim.env.WAYLAND_DISPLAY and 'wl-clipboard' or 'xclip') end
end

--- クリップボードの画像・ファイルを写して、本文に入れる行の並びを返す。文字しか無ければ nil
function M.from_clipboard(root)
  local types, get = clipboard()
  if not get then return end
  if types['text/uri-list'] then
    local uris = {}
    for l in get('text/uri-list'):gmatch('[^\r\n]+') do if l:match('^file://') then uris[#uris + 1] = l end end
    local files = {}
    for _, u in ipairs(uris) do
      local p = M.paths(u)
      if p then files[#files + 1] = p[1] end
    end
    if #files > 0 then return M.add_files(root, files) end
  end
  for _, t in ipairs({ { 'image/png', 'png' }, { 'image/jpeg', 'jpg' }, { 'image/webp', 'webp' }, { 'image/gif', 'gif' } }) do
    if types[t[1]] then
      local data = get(t[1])
      if #data == 0 then return {}, T('画像を取り出せませんでした') end
      local line, why = add_data(root, data, t[2])
      return { line }, why
    end
  end
end

function M.add_files(root, files)
  local out, why = {}, nil
  for _, p in ipairs(files) do
    local line, err = M.add_file(root, p)
    if line then out[#out + 1] = line else why = err end
  end
  return out, why
end

---------------------------------------------------------------------------
-- 送る PNG の用意
---------------------------------------------------------------------------
local function png_size(path)
  local f = io.open(path, 'rb')
  if not f then return end
  local h = f:read(24)
  f:close()
  if not h or #h < 24 or h:sub(2, 4) ~= 'PNG' then return end
  local function be(i)
    local a, b, c, d = h:byte(i, i + 3)
    return ((a * 256 + b) * 256 + c) * 256 + d
  end
  return be(17), be(21)
end

--- 変える道具。無ければ PNG だけ出せる
local function converter(src, png)
  for _, c in ipairs({
    { 'magick', src .. '[0]', '-auto-orient', '-resize', '1000x1000>', png },
    { 'convert', src .. '[0]', '-auto-orient', '-resize', '1000x1000>', png },
    { 'ffmpeg', '-loglevel', 'error', '-y', '-i', src, '-frames:v', '1', '-vf', "scale='min(1000,iw)':-1", png },
    { 'sips', '-s', 'format', 'png', '-Z', '1000', src, '--out', png }, -- Mac に元からある
    { 'gdk-pixbuf-thumbnailer', '-s', '1000', src, png },
  }) do
    if fn.executable(c[1]) == 1 then return c end
  end
end
function M.can_convert() return converter('', '') ~= nil end

local cache = {}
local function prepare(path)
  local st = uv.fs_stat(path)
  if not st then return end
  local key = path .. ':' .. st.mtime.sec .. ':' .. st.size
  if cache[key] ~= nil then return cache[key] or nil end
  local dir = fn.stdpath('cache') .. '/images'
  local png = dir .. '/' .. fn.sha256(key):sub(1, 20) .. '.png'
  if not uv.fs_stat(png) then
    fn.mkdir(dir, 'p')
    local cmd = converter(path, png)
    if cmd then pcall(function() vim.system(cmd):wait(15000) end) end
  end
  local w, h = png_size(png)
  if not w then png = path w, h = png_size(path) end
  cache[key] = w and w > 0 and h > 0 and { png = png, w = w, h = h } or false
  return cache[key] or nil
end

---------------------------------------------------------------------------
-- 場所取りと描画
---------------------------------------------------------------------------
local layout = {} -- buf → { [行] = { rows, cols, img, after, full } }。after は空きのすぐ下に見える行、full は縮めない時の高さ

--- 画像を何行までに縮めるか（nil なら縮めない）。init.lua が、書く画面に合わせて決める
function M.cap(_) end
--- 画像の大きさを、どの窓に合わせるか（nil なら、出ている窓の中で一番狭いもの）
function M.window(_) end
--- その窓のその行の画像は、切れるくらいなら出さないか
function M.skip_cut(_, _) end

--- first〜last 行にある画像の高さの合計と、縮めない時のそれぞれの高さ
function M.rows(buf, first, last)
  local sum, full = 0, {}
  for i, L in pairs(layout[buf] or {}) do
    if i >= first and i <= last then
      sum = sum + L.rows
      full[#full + 1] = L.full
    end
  end
  return sum, full
end

--- lnum 行のすぐ上にある、画像の空きの高さ
function M.gap(buf, lnum)
  local sum = 0
  for _, L in pairs(layout[buf] or {}) do if L.after == lnum then sum = sum + L.rows end end
  return sum
end

--- 高さ full の画像たちを、合わせて room 行に収めるには、1枚を何行までにすればよいか（nil なら縮めなくてよい）
function M.fit(full, room, least)
  table.sort(full)
  for i, h in ipairs(full) do
    local each = math.floor(room / (#full - i + 1))
    if h > each then return math.max(least, each) end
    room = room - h
  end
end

local function text_width(win)
  local i = fn.getwininfo(win)[1]
  return i.width - i.textoff, i
end

--- 画像の行の下に、高さ分の空きを取る
function M.reserve(buf, root, lines)
  if buf == 0 then buf = api.nvim_get_current_buf() end
  local one = M.window(buf)
  local wins = one and { one } or fn.win_findbuf(buf)
  local lay, cap = {}, M.cap(buf)
  if M.supported() and #wins > 0 then
    local tw, wh = math.huge, math.huge
    for _, w in ipairs(wins) do
      tw, wh = math.min(tw, (text_width(w))), math.min(wh, api.nvim_win_get_height(w))
    end
    for i, l in ipairs(lines) do
      local src = M.image_line(l)
      local img = src and not src:match('^%a+:') and prepare(root .. '/' .. src)
      if img then
        local cols = math.max(1, math.min(math.floor(tw * M.width), math.ceil(img.w / 8)))
        local rows = math.max(1, math.floor(cols * M.cell * img.h / img.w + 0.5))
        local most = math.max(1, math.floor(wh * 0.6))
        if doc.is_thumb(l) then most = math.min(most, M.thumb) end
        local full = math.min(rows, most)
        most = math.min(most, cap or most)
        if rows > most then
          rows = most
          cols = math.max(1, math.floor(rows * img.w / img.h / M.cell + 0.5))
        end
        -- 隠れている目印の行がすぐ下にあると、Neovim が空きの高さを数え違えるので、その次の行の上に空きを取る
        local after = i + 1
        while lines[after] and doc.is_mark(lines[after]) do after = after + 1 end
        lay[i] = { rows = rows, cols = cols, img = img, full = full, after = lines[after] and after or i + 1 }
      end
    end
  end
  layout[buf] = lay
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for i, L in pairs(lay) do
    local blank = {}
    for n = 1, L.rows do blank[n] = { { '', 'Normal' } } end
    local above = L.after > i + 1
    api.nvim_buf_set_extmark(buf, ns, (above and L.after or i) - 1, 0, { virt_lines = blank, virt_lines_above = above })
  end
  M.schedule()
end

local ids, next_id, last = {}, 4200, ''
local function send(s) pcall(api.nvim_ui_send, s) end

local function transmit(png)
  if ids[png] then return ids[png] end
  local f = io.open(png, 'rb')
  if not f then return end
  local data = vim.base64.encode(f:read('*a'))
  f:close()
  next_id = next_id + 1
  local out, n = {}, math.ceil(#data / 4096)
  for i = 1, n do
    out[i] = ('\27_G%sm=%d;%s\27\\'):format(i == 1 and ('a=t,f=100,t=d,q=2,i=%d,'):format(next_id) or '', i < n and 1 or 0, data:sub((i - 1) * 4096 + 1, i * 4096))
  end
  send(table.concat(out))
  ids[png] = next_id
  return next_id
end

local function draw(force)
  local out = {}
  for _, win in ipairs(M.hidden and {} or api.nvim_tabpage_list_wins(0)) do
    local lay = layout[api.nvim_win_get_buf(win)]
    if lay and next(lay) and api.nvim_win_get_config(win).relative == '' then
      local _, info = text_width(win)
      local bottom = info.winrow + info.height - 1
      for lnum, L in pairs(lay) do
        local folded = api.nvim_win_call(win, function() return fn.foldclosed(lnum) end) ~= -1
        local first
        if not folded and lnum >= info.topline and lnum <= info.botline then
          -- 行の最後の字の次の段から（長い名前が折り返していても）
          local len = #(api.nvim_buf_get_lines(info.bufnr, lnum - 1, lnum, false)[1] or '')
          local pos = fn.screenpos(win, lnum, math.max(1, len))
          if pos.row > 0 then first = pos.row + 1 end
        elseif not folded and lnum < info.topline and info.topline <= L.after then
          local pos = fn.screenpos(win, L.after, 1)
          if pos.row > 0 then first = pos.row - L.rows end
        end
        if first then
          local over = math.max(0, info.winrow - first)
          local under = math.max(0, first + L.rows - 1 - bottom)
          local seen = L.rows - over - under
          if seen < L.rows and M.skip_cut(win, lnum) then seen = 0 end
          local id = seen > 0 and transmit(L.img.png)
          if id then
            local crop = ''
            if over + under > 0 then
              crop = (',x=0,y=%d,w=%d,h=%d'):format(math.floor(L.img.h * over / L.rows), L.img.w, math.max(1, math.floor(L.img.h * seen / L.rows)))
            end
            out[#out + 1] = ('\0277\27[%d;%dH\27_Ga=p,i=%d,c=%d,r=%d%s,C=1,q=2\27\\\0278'):format(first + over, info.wincol + info.textoff, id, L.cols, seen, crop)
          end
        end
      end
    end
  end
  table.sort(out)
  local now = table.concat(out)
  if now == last and not force then return end
  if last ~= '' then send('\27_Ga=d,d=a,q=2\27\\') end
  if now ~= '' then send(now) end
  last = now
end

local pending, forced = false, false
local function any()
  for _, l in pairs(layout) do if next(l) then return true end end
  return last ~= ''
end
function M.schedule(force)
  forced = forced or force or false
  if pending or not M.supported() or not any() then return end
  pending = true
  vim.defer_fn(function()
    pending = false
    local f = forced
    forced = false
    vim.cmd('redraw')
    draw(f)
  end, 30)
end

--- 端末の文字1つの大きさから、横 ÷ 縦 を知る
local function measure()
  if fn.has('win32') == 1 then return end
  local ok, ffi = pcall(require, 'ffi')
  if not ok then return end
  pcall(ffi.cdef, [[
    struct almanote_winsize { unsigned short row, col, xpixel, ypixel; };
    int open(const char *path, int flags); int close(int fd); int ioctl(int fd, unsigned long req, ...);
  ]])
  for _, p in ipairs({ uv.fs_readlink('/proc/' .. uv.os_getppid() .. '/fd/1') or '', '/dev/tty' }) do
    local fd = p:match('^/dev/') and ffi.C.open(p, 0) or -1
    if fd >= 0 then
      local s = ffi.new('struct almanote_winsize')
      local r = ffi.C.ioctl(fd, fn.has('mac') == 1 and 0x40087468 or 0x5413, s) -- TIOCGWINSZ
      ffi.C.close(fd)
      if r == 0 and s.xpixel > 0 and s.ypixel > 0 and s.col > 0 and s.row > 0 then
        M.cell = (s.xpixel / s.col) / (s.ypixel / s.row)
        return
      end
    end
  end
end

--- redo = 窓の大きさが変わった時に、場所を取り直す関数
function M.setup(redo)
  local g = api.nvim_create_augroup('almanote.media', { clear = true })
  pcall(measure)
  api.nvim_create_autocmd({ 'VimResized', 'WinResized' }, { group = g, callback = function()
    pcall(measure)
    redo()
    M.schedule(true)
  end })
  api.nvim_create_autocmd({ 'WinScrolled', 'BufWinEnter', 'WinEnter', 'FocusGained' }, { group = g, callback = function() M.schedule(true) end })
  api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'ModeChanged' }, { group = g, callback = function() M.schedule() end })
  -- 長いお知らせで画面が押し上がると、端末の中で画像も一緒に動く（押し上がると v:scrollstart に印が残る）
  api.nvim_create_autocmd('SafeState', { group = g, callback = function()
    if vim.v.scrollstart ~= '' then
      vim.v.scrollstart = ''
      M.schedule(true)
    end
  end })
  -- 画面が何行も書き直された時（消えていることがある）も描き直す
  local n = 0
  api.nvim_set_decoration_provider(api.nvim_create_namespace('almanote.images.watch'), {
    on_start = function() n = 0 end,
    on_win = function(_, _, buf) return layout[buf] ~= nil and next(layout[buf]) ~= nil end,
    on_line = function() n = n + 1 end,
    on_end = function() if n > 1 then vim.schedule(function() M.schedule(true) end) end end,
  })
  api.nvim_create_autocmd('BufWipeout', { group = g, callback = function(a) layout[a.buf] = nil end })
  api.nvim_create_autocmd('VimLeavePre', { group = g, callback = function()
    if next(ids) then send('\27_Ga=d,d=A,q=2\27\\') end
  end })
end

return M
