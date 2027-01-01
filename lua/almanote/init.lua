-- almanote: 書く → 目次 → 週 → 月
local dates = require('almanote.dates')
local doc = require('almanote.doc')
local paging = require('almanote.paging')

local tree = require('almanote.tree')
local media = require('almanote.media')
local pick = require('almanote.pick')
local stamp = require('almanote.stamp')
local web = require('almanote.web')

local lang = require('almanote.lang')
local T = lang.t
local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace('almanote')
local ns_dim = api.nvim_create_namespace('almanote.dim')
local ns_label = api.nvim_create_namespace('almanote.label')
local labels -- 書く画面の、ブロックの見出し

M.config = vim.tbl_extend('force', vim.deepcopy(require('almanote.settings').DEFAULT), {
  dir = '~/almanote',
  keys = { today = 'gj', write = 'gm', up = 'gu', top = 'gi', top_side = 'gI', prev = 'gh', next = 'gl', search = 'gs', new = 'gn', block = 'gr', rename = 'gy', rename_all = 'gY', entry = 'ga', entry_auto = 'gA', media = 'gM', settings = 'gT', quick = 'gt', rule = '<C-l>', bottom = '<C-j>', topic_prev = '[', topic_next = ']', finish = '<C-q>', size = '<C-g>' },
})

-- 書く画面（2画面）の状態。kind = 'toc'（ジャーナル｜目次）か 'up'（下のファイル｜週・月・年・index）
local S
local busy = false
local write_at_end
local tell_soon

local function say(msg) vim.notify('almanote: ' .. msg) end
local function path(name) return M.dir .. '/' .. name .. '.md' end

--- このファイルの名前（2026-12-23 など）。almanote のファイルでなければ nil
local function name_of(buf)
  local p = vim.fs.normalize(api.nvim_buf_get_name(buf))
  if vim.fs.dirname(p) ~= M.dir then return end
  local n = vim.fs.basename(p):match('^(.*)%.md$')
  return n and dates.kind(n) and n or nil
end

---------------------------------------------------------------------------
-- 保存（自動）
---------------------------------------------------------------------------
local base = {} -- 最後にファイルと同じだった時の中身
local after_sync = function() end
local linked = {} -- 親のファイルと、もうつないだもの

local function buf_lines(buf) return api.nvim_buf_get_lines(buf, 0, -1, false) end

--- 行ごとの時刻。本文とは別に持ち、ファイルに書く時に行の先頭へ入れる
local times = {} -- buf → { { t = 文字, c = 時刻 } }
local gone = {} -- buf → 消えた行の時刻

--- 今の中身に合わせて、行ごとの時刻を進める
local function track(buf)
  local lines = buf_lines(buf)
  gone[buf] = gone[buf] or {}
  times[buf] = times[buf] and stamp.update(times[buf], lines, stamp.now(), gone[buf]) or stamp.parse(lines)
  return times[buf]
end

local tocs = {} -- buf → 番号ごとの目次の文（引用を合わせた時のもの）
local named = {} -- buf → 「##」の見出し（引用を合わせた時のもの）
local heads = {} -- buf → 「##」の見出しの名前（目次と合わせた時のもの）
local function titles(lines) return vim.tbl_map(function(a) return a.title end, doc.anchors(lines)) end
local trail = {} -- 移動する前の場所
local function toc_texts(lines)
  local out = {}
  for _, it in ipairs(doc.parse_lines(lines).items) do
    local _, len = doc.item(lines[it.lnum])
    out[it.id] = out[it.id] or {}
    table.insert(out[it.id], doc.title(lines[it.lnum]:sub(len + 1)))
  end
  return out
end

--- 開いたばかりのファイルから時刻を外して、別に持つ
local function load(buf)
  local p = api.nvim_buf_get_name(buf)
  vim.bo[buf].autoread = false -- 外で変わった時は、読み直さずに sync で合わせる
  times[buf], gone[buf] = tree.entries(p) or stamp.parse(buf_lines(buf)), {}
  local lines = stamp.texts(times[buf])
  if not vim.deep_equal(lines, buf_lines(buf)) then
    local levels = vim.bo[buf].undolevels
    vim.bo[buf].undolevels = -1
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].undolevels = levels
    vim.bo[buf].modified = false
    -- 取り消しの記録は、時刻を外した中身に合わせてある
    local undo = fn.undofile(p)
    if vim.o.undofile and fn.filereadable(undo) == 1 then
      api.nvim_buf_call(buf, function() vim.cmd('silent! rundo ' .. fn.fnameescape(undo)) end)
    end
  end
  base[buf] = lines
  tocs[buf] = toc_texts(lines)
  named[buf] = doc.anchors(lines)
end

--- :w の中身。時刻を入れて書く
local function write_file(buf, p)
  -- 新しいファイルだと Neovim に覚えさせておく（しないと、開き直した時に「外で作られた」と聞かれて止まる）
  if fn.filereadable(p) == 0 and vim.fs.normalize(p) == vim.fs.normalize(api.nvim_buf_get_name(buf)) then
    pcall(api.nvim_buf_call, buf, function() vim.cmd('noautocmd silent write!') end)
  end
  tree.write(p, table.concat(stamp.join(track(buf)), '\n') .. '\n')
  if vim.fs.normalize(p) ~= vim.fs.normalize(api.nvim_buf_get_name(buf)) then return end
  base[buf] = buf_lines(buf)
  vim.bo[buf].modified = false
  if vim.o.undofile then
    local undo = fn.undofile(p)
    fn.mkdir(vim.fs.dirname(undo), 'p')
    vim.cmd('silent! wundo! ' .. fn.fnameescape(undo))
  end
end

--- 外（MCP など）でファイルが変わっていたら、書きかけのものに合わせる
local function sync(buf)
  if not (api.nvim_buf_is_valid(buf) and api.nvim_buf_is_loaded(buf)) then return end
  local p = api.nvim_buf_get_name(buf)
  if not base[buf] or fn.filereadable(p) == 0 then return end
  local entries = tree.entries(p)
  local disk = stamp.texts(entries)
  if vim.deep_equal(disk, base[buf]) then return end
  local mine = buf_lines(buf)
  for _, e in ipairs(track(buf)) do if e.t:match('%S') and e.c then gone[buf][e.t] = e.c end end
  if not vim.deep_equal(disk, mine) then
    local edits = require('almanote.merge').edits(base[buf], mine, disk)
    if edits then
      for _, e in ipairs(edits) do api.nvim_buf_set_lines(buf, e.first - 1, e.first - 1 + e.count, false, e.lines) end
    else
      -- 同じ所が両方で変わっていた。書いている方を残して、外の版も別に取っておく
      local keep = fn.stdpath('state') .. '/conflict-' .. os.date('%Y%m%d-%H%M%S') .. '-' .. fn.fnamemodify(p, ':t')
      fn.writefile(tree.raw(p), keep)
      vim.notify('almanote: ' .. T('外でも同じ所が書き換えられていました。書いている方を残しました。外の版: ') .. keep, vim.log.levels.WARN)
    end
  end
  times[buf] = stamp.update(entries, buf_lines(buf), stamp.now(), gone[buf]) -- 外で書かれた行は、その時刻
  base[buf] = disk
  vim.bo[buf].modified = not vim.deep_equal(buf_lines(buf), disk)
  after_sync(buf)
end

--- ほかのファイルのリンクを f(行) で直す
local function each_link(f)
  if fn.isdirectory(M.dir) == 0 then return end
  for file in vim.fs.dir(M.dir) do
    local p = M.dir .. '/' .. file
    local lines = file:match('%.md$') and dates.kind((file:gsub('%.md$', ''))) and tree.raw(p)
    if lines then
      local out = vim.tbl_map(f, lines)
      if not vim.deep_equal(out, lines) then
        tree.write(p, table.concat(out, '\n') .. '\n')
        local b = fn.bufnr('^' .. fn.fnameescape(p) .. '$')
        if b > 0 then sync(b) end
      end
    end
  end
end

--- 「##」の名前を変えたら、引用の飛び先を追いかける。表示名は、前の名前のままの所だけ直す
local function follow_heads(buf, name)
  if fn.mode() == 'i' or dates.kind(name) ~= 'day' then return end
  local old, new = named[buf], doc.anchors(buf_lines(buf))
  named[buf] = new
  if not old or #old ~= #new then return end
  local moved, any = {}, false
  for k, a in ipairs(old) do
    if a.slug ~= new[k].slug or a.title ~= new[k].title then moved[a.slug], any = { from = a.title, to = new[k] }, true end
  end
  if not any then return end
  local file = vim.pesc(name) .. '%.md#'
  each_link(function(l)
    return (l:gsub('%[([^%]]*)%]%(' .. file .. '([^)]*)%)', function(text, slug)
      local m = moved[slug]
      if m then return ('[%s](%s.md#%s)'):format(text == m.from and m.to.title or text, name, m.to.slug) end
    end))
  end)
end

--- 目次の文を直したら、ほかの所へ引用したリンクの表示名も直す（gy で変えた所は、前の文と違うのでそのまま）
local function follow(buf)
  local name = name_of(buf)
  follow_heads(buf, name)
  if not tocs[buf] or (dates.kind(name) ~= 'day' and dates.kind(name) ~= 'note') or fn.mode() == 'i' then return end
  local old, new, changes = tocs[buf], toc_texts(buf_lines(buf)), {}
  for id, o in pairs(old) do
    local n = new[id] or {}
    if #n == #o then
      for i, t in ipairs(n) do
        if t == '' then n[i] = o[i] -- 書き直している途中。前の文を覚えておく
        elseif o[i] ~= '' and t ~= o[i] and not vim.list_contains(n, o[i]) then
          changes[#changes + 1] = { ('[%s](%s.md#%d)'):format(o[i], name, id), ('[%s](%s.md#%d)'):format(t, name, id) }
        end
      end
    end
  end
  tocs[buf] = new
  if #changes == 0 or fn.isdirectory(M.dir) == 0 then return end
  for f in vim.fs.dir(M.dir) do
    local p = M.dir .. '/' .. f
    local lines = f:match('%.md$') and dates.kind((f:gsub('%.md$', ''))) and tree.raw(p)
    if lines then
      local hit = false
      for i, l in ipairs(lines) do
        for _, c in ipairs(changes) do
          if l:find(c[1], 1, true) then l, hit = table.concat(vim.split(l, c[1], { plain = true }), c[2]), true end
        end
        lines[i] = l
      end
      if hit then
        tree.write(p, table.concat(lines, '\n') .. '\n')
        local b = fn.bufnr('^' .. fn.fnameescape(p) .. '$')
        if b > 0 then sync(b) end
      end
    end
  end
end

local function save(buf)
  if not (api.nvim_buf_is_valid(buf) and name_of(buf)) then return end
  sync(buf)
  follow(buf)
  -- u で戻した時は、Vim には「変更なし」に見えることがあるので、中身でも確かめる
  if not vim.bo[buf].modified and (not base[buf] or fn.filereadable(api.nvim_buf_get_name(buf)) == 0 or vim.deep_equal(base[buf], buf_lines(buf))) then return end
  fn.mkdir(M.dir, 'p')
  -- 自動実行の中からでは BufWriteCmd が来ず、時刻なしで書かれてしまうので、:write は使わない
  local ok, err = pcall(api.nvim_buf_call, buf, function() write_file(buf, api.nvim_buf_get_name(buf)) end)
  if not ok then return vim.notify('almanote: ' .. T('保存できませんでした: ') .. tostring(err), vim.log.levels.ERROR) end
  local name = name_of(buf)
  if not linked[name] then
    linked[name] = true
    tree.link(M.dir, name)
  end
end

local timer = vim.uv.new_timer()
local function save_soon(buf)
  timer:stop()
  timer:start(1000, 0, vim.schedule_wrap(function() save(buf) end))
end

local watcher, watch_timer
--- 置き場を見張って、外で変わったらすぐ画面に出す
local function watch()
  if watcher or fn.isdirectory(M.dir) == 0 then return end
  watcher = vim.uv.new_fs_event()
  local t = vim.uv.new_timer()
  watch_timer = t
  watcher:start(M.dir, {}, function()
    t:start(200, 0, vim.schedule_wrap(function()
      for _, b in ipairs(api.nvim_list_bufs()) do
        if api.nvim_buf_is_loaded(b) and name_of(b) then
          sync(b)
          if vim.bo[b].modified then save_soon(b) end
        end
      end
    end))
  end)
end

local function save_all()
  for _, b in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(b) then save(b) end
  end
end

---------------------------------------------------------------------------
-- 見た目
---------------------------------------------------------------------------
local COLORS = require('almanote.colors').OWN
-- 色が「vim」の時：Vim の標準の色の、どの組を使うか
local VIM = {
  H1 = 'Title', H2 = 'Statement', H3 = 'Type', Rule = 'PreProc', B1 = 'Constant', B2 = 'Statement', B3 = 'Type', B4 = 'Special',
  Done = 'Type', Link = 'Underlined', Quote = 'Comment', Code = 'Special', Hit = 'WarningMsg', Label = 'Directory', Prompt = 'Question', Info = 'Comment',
  Pointer = 'WarningMsg', Border = 'Comment', Pick = 'Visual',
}
local rgb, own_bg, painting -- own_bg は、色の見本が明るさを変える前の値
local function paint()
  if rgb == nil then rgb = vim.o.termguicolors end
  local plain_vim = M.config.colors == 'vim'
  local groups, light = require('almanote.colors').groups(M.config.colors)
  if groups then own_bg = own_bg or vim.o.background end
  local bg = groups and (light and 'light' or 'dark') or own_bg
  if bg and vim.o.background ~= bg then vim.o.background = bg end
  if not groups then own_bg = nil end
  vim.o.termguicolors = rgb and not plain_vim -- vim では、端末の色をそのまま使う
  vim.cmd.colorscheme(plain_vim and 'vim' or 'default')
  if groups then
    local near = require('almanote.colors').near
    for name, c in pairs(groups) do
      local hl = { fg = c[1], bg = c[2], ctermfg = c[1] and near(c[1]), ctermbg = c[2] and near(c[2]) }
      if c[3] then hl[c[3]], hl.cterm = true, { [c[3]] = true } end
      api.nvim_set_hl(0, name, hl)
    end
    return
  end
  if plain_vim then -- 背景と文字は、端末のまま
    for name, to in pairs(VIM) do api.nvim_set_hl(0, 'Almanote' .. name, { link = to }) end
    local dark = vim.o.background ~= 'light'
    api.nvim_set_hl(0, 'AlmanoteDim', { fg = dark and '#767676' or '#9e9e9e', ctermfg = dark and 243 or 247 })
    api.nvim_set_hl(0, 'AlmanoteBold', { bold = true, cterm = { bold = true } })
    -- 下のバーは Neovim の標準と同じ灰色（Vim の標準は、反転した白い帯で明るすぎる）
    local bar = dark and { fg = '#e0e2ea', bg = '#4f5258', ctermfg = 254, ctermbg = 239 } or { fg = '#14161b', bg = '#9b9ea4', ctermfg = 233, ctermbg = 247 }
    for _, n in ipairs({ 'StatusLine', 'StatusLineNC' }) do api.nvim_set_hl(0, n, bar) end
    api.nvim_set_hl(0, 'NormalFloat', { link = 'Normal' }) -- 探す画面・設定の背景も同じに（標準は桃色）
    return
  end
  for name, c in pairs(COLORS[vim.o.background] or COLORS.dark) do
    local hl = { fg = c[1], ctermfg = c[2] }
    if c[3] then hl[c[3]], hl.cterm = true, { [c[3]] = true } end
    api.nvim_set_hl(0, 'Almanote' .. name, hl)
  end
  local dark = vim.o.background ~= 'light'
  api.nvim_set_hl(0, 'AlmanotePick', { bg = dark and '#363b54' or '#dde3f0', ctermbg = dark and 237 or 254 }) -- 探す画面で選んでいる行
end

local function set_colors()
  if painting then return end -- 中で配色や明るさを変えると、もう一度呼ばれる
  painting = true
  local ok, why = pcall(paint)
  painting = false
  if not ok then error(why, 0) end
end

--- まだ書き足している日か
local function growing(buf) return name_of(buf) == (M.writing or dates.today()) end

local LINK = '()%[([^%]]*)%]%(([^)]*)%)()'

local function render(buf)
  if buf == 0 then buf = api.nvim_get_current_buf() end -- 0 のままだと、画像の場所が別のものとして数えられる
  if not api.nvim_buf_is_valid(buf) then return end
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local function mark(row, col, opts) api.nvim_buf_set_extmark(buf, ns, row, col, opts) end
  local function color(row, s, e, hl, pri) mark(row, s, { end_col = e, hl_group = 'Almanote' .. hl, priority = pri or 100 }) end
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local yaml = doc.head(lines)
  local name = lang.code ~= 'ja' and name_of(buf)
  local green = {} -- 目次に入れた話の、上の区切り
  if name_of(buf) and (dates.kind(name_of(buf)) == 'day' or dates.kind(name_of(buf)) == 'note') then
    local done, secs = doc.done(lines, growing(buf))
    for i, x in ipairs(secs) do if done[i] then green[x.rule] = true end end
  end
  --- 決まった言葉（日付の名前・目次・ジャーナル）は、ファイルはそのままで、見た目だけ今の言葉にする
  local function show(row, s, e, text, hl)
    mark(row, s, { end_col = e, conceal = '' })
    mark(row, s, { virt_text = { hl and { text, 'Almanote' .. hl } or { text } }, virt_text_pos = 'inline' })
  end
  for i, l in ipairs(lines) do
    local row = i - 1
    if lang.code ~= 'ja' then
      if l == doc.TOC or doc.is_body(l) then show(row, 2, #l, lang.head(l):sub(3))
      elseif name and i == yaml + 1 then
        local t = '# ' .. dates.title(name)
        if l:sub(1, #t) == t then show(row, 2, #t, lang.title(name)) end
      end
    end
    if i <= yaml then
      if #l > 0 then color(row, 0, #l, 'Dim', 120) end
    elseif doc.is_mark(l) then
      -- 書く画面では、目印の行が「--- ブロック1」の見出しになる（labels）
      if S and S.kind == 'toc' and S.buf == buf and doc.mark_id(l) then mark(row, 0, { end_col = #l, conceal = '' })
      else mark(row, 0, { conceal_lines = '' }) end
    else
      local image = media.image_line(l)
      if image then
        mark(row, 0, { end_col = #l, conceal = '' })
        -- サムネイルは、下にタイトルがあるので名前を出さない（絵を出せない時は出す）
        local bare = doc.is_thumb(l) and media.supported() and fn.filereadable(M.dir .. '/' .. image) == 1
        if not bare then mark(row, 0, { virt_text = { { T('画像 ') .. vim.fs.basename(image), 'AlmanoteDim' } }, virt_text_pos = 'inline' }) end
      end
      local a, b = l:find('<a id="r?%d+"></a>')
      if a then mark(row, a - 1, { end_col = b, conceal = '' }) end
      local id, len, ind = doc.item(l)
      if id then
        mark(row, #ind + 2, { end_col = len, conceal = '' })
        if #l > len then color(row, len, #l, 'Link', 105) end
      end
      for s, text, to, e in l:gmatch(LINK) do
        if not image and not (id and s <= len) then
          mark(row, s - 1, { end_col = s, conceal = '' })
          local n = lang.code ~= 'ja' and to:match('^([%w%-]+)%.md$')
          if n and dates.kind(n) and text == dates.label(n) then show(row, s, s + #text, lang.label(n), 'Link')
          else color(row, s, s + #text, 'Link', 110) end
          mark(row, s + #text, { end_col = e - 1, conceal = '' })
        end
      end
    end
    local sharps = l:match('^(#+)%s') or l:match('^(#+)$')
    local quote = l:match('^%s*>')
    local _, dash = l:find('^%s*[-*] ')
    if i <= yaml then
    elseif sharps and #sharps <= 6 then color(row, 0, #sharps, 'H' .. math.min(#sharps, 3)) -- 色は # の記号だけ
    elseif l:match('^%s*%-%-%-+%s*$') or l:match('^%s*%*%*%*+%s*$') then color(row, 0, #l, green[i] and 'Done' or 'Rule')
    elseif quote then color(row, 0, #l, 'Quote')
    elseif dash then
      local depth = math.floor((dash - 2) / #doc.INDENT) + 1
      color(row, dash - 2, dash - 1, 'B' .. math.min(depth, doc.DEPTH))
    end
    for a, b in l:gmatch('()%*%*[^*]+%*%*()') do color(row, a - 1, b - 1, 'Bold', 105) end
    for a, b in l:gmatch('()`[^`]+`()') do color(row, a - 1, b - 1, 'Code', 106) end
  end
  if M.config.show_time and name_of(buf) then
    for i, t in pairs(stamp.shown(track(buf))) do
      mark(i - 1, 0, { virt_text = { { t and t:sub(12, 16) .. ' ' or '      ', 'AlmanoteDim' } }, virt_text_pos = 'inline', right_gravity = false })
    end
  end
  if name_of(buf) then media.reserve(buf, M.dir, lines) end -- 探す画面の中身では、画像は名前だけ
end

--- 1画面の時の、窓の設定
local function plain(win)
  local o = vim.wo[win][0]
  o.wrap, o.linebreak, o.breakindent = true, false, true
  o.breakindentopt = 'list:-1' -- 折り返しは、文字の始まりに揃える
  o.conceallevel, o.concealcursor = 2, 'nc'
  o.foldenable, o.spell, o.list, o.smoothscroll = false, false, false, false
end

--- 一番上の決まった行の次から見せる（読む時に場所を取らないように）
local function show_body(win)
  api.nvim_win_call(win, function()
    local lines = api.nvim_buf_get_lines(0, 0, -1, false)
    local _, last = doc.head(lines)
    local top = math.min(last + 1, #lines)
    while top < #lines and not lines[top]:match('%S') do top = top + 1 end
    fn.winrestview({ topline = top, lnum = top, col = 0 })
  end)
end

--- 書く画面の、ブロックの見出し「--- ブロック1」。左は目印の行に、右はそのブロックの箇条書きの上に出す。
--- 箇条書きの無いブロックも、間なら見出しだけ出る。画面だけで、ファイルには入らない
labels = function()
  local d = doc.parse(S.buf)
  api.nvim_buf_clear_namespace(S.buf, ns_label, 0, -1)
  local function text(id) return { '--- ' .. T('ブロック%d'):format(id), id == S.id and 'AlmanoteRule' or 'AlmanoteDim' } end
  local order = {}
  for i, m in ipairs(d.marks) do
    order[m.id] = i
    if doc.is_mark(d.lines[m.lnum]) then api.nvim_buf_set_extmark(S.buf, ns_label, m.lnum - 1, 0, { virt_text = { text(m.id) }, virt_text_pos = 'inline' }) end
  end
  local done = 0
  for _, it in ipairs(d.items) do
    local to = order[it.id] or 0
    if to > done then
      local v = {}
      for i = done + 1, to do v[#v + 1] = { text(d.marks[i].id) } end
      api.nvim_buf_set_extmark(S.buf, ns_label, it.lnum - 1, 0, { virt_lines = v, virt_lines_above = true })
      done = to
    end
  end
end

--- 右の目次では、ジャーナルの所を畳んで見えなくする
local function fold_journal()
  local d = doc.parse(S.buf)
  if not d.journal then return end
  api.nvim_win_call(S.right, function()
    if fn.foldclosed(d.journal) == d.journal and fn.foldclosedend(d.journal) == #d.lines then return end
    local view = fn.winsaveview()
    vim.cmd('silent! normal! zE')
    vim.cmd(('%d,%dfold'):format(d.journal, #d.lines))
    fn.winrestview(view)
  end)
end

---------------------------------------------------------------------------
-- 2画面
---------------------------------------------------------------------------
--- 中身を new にする。変わらない行には触らない（カーソルが、同じ文の上に残るように）
local function put(buf, new)
  local old = buf_lines(buf)
  local a, z = 0, 0
  while a < #old and a < #new and old[a + 1] == new[a + 1] do a = a + 1 end
  while z < #old - a and z < #new - a and old[#old - z] == new[#new - z] do z = z + 1 end
  if a == #old and a == #new then return false end
  api.nvim_buf_set_lines(buf, a, #old - z, false, vim.list_slice(new, a + 1, #new - z))
  return true
end

local shapes, blank = {}, {} -- buf → 前の目次の形／まだ何も書いていないか
local function remember(buf) shapes[buf], blank[buf], heads[buf] = doc.shape(buf_lines(buf)), doc.blank(buf_lines(buf)), titles(buf_lines(buf)) end

--- 目次の行の文を直した所は、その「##」の名前にする
local function toc_to_heads(lines, prev)
  local d = doc.parse_lines(lines)
  if not prev or not d.toc or not d.journal then return lines end
  local got = {}
  for k = d.toc + 1, d.journal - 1 do
    local t, url = lines[k]:match('^%s*%- %[(.*)%]%(#([^)]*)%)$')
    if t and not url:match('^%d+$') then got[#got + 1] = t end
  end
  local all = doc.anchors(lines)
  if #got ~= #all or #all ~= #prev then return lines end
  local out = lines
  for k, a in ipairs(all) do
    local t = doc.title(got[k])
    if t ~= '' and t ~= prev[k] and a.title == prev[k] and not vim.list_contains(prev, t) then
      if out == lines then out = vim.list_slice(lines) end
      out[a.row] = lines[a.row]:match('^#+') .. ' ' .. t
    end
  end
  return out
end

--- 書いた後の、区切りの直し。その日の最初に書いた時は、一番上に区切りを足す。
--- 目次の行を消した時は、その話の区切りを「まだ」に戻す（書き直している途中では見ない）
local function tidy(buf)
  local lines = buf_lines(buf)
  local new = lines
  if blank[buf] and dates.kind(name_of(buf) or '') ~= 'note' and not doc.blank(lines) then
    local s = doc.sections(lines)[1]
    if s.rule == 0 and not lines[s.first]:match('^#') then new = doc.top_rule(lines, doc.heading_day(lines) and '##' or '---') end
  end
  if fn.mode() ~= 'i' and shapes[buf] then new = doc.revert(new, shapes[buf]) end
  if fn.mode() ~= 'i' then
    local toc = doc.heading_toc(toc_to_heads(new, heads[buf]))
    if not vim.deep_equal(toc, new) then new = toc end
  end
  if new ~= lines then
    pcall(vim.cmd, 'undojoin')
    put(buf, new)
  end
  blank[buf] = doc.blank(new)
  if fn.mode() ~= 'i' then shapes[buf], heads[buf] = doc.shape(new), titles(new) end
end

--- インサート中は、カーソルのある目次の行だけ、リンク先を出す（ふだんは隠れた文字の分の空行ができないように持たない）
local function show_url(buf)
  if api.nvim_get_current_buf() ~= buf or fn.mode() ~= 'i' then return end
  local row, lines = api.nvim_win_get_cursor(0)[1], buf_lines(buf)
  if not lines[row]:match('^%s*%- %[.*%]%(#%)$') then return end
  local full = doc.with_url(lines, row)
  if full == lines[row] then return end
  pcall(vim.cmd, 'undojoin')
  api.nvim_buf_set_lines(buf, row - 1, row, false, { full })
end

local function valid() return S and api.nvim_win_is_valid(S.left) and api.nvim_win_is_valid(S.right) end
local function in_toc() return valid() and S.kind == 'toc' and api.nvim_get_current_win() == S.right end

after_sync = function(buf)
  render(buf)
  if valid() and S.kind == 'toc' and S.buf == buf then fold_journal() labels() end
end

local untile
--- 2画面を終える。keep の窓だけを残す
local function close_screen(keep)
  if not S then return end
  local s = S
  S, busy = nil, true
  for _, w in ipairs({ s.left, s.right }) do
    if api.nvim_win_is_valid(w) then
      local b = api.nvim_win_get_buf(w)
      if name_of(b) then
        doc.clean(b)
        if s.kind == 'toc' and b == s.buf and w == s.left then
          put(b, doc.seal(doc.revert(buf_lines(b), shapes[b] or {}), s.had))
          untile(s)
          remember(b)
        end
        api.nvim_buf_clear_namespace(b, ns_dim, 0, -1)
        api.nvim_buf_clear_namespace(b, ns_label, 0, -1)
        render(b)
        save(b)
      end
    end
  end
  keep = keep or (s.kind == 'up' and s.right or s.left)
  for _, w in ipairs({ s.left, s.right }) do
    if w ~= keep and api.nvim_win_is_valid(w) and #api.nvim_tabpage_list_wins(0) > 1 then api.nvim_win_close(w, true) end
  end
  if api.nvim_win_is_valid(keep) then
    api.nvim_set_current_win(keep)
    plain(keep)
  end
  busy = false
end

local LEAST = 8 -- 縮めた画像の、高さの下限

--- 日の GM では画像を通常の大きさで読み、必要なら Ctrl+G で小さくする。
function media.cap(buf)
  if not valid() or api.nvim_win_get_buf(S.left) ~= buf then return end
  if S.kind == 'toc' and not S.small or S.kind == 'up' and S.big then return end
  return math.max(LEAST, math.floor(api.nvim_win_get_height(S.left) / 4))
end

--- 書く画面では、画像は左の窓の幅に合わせる
function media.window(buf)
  if valid() and api.nvim_win_get_buf(S.left) == buf then return S.left end
end

--- 左右の幅を決める
local function set_width()
  if not valid() then return end
  local left = math.min(0.9, math.max(0.1, tonumber(M.config.left) or 0.6))
  api.nvim_win_set_width(S.left, math.floor(vim.o.columns * left))
end

--- 今の区切りの外の画像は、切れるなら出さない（空きだけにする）
function media.skip_cut(win, lnum)
  if not valid() or S.kind ~= 'toc' or win ~= S.left then return end
  local first, last = doc.chunk(doc.parse(S.buf), S.id)
  return first and (lnum < first or lnum > last)
end

--- 左の from〜to 行の、文章だけの高さ（画像の空きは入れない）
local function text_height(from, to)
  local h = api.nvim_win_text_height(S.left, { start_row = from - 1, end_row = to - 1 })
  return h.all - h.fill
end

--- 日の GM では区切りと表示ページを分ける。画像と折り返しも高さに入れる。
local function toc_pages(first, last)
  if doc.is_mark(fn.getbufoneline(S.buf, first - 1)) then first = first - 1 end -- 見出しから
  return paging.starts(first, last, api.nvim_win_get_height(S.left), function(row)
    return text_height(row, row) + (media.rows(S.buf, row, row))
  end)
end

--- 日の gm では、画面に入る分ずつが1つのブロックになる。もう付いている目印は動かさず、最後の目印より後ろを、
--- 今の窓の高さで分ける。ここで付けた目印（S.fresh）は、使わなければ閉じる時に消す
local function tile()
  for _ = 1, 2000 do
    local d = doc.parse(S.buf)
    local m = d.marks[#d.marks]
    if not m then return end
    local first, last = doc.chunk(d, m.id)
    local at
    for _, p in ipairs(toc_pages(first, last)) do
      if p.row > first and p.offset == 0 then at = doc.place(d.lines, p.row, first) break end
    end
    if not at or at <= first or at > last then return end
    S.fresh[doc.add_mark(S.buf, at)] = true
    render(S.buf)
  end
end

--- 使わなかった目印を消す。ほかのファイルから指されていれば残す
function untile(s)
  if not next(s.fresh) then return end
  local name, lines = name_of(s.buf), api.nvim_buf_get_lines(s.buf, 0, -1, false)
  local keep = doc.used(lines, name)
  local rest = vim.tbl_filter(function(id) return id > keep end, vim.tbl_keys(s.fresh))
  if #rest == 0 then return end
  for f in vim.fs.dir(M.dir) do
    if f:match('%.md$') and f ~= name .. '.md' then keep = math.max(keep, doc.used(vim.tbl_map(function(l) return doc.item(l) and l:gsub('%(#%d+%)', '', 1) or l end, fn.readfile(M.dir .. '/' .. f)), name)) end
  end
  for _, id in ipairs(rest) do if id > keep then doc.drop_mark(s.buf, id) end end
end

--- 左に id の区切りの指定ページを出す。右のカーソル・目次のリンクはそのまま。
--- row は、左で本文を読んでいる行。その時は左の画面を動かさず、今いるページだけを合わせる
local function show_chunk(id, target, row)
  local d = doc.parse(S.buf)
  local first, last = doc.chunk(d, id)
  if not first then return end
  if id ~= S.id then
    local was_small = S.small
    S.id, S.page, S.small = id, 1, nil
    if was_small then render(S.buf) end
  end
  api.nvim_buf_clear_namespace(S.buf, ns_dim, 0, -1)
  local pages = toc_pages(first, last)
  S.page_total = #pages
  S.page = target == 'last' and #pages or math.max(1, math.min(#pages, target or S.page or 1))
  if row then
    while S.page > 1 and pages[S.page].row > row do S.page = S.page - 1 end
    while S.page < #pages and pages[S.page + 1].row <= row and pages[S.page].row < row do S.page = S.page + 1 end
  end
  local p = pages[S.page]
  if not row then api.nvim_win_call(S.left, function()
    fn.winrestview({ topline = p.row, topfill = 0, lnum = p.row, col = 0, leftcol = 0, skipcol = 0 })
    -- 1行だけで一画面より長い場合も smoothscroll で続きを表示する。
    if p.offset > 0 then vim.cmd('normal! ' .. p.offset .. '\5') end
  end) end
  local function dim(a, b)
    if b >= a then
      api.nvim_buf_set_extmark(S.buf, ns_dim, a - 1, 0, { end_row = b, end_col = 0, hl_group = 'AlmanoteDim', priority = 200, strict = false })
    end
  end
  labels()
  dim(d.journal, first - 1)
  dim(last + 1, #d.lines)
  tell_soon()
end

--- 目次に id の行を用意して、そこで書き始める
local function write_item(id, ind, target)
  local lnum = doc.add_item(S.buf, id, ind)
  render(S.buf)
  fold_journal()
  api.nvim_win_set_cursor(S.right, { lnum, 0 })
  show_chunk(id, target)
  vim.cmd('startinsert!')
  api.nvim_win_set_cursor(S.right, { lnum, #api.nvim_buf_get_lines(S.buf, lnum - 1, lnum, false)[1] })
end

--- 左を動かして見ていたら、今見えている所から始まるブロックにする。もう使っているブロックは変えない
local function settle()
  local d = doc.parse(S.buf)
  local top = api.nvim_win_call(S.left, function() return fn.line('w0') end)
  if doc.is_mark(d.lines[top] or '') then return end
  local n
  for i, m in ipairs(d.marks) do if m.lnum < top then n = i end end
  if not n then return end
  local used = doc.used(d.lines, name_of(S.buf))
  local function free(m) return S.fresh[m.id] and m.id > used end
  for i = n + 1, #d.marks do if not free(d.marks[i]) then return end end
  local at = doc.place(d.lines, top, d.marks[n].lnum + 1)
  if not at or at <= d.marks[n].lnum + 1 then return end
  for i = #d.marks, n + 1, -1 do doc.drop_mark(S.buf, d.marks[i].id) S.fresh[d.marks[i].id] = nil end
  if n > 1 and free(d.marks[n]) then
    doc.drop_mark(S.buf, d.marks[n].id)
    S.fresh[d.marks[n].id] = nil
    at = at - 1
  end
  local id = doc.add_mark(S.buf, at)
  S.fresh[id] = true
  render(S.buf)
  tile()
  fold_journal()
  show_chunk(id, 1)
end

--- 左の画面の下に隠れている、last 行までの高さ
local function below(last)
  return api.nvim_win_call(S.left, function()
    local top = fn.line('w0')
    if top > last then return 0 end
    local h = fn.winsaveview().topfill + text_height(top, last) + (media.rows(api.nvim_get_current_buf(), top, last))
    return math.max(0, h - api.nvim_win_get_height(0))
  end)
end

--- 左で読む範囲。日なら今の区切り、週・月・年・indexなら下のファイルの本文
local function span()
  local d = doc.parse(api.nvim_win_get_buf(S.left))
  if S.kind == 'toc' then
    local first, last = doc.chunk(d, S.id)
    return first, last
  end
  local _, top = doc.head(d.lines)
  local first, last = top + 1, #d.lines
  while last > first and not d.lines[last]:match('%S') do last = last - 1 end
  while first < last and not d.lines[first]:match('%S') do first = first + 1 end
  return first, last
end

--- 左が見切れていれば、そのことを一番下の行で知らせる
local function tell()
  local new = ''
  if valid() then
    local first, last = span()
    -- 日の gm では、見えている所がブロックなので、何も出さない
    if S.kind == 'toc' and S.id and S.page_total then
      new = ''
    elseif first and last <= api.nvim_buf_line_count(api.nvim_win_get_buf(S.left)) then
      local buf, out = api.nvim_win_get_buf(S.left), {}
      local down = below(last)
      if down > 0 then
        local image = media.rows(buf, last, last)
        out[1] = (down <= image and T('↓ 画像の続き') or (T('↓ あと%d行')):format(down)) .. T('（Tab）')
      end
      local top, fill = unpack(api.nvim_win_call(S.left, function() return { fn.line('w0'), fn.winsaveview().topfill } end))
      if top > first and top <= last then
        local up = text_height(first, top - 1) + (media.rows(buf, first, top - 1)) - fill
        if up > 0 then out[#out + 1] = (T('↑ 上に%d行（Shift+Tab）')):format(up) end
      end
      new = table.concat(out, '  ')
    end
    if S.edge then new = new .. (new ~= '' and '  ' or '') .. T(S.edge > 0 and 'ここが最後です' or 'ここが最初です') end
  end
  if new == M._hint then return end
  M._hint = new
  vim.cmd('redrawstatus!')
end
local telling = false
tell_soon = function()
  if telling then return end
  telling = true
  vim.schedule(function()
    telling = false
    tell()
  end)
end

--- 一番下の行に出す分（init.lua の statusline から）
M._hint = ''
function M.hint() return M._hint == '' and '' or '  %#AlmanoteHit#' .. M._hint .. '%*' end

--- 左の first〜last 行に、まだ画面に出ていない続き（前）があれば、そこを見せて true を返す
local function page(dir, first, last)
  return api.nvim_win_call(S.left, function()
    local top, bottom = fn.line('w0'), fn.line('w$')
    if dir > 0 then
      -- 画像の下が切れている時も、まだ続きがある
      if below(last) == 0 then return false end
      bottom = math.min(bottom, last)
      while bottom > top and doc.is_mark(fn.getline(bottom)) do bottom = bottom - 1 end
      if bottom <= top then return false end
      fn.winrestview({ topline = bottom, lnum = bottom, col = 0 })
    else
      if top <= first then return false end
      vim.cmd('normal! \2')
      if fn.line('w0') < first then fn.winrestview({ topline = first, lnum = first, col = 0 }) end
    end
    return true
  end)
end

--- 同じ段の、次（前）の名前。書いていない日は飛ばす
local function neighbor(name, dir)
  local seen = { [name] = true }
  for f in vim.fs.dir(M.dir) do
    local n = f:match('^(.*)%.md$')
    while n and dates.kind(n) do
      if dates.kind(n) == dates.kind(name) and dates.kind(n) ~= 'note' then seen[n] = true end
      n = dates.parent(n)
    end
  end
  local all = vim.tbl_keys(seen)
  table.sort(all)
  for i, n in ipairs(all) do if n == name then return all[i + dir] end end
end

--- Tab は今のファイルの中だけ。端では止まる（隣のファイルへは gh / gl）。
--- 書いている間は通知が「-- INSERT --」に消されるので、一番下の行に出す
local function stop(dir)
  S.edge = dir
  tell_soon()
end

local last_row = {}

--- ノーマルモードで、左を id の区切りにする。目次にその行があれば、そこへ。
--- 無くて、空の行を持ってきていれば（ind はその字下げ）、それを id の行にする
local function look(id, ind, target, row)
  local at
  for _, it in ipairs(doc.parse(S.buf).items) do
    if it.id == id then at = it.lnum break end
  end
  if not at and ind then
    at = doc.add_item(S.buf, id, ind)
    render(S.buf)
    fold_journal()
  end
  if at then
    api.nvim_win_set_cursor(S.right, { at, (select(2, doc.item(fn.getbufoneline(S.buf, at)))) })
    last_row[S.right] = at
  end
  show_chunk(id, target, row)
end

--- Tab / Shift+Tab: 左を次（前）へ
function M._step(dir)
  S.edge = nil
  tell_soon()
  if S.kind == 'up' then return M._step_section(dir) end
  tile()
  local d = doc.parse(S.buf)
  local first, last, i = doc.chunk(d, S.id)
  if first then
    local total = #toc_pages(first, last)
    local target = math.min(S.page or 1, total) + dir
    if target >= 1 and target <= total then return show_chunk(S.id, target) end
  end
  local to = d.marks[(i or 0) + dir]
  if not to then return stop(dir) end
  -- まだ何も書いていない「-」は、どの区切りのものでもない。字下げごと、次の区切りへ持っていく
  local row = api.nvim_win_get_cursor(S.right)[1]
  local id, len, ind = doc.item(d.lines[row])
  if id and not d.lines[row]:sub(len + 1):match('%S') then
    api.nvim_buf_set_lines(S.buf, row - 1, row, false, {})
  else
    ind = nil
  end
  local target = dir < 0 and 'last' or 1
  if fn.mode() ~= 'i' then return look(to.id, ind, target) end
  write_item(to.id, ind, target)
end

--- 目次で Enter: 同じ区切り、同じ段の行をもう一つ
function M._enter()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local line = api.nvim_get_current_line()
  local id, len, ind = doc.item(line)
  if id and not line:sub(len + 1):match('%S') then return end
  settle()
  row = api.nvim_win_get_cursor(0)[1]
  if id and id ~= S.id and col == #line then return write_item(S.id, ind) end -- 左を先へ進めていたら、その区切りの行
  local new = doc.prefix(id or S.id, ind)
  api.nvim_buf_set_lines(0, row - 1, row, false, { line:sub(1, col), new .. line:sub(col + 1) })
  api.nvim_win_set_cursor(0, { row + 1, #new })
end

local BOX = '^(%s*)%- %[([ xX])%]'

--- チェックの付け外し（- [ ] ↔ - [x]）
function M._check()
  local line = api.nvim_get_current_line()
  local ind, mark = line:match(BOX)
  if not ind then return end
  local at = #ind + 3 -- [ の中の字の位置
  api.nvim_set_current_line(line:sub(1, at) .. (mark == ' ' and 'x' or ' ') .. line:sub(at + 2))
end

--- gc: 行をチェックボックスにする。選んだ行が全部そうなら、ふつうの箇条書きに戻す。見出し・区切り・目次の行は変えない
function M._box()
  local visual = fn.mode():match('^[vV\22]') ~= nil
  local a, b = fn.line('.'), visual and fn.line('v') or fn.line('.')
  if visual then vim.cmd('normal! \27') end
  if a > b then a, b = b, a end
  local lines = api.nvim_buf_get_lines(0, a - 1, b, false)
  local function skip(l) return l:match('^#') or l:match('^%-%-%-') or l:match('^<a id') or doc.item(l) or (a ~= b and vim.trim(l) == '') end
  local add = false
  for _, l in ipairs(lines) do
    if not skip(l) and not l:match(BOX) then add = true end
  end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local before = fn.getline(row)
  for i, l in ipairs(lines) do
    if not skip(l) then
      if not add then
        lines[i] = l:gsub(BOX .. ' ?', '%1- ')
      elseif not l:match(BOX) then
        local ind, rest = l:match('^(%s*)(.*)$')
        lines[i] = ind .. '- [ ] ' .. (rest:gsub('^%- ', ''):gsub('^%-$', ''))
      end
    end
  end
  if vim.deep_equal(lines, api.nvim_buf_get_lines(0, a - 1, b, false)) then return end
  api.nvim_buf_set_lines(0, a - 1, b, false, lines)
  local after = fn.getline(row)
  api.nvim_win_set_cursor(0, { row, math.max(0, col + #after - #before) })
  if a == b and after:match(BOX .. ' $') then vim.cmd('startinsert!') end -- 空の行なら、続けて書く
end

--- gb: カーソルのあるブロック（区切りから区切りまで。見出しでも切れる）をコピーする。区切りと隠れた目印は除く
function M._copy_block()
  local lines, row = api.nvim_buf_get_lines(0, 0, -1, false), api.nvim_win_get_cursor(0)[1]
  local function edge(l) return l:match('^%-%-%-+%s*$') or l:match('^# ') or doc.is_head(l) end
  while row < #lines and (edge(lines[row]) or lines[row] == '' and edge(lines[row + 1])) do row = row + 1 end -- 区切りの上なら、下のブロック
  local a, b = row, row
  while a > 1 and not edge(lines[a - 1]) do a = a - 1 end
  while b < #lines and not edge(lines[b + 1]) do b = b + 1 end
  local out = {}
  for i = a, b do
    if not lines[i]:match('^<a id="r?%d+"></a>%s*$') then out[#out + 1] = lines[i] end
  end
  local text = vim.trim(table.concat(out, '\n'))
  if text == '' then return say(T('コピーする文がありません')) end
  fn.setreg('"', text)
  pcall(fn.setreg, '+', text)
  say(T('ブロックをコピーしました'))
end

--- 箇条書きの行を、一段下げる（dir = 1）、戻す（-1）。すぐ上の行より一段だけ深くできる
function M._indent(dir)
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local line = api.nvim_get_current_line()
  local _, ind = doc.bullet(line)
  if not ind then return end
  local step = #doc.INDENT
  local new
  if dir < 0 then
    new = line:sub(math.min(step, #ind) + 1)
  else
    local _, above = doc.bullet(row > 1 and fn.getline(row - 1) or '')
    if not above or #ind > #above or #ind >= step * (doc.DEPTH - 1) then return end
    new = doc.INDENT .. line
  end
  if new == line then return end
  api.nvim_set_current_line(new)
  api.nvim_win_set_cursor(0, { row, math.max(0, col + #new - #line) })
end

--- 箇条書きの行の先頭で Backspace: 下がっていれば一段戻す。空なら行ごと消し、文字があれば上の行につなぐ
function M._bs()
  local row = api.nvim_win_get_cursor(0)[1]
  local line, prev = api.nvim_get_current_line(), fn.getline(row - 1)
  local len, ind = doc.bullet(line)
  if ind ~= '' then return M._indent(-1) end
  if not doc.bullet(prev) then return end
  api.nvim_buf_set_lines(0, row - 2, row, false, { prev .. line:sub(len + 1) })
  api.nvim_win_set_cursor(0, { row - 1, #prev })
end

--- 本文で、隠れた目印のすぐ下の行頭で Backspace: 目印を残して上の行につなぐ
function M._bs_mark()
  local row = api.nvim_win_get_cursor(0)[1]
  local l = api.nvim_buf_get_lines(0, row - 3, row, false)
  if #l < 3 or doc.is_body(l[1]) or doc.is_mark(l[1]) then return end
  api.nvim_buf_set_lines(0, row - 3, row, false, { l[1] .. l[3], l[2] })
  api.nvim_win_set_cursor(0, { row - 2, #l[1] })
end

--- ジャーナルに区切り（---）を入れて、その下へ。すぐ上が文だと md では見出しになるので、空行を挟む
function M._rule()
  local row = api.nvim_win_get_cursor(0)[1]
  local d = doc.parse(0)
  if in_toc() or not d.journal or row < d.journal then return say(T('区切りは、ジャーナルの中で使います')) end
  -- 書いているうちに日付が変わっていたら、区切りの代わりに新しい日のページへ
  if name_of(0) == M.writing and M.writing ~= dates.today() and not table.concat(d.lines, '', row + 1):match('%S') then
    return M.today()
  end
  if not table.concat(d.lines, '', d.journal + 1):match('%S') then return end -- まだ何も書いていない
  local first = row -- この行までは残す
  while first > d.journal and not d.lines[first]:match('%S') do first = first - 1 end
  if doc.heading_day(d.lines) then
    if doc.is_head(d.lines[first]) then return end -- もう区切ってある
    api.nvim_buf_set_lines(0, first, row, false, { '', '##', '', '' })
    return api.nvim_win_set_cursor(0, { first + 4, 0 })
  end
  if doc.is_rule(d.lines[first]) then return end -- もう区切ってある
  api.nvim_buf_set_lines(0, first, row, false, { '', '---', '', '' })
  api.nvim_win_set_cursor(0, { first + 4, 0 })
end

--- [ と ]: 区切り（---）の間を移動する。[ は今の話の頭へ、もう頭にいれば前の話の頭へ。] は次の話の頭へ
function M._topic(dir)
  if in_toc() then return end
  local row, to = api.nvim_win_get_cursor(0)[1], nil
  local all = doc.topics(api.nvim_buf_get_lines(0, 0, -1, false))
  for _ = 1, vim.v.count1 do
    local at
    for _, l in ipairs(all) do
      if dir > 0 and l > row then at = l break end
      if dir < 0 and l < row then at = l end
    end
    if not at then break end
    row, to = at, at
  end
  if not to then return end
  vim.cmd("normal! m'")
  api.nvim_win_set_cursor(0, { to, 0 })
end

--- 普段は、まだ目次に入れていない次（前）の話の頭へ。
--- 選んでいる時（ビジュアルモード）は、} で区切り（---）の中の一番最後の字へ、{ で一番最初の字へ。そこにいれば次（前）の区切り
function M._para(dir)
  if in_toc() then return end
  if fn.mode() == 'n' then
    if not doc.parse(0).journal then return end
    local row, to, any = api.nvim_win_get_cursor(0)[1], nil, false
    local done, secs = doc.done(buf_lines(0), growing(api.nvim_get_current_buf()))
    local left = vim.v.count1
    for k = dir > 0 and 1 or #secs, dir > 0 and #secs or 1, dir do
      local l = secs[k].first
      any = any or not done[k]
      if not done[k] and left > 0 and (l - row) * dir > 0 then to, left = l, left - 1 end
    end
    if not to then return say(any and T(dir > 0 and 'この先は全部入っています' or 'この前は全部入っています') or T('全部入っています')) end
    vim.cmd("normal! m'")
    return api.nvim_win_set_cursor(0, { to, 0 })
  end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local lines, to = api.nvim_buf_get_lines(0, 0, -1, false), nil
  local all = (dir > 0 and doc.ends or doc.topics)(lines)
  local function last_col(r) return math.max(0, #lines[r] - #fn.matchstr(lines[r], '.$')) end
  for _ = 1, vim.v.count1 do
    local at
    for _, r in ipairs(all) do
      if dir > 0 then
        if r > row or (r == row and last_col(r) > col) then at = { r, last_col(r) } break end
      elseif r < row or (r == row and col > 0) then
        at = { r, 0 }
      end
    end
    if not at then break end
    row, col, to = at[1], at[2], at
  end
  if not to then return end
  vim.cmd("normal! m'")
  api.nvim_win_set_cursor(0, to)
end

--- Ctrl+J: どこにいても、今日のジャーナルの一番下で書く。もう一番下で書いていれば、区切り（---）を入れる
function M._bottom()
  local day = name_of(0) == (M.writing or dates.today()) -- 0時を過ぎても、区切るまでは書いている日
  if day and not in_toc() and fn.mode() == 'i' then
    local row, col = unpack(api.nvim_win_get_cursor(0))
    local rest = api.nvim_buf_get_lines(0, row - 1, -1, false)
    rest[1] = rest[1]:sub(col + 1)
    if not table.concat(rest):match('%S') then return M._rule() end
  end
  if not day then return M.today() end
  M._leave()
  if valid() then close_screen(in_toc() and S.left or api.nvim_get_current_win()) end
  if not doc.parse(0).journal then return say(T('「%s」がありません'):format(lang.head(doc.JOURNAL):sub(3))) end
  write_at_end()
end

--- 添付の行を、カーソルの所に入れて、その下へ
local function put_lines(new, why)
  if why then vim.notify('almanote: ' .. why, vim.log.levels.WARN) end
  if #new == 0 then return end
  local row = api.nvim_win_get_cursor(0)[1]
  local blank = not api.nvim_get_current_line():match('%S')
  local insert = fn.mode() == 'i'
  new = vim.deepcopy(new)
  if insert then new[#new + 1] = '' end
  local at = blank and row - 1 or row
  -- かたまりの間は、空行を1つ（下の文とはくっつける）。添付を続けて入れる時は、その間も
  for i = #new, 2, -1 do
    if new[i]:find('attachments/', 1, true) and new[i - 1]:find('attachments/', 1, true) then table.insert(new, i, '') end
  end
  local above = api.nvim_buf_get_lines(0, 0, -1, false)[at] or ''
  if above:match('%S') and not above:match('^# ') and not above:match('^%s*[-*+] ') and not doc.is_mark(above) then table.insert(new, 1, '') end
  api.nvim_buf_set_lines(0, at, row, false, new)
  api.nvim_win_set_cursor(0, { at + #new, 0 })
  for _, l in ipairs(new) do
    local src = media.image_line(l)
    if src and not src:lower():match('%.png$') and media.supported() and not media.can_convert() then
      vim.notify('almanote: ' .. T('PNG 以外の画像を出すには ImageMagick が要ります（sudo apt install imagemagick）'), vim.log.levels.WARN)
    end
  end
end

--- 添付してよい所か（日ではジャーナルの中だけ）
local function can_attach()
  local d = doc.parse(0)
  local row = api.nvim_win_get_cursor(0)[1]
  local _, top = doc.head(d.lines)
  return not in_toc() and row > (d.journal or top)
end

--- 画像の URL を貼った時: まず URL の行を入れて、取ってこられたら画像に差し替える（待たずに書き続けられる）
local ns_fetch = api.nvim_create_namespace('almanote.fetch')
local function put_url(url)
  local buf = api.nvim_get_current_buf()
  local at = api.nvim_win_get_cursor(0)[1]
  put_lines({ url })
  for i = at, at + 1 do
    if fn.getline(i) == url then at = i break end
  end
  local id = api.nvim_buf_set_extmark(buf, ns_fetch, at - 1, 0, { virt_text = { { T(' 画像を取ってきています…'), 'AlmanoteDim' } } })
  media.fetch(M.dir, url, function(line, why)
    if not api.nvim_buf_is_loaded(buf) then return end
    local row = api.nvim_buf_get_extmark_by_id(buf, ns_fetch, id, {})[1]
    api.nvim_buf_del_extmark(buf, ns_fetch, id)
    if not line then return vim.notify('almanote: ' .. why .. T('。URL のまま残しました'), vim.log.levels.WARN) end
    if row and api.nvim_buf_get_lines(buf, row, row + 1, false)[1] == url then
      api.nvim_buf_set_lines(buf, row, row + 1, false, { line })
      after_sync(buf)
      save_soon(buf)
    end
  end)
end

--- ページの URL を貼った時: まず URL を入れて、取ってこられたらタイトルのリンクに変える。
--- 空の行に貼ったなら、その上にサムネイルも付ける
local function put_page(url)
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local row, col = unpack(api.nvim_win_get_cursor(win))
  local line = api.nvim_get_current_line()
  local alone, insert = not line:match('%S'), fn.mode() == 'i'
  if not insert and #line > 0 then col = col + #fn.matchstr(line:sub(col + 1), '^.') end
  api.nvim_buf_set_text(buf, row - 1, col, row - 1, col, { url })
  api.nvim_win_set_cursor(win, { row, col + #url - (insert and 0 or 1) })
  local id = api.nvim_buf_set_extmark(buf, ns_fetch, row - 1, col, { end_row = row - 1, end_col = col + #url, virt_text = { { T(' タイトルを取ってきています…'), 'AlmanoteDim' } } })
  local function done()
    after_sync(buf)
    save_soon(buf)
  end
  web.get(url, function(p)
    if not api.nvim_buf_is_loaded(buf) then return end
    local r, c, d = unpack(api.nvim_buf_get_extmark_by_id(buf, ns_fetch, id, { details = true }))
    api.nvim_buf_del_extmark(buf, ns_fetch, id)
    -- 待つ間に消したり直したりしていたら、触らない
    if not r or d.invalid or d.end_row ~= r or (api.nvim_buf_get_lines(buf, r, r + 1, false)[1] or ''):sub(c + 1, d.end_col) ~= url then return end
    if p and p.picture and alone then
      return media.fetch(M.dir, url, function(img)
        for i, l in ipairs(img and api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_lines(buf, 0, -1, false) or {}) do
          if l == url then
            api.nvim_buf_set_lines(buf, i - 1, i, false, { img })
            return done()
          end
        end
      end)
    end
    if not p or not p.title then return say(T('タイトルを取ってこられませんでした。URL のまま残しました')) end
    local link = web.link(p.title, url)
    local cursors = {}
    for _, w in ipairs(fn.win_findbuf(buf)) do cursors[w] = api.nvim_win_get_cursor(w) end
    api.nvim_buf_set_text(buf, r, c, r, d.end_col, { link })
    for w, pos in pairs(cursors) do -- 書いている所を、リンクの長さの分ずらす
      if pos[1] == r + 1 and pos[2] > c then
        api.nvim_win_set_cursor(w, { r + 1, pos[2] >= d.end_col and pos[2] + #link - #url or c })
      end
    end
    done()
    if not alone or not p.image then return end
    local at = api.nvim_buf_set_extmark(buf, ns_fetch, r, c, {})
    media.fetch(M.dir, p.image, function(img)
      if not img or not api.nvim_buf_is_loaded(buf) then return end
      local r2 = api.nvim_buf_get_extmark_by_id(buf, ns_fetch, at, {})[1]
      api.nvim_buf_del_extmark(buf, ns_fetch, at)
      if not r2 or not (api.nvim_buf_get_lines(buf, r2, r2 + 1, false)[1] or ''):find(link, 1, true) then return end
      api.nvim_buf_set_lines(buf, r2, r2, false, { (img:gsub('^!%[%]', '![サムネイル]')) })
      done()
    end)
  end)
end

--- 貼る文字が URL 1つだけなら、画像やページとして入れて true を返す
local function paste_url(text)
  if not can_attach() then return end
  if media.image_url(text) then
    put_url(media.image_url(text))
    return true
  end
  if M.config.links and web.url(text) then
    put_page(web.url(text))
    return true
  end
end

--- その日の最初に貼る前に、一番上の区切りを入れておく（u で貼ったままに戻しても、区切りは残るように）
local function first_text(buf)
  local d = doc.parse(buf)
  if not blank[buf] or not d.journal then return end
  for i = d.journal + 1, #d.lines do if doc.is_rule(d.lines[i]) or doc.is_head(d.lines[i]) then return end end
  put(buf, doc.top_rule(d.lines, doc.heading_day(d.lines) and '##' or '---'))
  api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(buf), 0 })
end

--- 文字はそのまま貼る（句読点や改行は足さない）。その日の最初なら、区切りを先に入れる
--- put は貼る関数。at は、貼り始める前のカーソル（分けて届く時だけ）
local function put_text(put, at)
  if can_attach() and not at then first_text(api.nvim_get_current_buf()) end
  return put()
end

--- Ctrl+V: 画像・ファイル・画像の URL は添付、文字はそのまま貼る
function M._paste()
  if can_attach() then
    local new, why = media.from_clipboard(M.dir)
    if new then return put_lines(new, why) end
  end
  local text = fn.getreg('+')
  if paste_url(text) then return end
  if text == '' then
    if not can_attach() then return say(T('画像は、ジャーナルの中で貼れます')) end
    local tool = media.missing_tool()
    return say(tool and T('画像を貼るには道具が要ります。端末で: ') .. tool or T('貼れるもの（画像・ファイル・文字）がありません'))
  end
  M._raw = true -- 下の vim.paste では、もう一度整えない
  put_text(function() if fn.mode() == 'i' then api.nvim_paste(text, false, -1) else vim.cmd('normal! "+p') end end)
  M._raw = nil
end

--- 端末にファイルを落とすと、その場所が文字で貼られてくる。ファイルなら添付にする
local function hook_paste()
  local paste, held = vim.paste, nil
  local got, from -- 分けて届いた文字と、貼り始めた所
  vim.paste = function(lines, phase)
    if not name_of(api.nvim_get_current_buf()) or fn.mode() == 'c' then return paste(lines, phase) end
    if phase == 1 and ((lines[1] or ''):match('^%s*[\'"]?/') or (lines[1] or ''):match('^%s*"?%a:[/\\]')) or phase == 1 and (lines[1] or ''):match('^%s*[\'"]?%a+://') then
      held = vim.deepcopy(lines)
      return true
    elseif held and phase > 1 then
      held[#held] = held[#held] .. (lines[1] or '')
      vim.list_extend(held, lines, 2)
      if phase == 2 then return true end
      lines, phase, held = held, -1, nil
    end
    if phase == -1 and can_attach() then
      local files = media.paths(table.concat(lines, '\n'))
      if files then
        put_lines(media.add_files(M.dir, files))
        return true
      end
      if #lines <= 2 and paste_url(table.concat(lines, '\n')) then return true end
    end
    if M._raw then return paste(lines, phase) end
    if phase == -1 then return put_text(function() return paste(lines, phase) end) end
    if phase == 1 then
      first_text(api.nvim_get_current_buf())
      got, from = '', api.nvim_win_get_cursor(0)
      -- ノーマルモードでは、カーソルの字の後ろに入る
      if fn.mode() ~= 'i' then from[2] = from[2] + #fn.matchstr(fn.getline(from[1]):sub(from[2] + 1), '^.') end
    end
    got = (got or '') .. table.concat(lines, '\n')
    if phase == 3 and from then return put_text(function() return paste(lines, phase) end, from) end
    return paste(lines, phase)
  end
end

--- o / O（目次の中）
function M._open(above)
  settle()
  local row = api.nvim_win_get_cursor(0)[1]
  local id, _, ind = doc.item(api.nvim_get_current_line())
  if id ~= S.id then return write_item(S.id) end -- 左を先へ進めていたら、その区切りの行を足す
  local at = (above and doc.item(api.nvim_get_current_line())) and row - 1 or row
  api.nvim_buf_set_lines(0, at, at, false, { doc.prefix(id or S.id, ind) })
  api.nvim_win_set_cursor(0, { at + 1, 0 })
  vim.cmd('startinsert!')
end

--- cc / S（目次の中）: 隠れたリンクは残して書き直す
function M._change()
  local id, len, ind = doc.item(api.nvim_get_current_line())
  fn.setreg('"', api.nvim_get_current_line():sub(len + 1), 'l')
  api.nvim_set_current_line(doc.prefix(id, ind))
  vim.cmd('startinsert!')
end

--- 書く画面: 右に今いる所、左にその一つ下を出す。もう一度で閉じる
--- quiet なら、見るだけで書き始めない
function M.write(quiet)
  if valid() then return M.finish() end
  S = nil
  local buf = api.nvim_get_current_buf()
  local name = name_of(buf)
  if not name then return say(T('almanote のファイルで使います')) end
  if dates.kind(name) == 'note' then return say(T('名前をつけたファイルでは、gm は使いません')) end
  if dates.kind(name) ~= 'day' then return M._write_section(buf, quiet) end
  local bare = #doc.parse(buf).marks == 0
  if doc.blank(buf_lines(buf)) or not doc.ensure_marks(buf, math.huge) then return say(T('ジャーナルにまだ何も書いてありません')) end
  doc.ensure_toc(buf)
  busy = true
  vim.cmd('silent! only')
  local left = api.nvim_get_current_win()
  vim.cmd('rightbelow vsplit')
  local right = api.nvim_get_current_win()
  plain(left)
  plain(right)
  S = { kind = 'toc', left = left, right = right, buf = buf, from = { name = name }, fresh = {}, had = doc.shape(buf_lines(buf)) }
  if bare then S.fresh[doc.parse(buf).marks[1].id] = true end
  set_width()
  local o = vim.wo[right][0]
  o.foldmethod, o.foldenable, o.foldtext = 'manual', true, '""'
  o.concealcursor = 'nvic'
  o.fillchars, o.number, o.relativenumber = 'fold: ', false, false
  vim.wo[left][0].scrolloff, o.scrolloff = 0, 0
  vim.wo[left][0].smoothscroll = true
  render(buf)
  tile()
  remember(buf)
  fold_journal()
  busy = false
  -- 直前に書いた文のあるブロックから。時刻の無い日は、最後のブロック
  local d = doc.parse(buf)
  local wrote, id = stamp.latest(track(buf)) or #d.lines, d.marks[1].id
  for _, m in ipairs(d.marks) do if m.lnum <= wrote then id = m.id end end
  -- まとめがまだ無ければ、すぐ書ける。もうあれば、そのまとめの上で止まる（見返す時に、書き込みにならない）
  local has = vim.iter(d.items):any(function(it) return it.id == id end)
  local toc = doc.parse(buf).toc
  if has or quiet then
    if not has then api.nvim_win_set_cursor(right, { toc, 0 }) end
    look(id)
  else write_item(id) end
  api.nvim_win_call(right, function() fn.winrestview({ topline = toc }) end)
end

--- gm を開かずに、gm と同じ区切り（画面に入る分ずつ）でブロックの目印を付けて、f を呼ぶ。使わなかった目印は消す
local function in_blocks(buf, f)
  if valid() and S.kind == 'toc' and S.buf == buf then
    tile()
    f()
    S.had = doc.shape(buf_lines(buf)) -- ここで入れた分は、閉じる時に画面全部のまとめとはみなさない
    return
  end
  local was, bare = S, #doc.parse(buf).marks == 0
  if not doc.ensure_marks(buf, math.huge) then return end
  busy = true
  local left = math.min(0.9, math.max(0.1, tonumber(M.config.left) or 0.6))
  -- gm で左右に分けた時の高さ。窓が1つなら今の窓と同じ（下のバーが出る分だけ引く）
  local high = fn.winlayout()[1] == 'leaf' and api.nvim_win_get_height(0) - (vim.o.laststatus == 1 and 1 or 0)
    or vim.o.lines - vim.o.cmdheight - (vim.o.laststatus > 0 and 1 or 0)
  local win = api.nvim_open_win(buf, false, {
    relative = 'editor', row = 0, col = 0, style = 'minimal', focusable = false, hide = true, noautocmd = true,
    width = math.floor(vim.o.columns * left), height = math.max(1, high),
  })
  plain(win)
  local s = { kind = 'toc', left = win, right = win, buf = buf, fresh = {} }
  S = s
  if bare then s.fresh[doc.parse(buf).marks[1].id] = true end
  local ok, err = pcall(function()
    render(buf)
    tile()
    f()
    untile(s)
  end)
  S = was
  api.nvim_win_close(win, true)
  busy = false
  if not ok then error(err, 0) end
end

--- カーソルのある話（区切りから区切りまで）を、目次に入れる。gA は初めの40文字、ga は自分で書く。
--- もう入れてある話で ga を押すと、その目次を直す
-- ga の窓。1行に1つの名前。Enter（ノーマルなら Esc・q も）や、ほかの窓へ移ると、閉じて目次に入れる
local function names_window(names, done)
  local b = api.nvim_create_buf(false, true)
  vim.bo[b].bufhidden = 'wipe'
  api.nvim_buf_set_lines(b, 0, -1, false, vim.list_extend(vim.list_extend({}, names), { '' }))
  local width = math.max(20, math.min(60, vim.o.columns - 4))
  local height = math.max(1, math.min(#names + 1, vim.o.lines - 4))
  local win = api.nvim_open_win(b, true, { relative = 'editor', style = 'minimal', border = 'rounded', title = T('目次の名前'),
    width = width, height = height, row = math.floor((vim.o.lines - height) / 3), col = math.floor((vim.o.columns - width) / 2) })
  -- 長い名前は折り返すので、高さは見た目の行数で決める（足りないと、前の名前が隠れる）
  local function fit()
    if not api.nvim_win_is_valid(win) then return end
    local rows = api.nvim_win_text_height(win, {}).all
    api.nvim_win_set_height(win, math.max(1, math.min(rows, vim.o.lines - 4)))
    if rows <= vim.o.lines - 4 then api.nvim_win_call(win, function() fn.winrestview({ topline = 1 }) end) end
  end
  api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, { buffer = b, callback = fit })
  local closed = false
  local function close()
    if closed then return end
    closed = true
    local got = {}
    for _, l in ipairs(api.nvim_buf_get_lines(b, 0, -1, false)) do
      l = vim.trim((l:gsub('[\r%z]+', ' ')))
      if l ~= '' then got[#got + 1] = l end
    end
    if fn.mode() == 'i' then vim.cmd('stopinsert') end
    if M.config.ime then M._ime_off() end
    if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    done(got)
  end
  vim.keymap.set({ 'n', 'i' }, '<CR>', close, { buffer = b, nowait = true })
  vim.keymap.set('n', '<Esc>', close, { buffer = b, nowait = true })
  vim.keymap.set('n', 'q', close, { buffer = b, nowait = true })
  api.nvim_create_autocmd('WinLeave', { buffer = b, once = true, callback = function() vim.schedule(close) end })
  vim.keymap.set({ 'n', 'i' }, '<C-v>', function() -- 名前は1行なので、改行は空白にして貼る
    local text = vim.trim((fn.getreg('+'):gsub('%s*[\r\n]+%s*', ' ')))
    if text ~= '' then api.nvim_put({ text }, 'c', fn.mode() ~= 'i', true) fit() end
  end, { buffer = b, nowait = true })
  api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(b), 0 })
  fit()
  vim.cmd('startinsert')
end

--- Ctrl+U（見出しの行）: ## は残して、文だけ消す。書いている時は、カーソルより前の文
function M._cut_head()
  local line, col = api.nvim_get_current_line(), api.nvim_win_get_cursor(0)[2]
  local head = line:match('^##+[ \t]+')
  if not head then return end
  local row = api.nvim_win_get_cursor(0)[1]
  if fn.mode() == 'i' then
    if col <= #head then return end
    api.nvim_set_current_line(head .. line:sub(col + 1))
  else
    api.nvim_set_current_line(head)
  end
  api.nvim_win_set_cursor(0, { row, #head })
end

--- ga で書いている時の Enter: 下に次の ## を足す。空の ## で押せば、終わる
--- 「##」の行の終わりで Enter: 1行空けた所で書く
function M._after_head()
  local row = api.nvim_win_get_cursor(0)[1]
  local function line(k) return api.nvim_buf_get_lines(0, k - 1, k, false)[1] end
  if (line(row + 1) or 'x'):match('%S') then api.nvim_buf_set_lines(0, row, row, false, { '' }) end
  if (line(row + 2) or 'x'):match('%S') then api.nvim_buf_set_lines(0, row + 1, row + 1, false, { '' }) end
  api.nvim_win_set_cursor(0, { row + 2, 0 })
end

function M._head_enter()
  local line, row = api.nvim_get_current_line(), api.nvim_win_get_cursor(0)[1]
  if doc.head_name(line) == '' then return vim.cmd('stopinsert') end
  local head = line:match('^#+') .. ' '
  api.nvim_buf_set_lines(0, row, row, false, { head })
  api.nvim_win_set_cursor(0, { row + 1, #head })
end

--- 話の見出しの並びから、空の ## を消す（名前が1つも無ければ、区切りとして1つ残す）
local function drop_empty(buf, at)
  local lines = buf_lines(buf)
  local function part(k) return lines[k] and (doc.is_head(lines[k]) or not lines[k]:match('%S')) end
  local a, b = at, at
  while part(a - 1) do a = a - 1 end
  while part(b + 1) do b = b + 1 end
  local empty, named = {}, false
  for k = a, b do
    if doc.is_head(lines[k]) then
      if doc.head_name(lines[k]) == '' then empty[#empty + 1] = k else named = true end
    end
  end
  for j = #empty, named and 1 or 2, -1 do api.nvim_buf_set_lines(buf, empty[j] - 1, empty[j], false, {}) end
end

--- 「##」の日の ga / gA: この話の見出しに名前を書く。ga は見出しの右端へ行き、Enter で次の見出し。抜ければ元の所へ戻る
function M._name(buf, lines, i, auto)
  local s = doc.sections(lines)[i]
  local empty, last, named = nil, nil, 0
  for k = math.max(s.rule, 1), s.first - 1 do
    if doc.is_head(lines[k]) then
      last = k
      if doc.head_name(lines[k]) == '' then empty = empty or k else named = named + 1 end
    end
  end
  local title
  if auto then
    if named > 0 then return say(T('もう名前があります。直すなら ga')) end
    title = doc.lead(lines, s, 40)
    if title == '' then return say(T('文字がありません。ga で書いてください')) end
  end
  local ns = api.nvim_create_namespace('almanote.name')
  local cur = api.nvim_win_get_cursor(0)
  local back = api.nvim_buf_set_extmark(buf, ns, cur[1] - 1, cur[2], {})
  local at = auto and empty or (not auto and last) or nil
  if at then
    local l = lines[at]
    if auto then l = l:match('^#+') .. ' ' .. title
    elseif doc.head_name(l) == '' then l = l:match('^#+') .. ' ' end
    api.nvim_buf_set_lines(buf, at - 1, at, false, { l })
  else
    local l = '## ' .. (title or '')
    if last then
      at = last + 1
      api.nvim_buf_set_lines(buf, last, last, false, { l })
    elseif s.rule > 0 then
      at = s.rule + 2
      api.nvim_buf_set_lines(buf, s.rule, s.rule, false, { '', l })
    else
      at = s.first
      api.nvim_buf_set_lines(buf, at - 1, at - 1, false, { l, '' })
    end
  end
  local group = api.nvim_buf_set_extmark(buf, ns, at - 1, 0, {})
  local enter
  local function finish(typed)
    if typed then
      if enter and enter.buffer == 1 then fn.mapset('i', false, enter) else pcall(vim.keymap.del, 'i', '<CR>', { buffer = buf }) end
      drop_empty(buf, api.nvim_buf_get_extmark_by_id(buf, ns, group, {})[1] + 1)
      local pos = api.nvim_buf_get_extmark_by_id(buf, ns, back, {})
      if pos[1] and api.nvim_get_current_buf() == buf then pcall(api.nvim_win_set_cursor, 0, { pos[1] + 1, pos[2] }) end
    end
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    tidy(buf)
    after_sync(buf)
    save_soon(buf)
  end
  if auto then return finish(false) end
  api.nvim_win_set_cursor(0, { at, 0 })
  enter = fn.maparg('<CR>', 'i', false, true)
  vim.keymap.set('i', '<CR>', function()
    return api.nvim_get_current_line():match('^##') and "<Cmd>lua require'almanote'._head_enter()<CR>" or '<CR>'
  end, { buffer = buf, expr = true })
  api.nvim_create_autocmd('InsertLeave', { buffer = buf, once = true, callback = function() vim.schedule(function()
    if api.nvim_buf_is_loaded(buf) then finish(true) end
  end) end })
  vim.cmd('startinsert!')
end

function M.entry(auto)
  local buf = api.nvim_get_current_buf()
  local note = dates.kind(name_of(buf) or '') == 'note'
  -- 名前をつけたファイルでは、見出し（目次・本文）を足した後の形で考えて、入れる時に足す
  local function view()
    local lines, row = buf_lines(buf), api.nvim_win_get_cursor(0)[1]
    if note then
      local new, first = doc.ensure_body(lines)
      if first then lines, row = new, row >= first and row + #new - #lines or 0 end
    end
    return doc.parse_lines(lines), row
  end
  local d, row = view()
  if in_toc() or not d.journal or row <= d.journal then return say(T(note and '本文の中で使います' or 'ジャーナルの中で使います')) end
  local i = doc.section_of(d.lines, row)
  if not i then return say(T('ここにはまだ何も書いてありません')) end
  if not note and doc.heading_day(d.lines) then return M._name(buf, d.lines, i, auto) end
  local function changed()
    remember(buf)
    after_sync(buf)
    save_soon(buf)
  end
  if auto then
    if doc.done(d.lines, growing(buf))[i] then return say(T('もう目次に入っています。直すなら ga')) end
    local title = doc.lead(d.lines, doc.sections(d.lines)[i], 40)
    if title == '' then return say(T('文字がありません。ga で書いてください')) end
    if note then put(buf, d.lines) end
    in_blocks(buf, function() put(buf, doc.add_entry(buf_lines(buf), i, title, growing(buf))) end)
    return changed()
  end
  local names = {}
  for _, at in ipairs(doc.entries(d.lines, i)) do
    local _, len = doc.item(d.lines[at])
    names[#names + 1] = d.lines[at]:sub(len + 1)
  end
  local head = d.lines[doc.sections(d.lines)[i].first]
  names_window(names, function(got)
    if vim.deep_equal(got, names) or not api.nvim_buf_is_valid(buf) or api.nvim_get_current_buf() ~= buf then return end
    -- 書いている間に、外から中身が変わっていたら、場所を探し直す
    d, row = view()
    i = doc.section_of(d.lines, row)
    if not i or d.lines[doc.sections(d.lines)[i].first] ~= head then return say(T('中身が変わりました。もう一度押してください')) end
    if note then put(buf, d.lines) end
    in_blocks(buf, function() put(buf, doc.set_names(buf_lines(buf), i, got, growing(buf))) end)
    changed()
  end)
end

--- 一番下の行の、最後の字の後ろで書き始める
write_at_end = function()
  local n = api.nvim_buf_line_count(0)
  local len = #fn.getline(n)
  if fn.mode() ~= 'i' then vim.cmd('startinsert!') end
  api.nvim_win_set_cursor(0, { n, len })
end

---------------------------------------------------------------------------
-- ファイルを開く
---------------------------------------------------------------------------
local function edit(p)
  vim.cmd('keepalt edit ' .. fn.fnameescape(p))
  -- 自動実行の中から開いた時は BufReadPost が来ないので、ここで用意する
  local buf = api.nvim_get_current_buf()
  M._attach(buf)
  if name_of(buf) and not base[buf] then if fn.filereadable(p) == 1 then load(buf) render(buf) else base[buf] = {} end end
end

M._edit = edit

--- 週・月・年・indexのファイルに、下にあるものへのリンクを揃える
local function fill(buf, name)
  local seen = {}
  for f in vim.fs.dir(M.dir) do
    local n = f:match('^(.*)%.md$')
    while n and dates.kind(n) do
      local p = dates.parent(n)
      if p == name then seen[n] = true end
      n = p
    end
  end
  for n in vim.spairs(seen) do doc.add_section(buf, n, dates.label(n)) end
end

function M.today()
  M._leave()
  if valid() then close_screen() end
  S = nil
  save_all()
  fn.mkdir(M.dir, 'p')
  watch()
  M.writing = dates.today()
  local new = fn.filereadable(path(dates.today())) == 0
  edit(path(dates.today()))
  if new and api.nvim_buf_line_count(0) == 1 and api.nvim_get_current_line() == '' then
    local lines = doc.new_day(dates.today())
    api.nvim_buf_set_lines(0, 0, -1, false, vim.list_extend(vim.deepcopy(lines), { '' }))
    vim.bo.modified = false -- 何も書かなければ、ファイルは作らない
    remember(api.nvim_get_current_buf())
    base[api.nvim_get_current_buf()] = lines
  else
    doc.ensure_head(0, dates.today(), dates.today())
  end
  render(0)
  write_at_end()
end

--- 名前で開く。週・月・年・indexなら、下へのリンクを揃える
local function open(name)
  edit(path(name))
  local buf = api.nvim_get_current_buf()
  local kind = dates.kind(name)
  if kind ~= 'day' and kind ~= 'note' then fill(buf, name) end
  if kind ~= 'note' and (kind ~= 'day' or fn.filereadable(path(name)) == 1) then doc.ensure_head(buf, name, doc.created(path(name), name)) end
  render(buf)
  return buf
end

M._open_name = open

--- 移動する前の場所を trail に積んでおいて、Backspace で一つずつ戻る

local function leave()
  local name = name_of(0)
  if not name then return end
  trail[#trail + 1] = { screen = valid() and S or nil, win = api.nvim_get_current_win(), name = name, pos = api.nvim_win_get_cursor(0) }
  if #trail > 100 then table.remove(trail, 1) end
end

M._leave = leave
function M._forget() trail = {} M._spots() end

function M.back()
  local t = table.remove(trail)
  if not t then return say(T('これより前はありません')) end
  if valid() and S ~= t.screen then close_screen(api.nvim_get_current_win()) end
  if valid() then api.nvim_set_current_win(t.win) end
  if name_of(0) ~= t.name then
    save(0)
    open(t.name)
    if valid() and t.win == S.left then S.child = t.name end
    plain(0)
  end
  api.nvim_win_set_cursor(0, { math.min(t.pos[1], api.nvim_buf_line_count(0)), t.pos[2] })
end

--- 1画面にして、今いる窓のファイルの名前を返す
local function single()
  if valid() then close_screen(api.nvim_get_current_win()) end
  S = nil
  save(0)
  return name_of(0)
end

local function goto_section(buf, name)
  local head = name and doc.section(buf, name)
  api.nvim_win_set_cursor(0, { head or 1, 0 })
end

--- 上へ移動。カーソルは、いたファイルのリンクの上（Enter で戻れる）
function M.up()
  leave()
  local name = single()
  if not name then return say(T('almanote のファイルで使います')) end
  local parent = dates.parent(name)
  if not parent then return say(T('ここが一番上です')) end
  goto_section(open(parent), name)
end

-- gi / gI: 暦の一覧。一覧（flat）と、index からのリンク（tree）を Tab で切り替える。gI は左に出す
local calview = 'flat' -- 最後に使った方
local cal -- 出している物 { win, buf, side, from = 元のバッファ, pos, name = 元のファイル, rows }

local function cal_close()
  local c = cal
  cal = nil
  if not c then return end
  if c.side then
    if api.nvim_win_is_valid(c.win) then api.nvim_win_close(c.win, true) end
  elseif api.nvim_win_is_valid(c.win) and api.nvim_buf_is_valid(c.from) then
    save(0)
    api.nvim_win_set_buf(c.win, c.from)
    api.nvim_win_set_cursor(c.win, c.pos)
  end
end

local cal_show

local function cal_keys(buf)
  local o = { buffer = buf, nowait = true }
  vim.keymap.set('n', '<Space>', function()
    calview = calview == 'flat' and 'tree' or 'flat'
    cal_show()
  end, o)
  -- Tab は、ほかの画面と同じで次のリンクへ。一覧の形では、行がそのままリンク
  local function step(dir)
    if calview == 'tree' then return M._link(dir) end
    local rows, at = cal and cal.rows or {}, api.nvim_win_get_cursor(0)[1]
    for k = at + dir, dir > 0 and #rows or 1, dir do
      if rows[k] then return api.nvim_win_set_cursor(0, { k, 0 }) end
    end
  end
  vim.keymap.set('n', '<Tab>', function() step(1) end, o)
  vim.keymap.set('n', '<S-Tab>', function() step(-1) end, o)
  for _, k in ipairs({ M.config.keys.top, M.config.keys.top_side }) do vim.keymap.set('n', k, cal_close, { buffer = buf }) end
end

local function cal_jump()
  local c = cal
  local r = c and c.rows[api.nvim_win_get_cursor(0)[1]]
  if not r then return end
  if c.side then
    vim.cmd('wincmd p')
    if api.nvim_get_current_win() == c.win then vim.cmd('rightbelow vsplit') end
  else
    cal = nil
    api.nvim_win_set_buf(0, c.from)
  end
  leave()
  save(0)
  local buf = open(r.name)
  -- 開いた時に頭が足されると行がずれるので、同じ中身の行を、元の場所の近くから探す
  local lines, row = buf_lines(buf), nil
  local want = c.files[r.name][r.lnum]
  for i, l in ipairs(lines) do
    local same = l == want
    if r.title then same = doc.item(l) ~= nil and l:sub(-#r.title) == r.title end
    if same and (not row or math.abs(i - r.lnum) < math.abs(row - r.lnum)) then row = i end
  end
  row = row or math.min(r.lnum, #lines)
  if r.title then row = doc.toc_place(lines, doc.item(lines[row]) or 0, r.title, row) or row end
  api.nvim_win_set_cursor(0, { row, 0 })
end

cal_show = function()
  local c = cal
  api.nvim_set_current_win(c.win)
  save(0)
  if calview == 'tree' then
    cal_keys(open(dates.INDEX))
    return
  end
  local files = {}
  c.files = {}
  for f in vim.fs.dir(M.dir) do
    local n = f:match('^(.*)%.md$')
    if n and dates.kind(n) then
      c.files[n] = tree.read(M.dir .. '/' .. f) or {}
      files[#files + 1] = { name = n, lines = c.files[n] }
    end
  end
  c.rows = doc.calendar(files)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.tbl_map(function(r) return r.text end, c.rows))
  vim.bo[buf].modifiable = false
  api.nvim_win_set_buf(c.win, buf)
  vim.bo[buf].filetype = 'markdown'
  vim.wo[c.win].conceallevel = 2
  c.buf = buf
  cal_keys(buf)
  vim.keymap.set('n', '<CR>', cal_jump, { buffer = buf, nowait = true })
  for _, k in ipairs({ 'q', '<Esc>' }) do vim.keymap.set('n', k, cal_close, { buffer = buf, nowait = true }) end
  api.nvim_win_set_cursor(c.win, { doc.calendar_at(c.rows, c.name), 0 })
  vim.cmd('normal! zz')
end

--- gi: 画面いっぱい。gI（side）: 左に出す
function M.top(side)
  if cal and api.nvim_win_is_valid(cal.win) and (api.nvim_get_current_buf() == cal.buf or name_of(0) == dates.INDEX) then return cal_close() end
  cal_close()
  local name = single() or dates.today()
  save_all()
  local c = { side = side, from = api.nvim_get_current_buf(), pos = api.nvim_win_get_cursor(0), name = name }
  if side then
    vim.cmd('topleft ' .. math.max(30, math.floor(vim.o.columns * 0.35)) .. 'vsplit')
  end
  c.win = api.nvim_get_current_win()
  cal = c
  cal_show()
end

--- カーソルのある見出しの名前（見出しより上にいれば最初の見出し）
local function section_at(buf, row)
  local first, hit
  for i, l in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local n = l:match('^# %[.-%]%(([^)]+)%.md%)')
    if n then
      first = first or n
      if i <= row then hit = n end
    end
  end
  return hit or first
end

--- 左に、下のファイルを出す
local function show_child(name)
  if S.child == name or fn.filereadable(path(name)) == 0 and dates.kind(name) == 'day' then return end
  S.child, S.back, S.big = name, nil, nil
  save(api.nvim_win_get_buf(S.left))
  busy = true
  api.nvim_win_call(S.left, function()
    open(name)
    plain(S.left)
    render(0)
    show_body(S.left)
  end)
  busy = false
end

--- name の見出しの最後に、空の箇条書きを足して書き始める
local function write_bullet(name)
  local _, last = doc.section(S.buf, name)
  api.nvim_buf_set_lines(S.buf, last, last, false, { '- ' })
  render(S.buf)
  api.nvim_win_set_cursor(S.right, { last + 1, 1 })
  show_child(name)
  vim.cmd('startinsert!')
  api.nvim_win_set_cursor(S.right, { last + 1, 2 })
end

function M._write_here() write_bullet(section_at(S.buf, api.nvim_win_get_cursor(S.right)[1])) end

function M._write_section(buf, quiet)
  local name = section_at(buf, api.nvim_win_get_cursor(0)[1])
  if not name then return say(T('下にまだ何もありません')) end
  busy = true
  vim.cmd('silent! only')
  local right = api.nvim_get_current_win()
  vim.cmd('leftabove vsplit')
  local left = api.nvim_get_current_win()
  api.nvim_set_current_win(right)
  plain(right)
  S = { kind = 'up', left = left, right = right, buf = buf, from = { name = name_of(buf), section = name } }
  set_width()
  busy = false
  show_child(name)
  local head, last = doc.section(buf, name)
  if head == last and not quiet then write_bullet(name) end
end

--- 週・月・年・indexの書く画面で Tab: 書く所と左を、次（前）の日・週・月へ
function M._step_section(dir)
  local row = api.nvim_win_get_cursor(S.right)[1]
  local name = section_at(S.buf, row)
  local all, at = {}, nil
  for _, l in ipairs(api.nvim_buf_get_lines(S.buf, 0, -1, false)) do
    local n = l:match('^# %[.-%]%(([^)]+)%.md%)')
    if n then all[#all + 1] = n end
    if n and n == name then at = #all end
  end
  local to = at and all[at + dir]
  -- 先に、左の続きを終わりまで見せる（日ならジャーナルの本文も）
  if page(dir, span()) then return end
  if not to then return stop(dir) end
  if fn.mode() ~= 'i' then
    local _, last = doc.section(S.buf, to)
    api.nvim_win_set_cursor(S.right, { last, 0 })
    return show_child(to)
  end
  if api.nvim_get_current_line():match('^%s*%-%s*$') then api.nvim_buf_set_lines(S.buf, row - 1, row, false, {}) end
  write_bullet(to)
end

--- 書く画面で、左の画像の大小を切り替える
function M._size()
  if S.kind == 'toc' then S.small = not S.small or nil else S.big = not S.big or nil end
  render(api.nvim_win_get_buf(S.left))
  if S.kind == 'toc' then
    fold_journal()
    show_chunk(S.id)
  end
  tell_soon()
end

--- 書く画面を終えて、書き始めたファイルへ戻る。週・月・年・indexなら、書いていた日付の見出しの所に
function M.finish()
  if not valid() then return end
  if fn.mode() == 'i' then vim.cmd('stopinsert') end
  local from, up = S.from, S.kind == 'up'
  local section = up and section_at(S.buf, api.nvim_win_get_cursor(S.right)[1])
  close_screen()
  if name_of(0) ~= from.name then
    open(from.name)
    plain(0)
    section = from.section
  end
  if section then goto_section(api.nvim_get_current_buf(), section) end
end

--- 同じ段の、次（前）へ。書いていない日は飛ばす
function M.sibling(dir)
  local writing = valid() and S.kind == 'up'
  local name = writing and name_of(S.buf) or name_of(0)
  if not name then return say(T('almanote のファイルで使います')) end
  if valid() then close_screen(writing and S.right or nil) end
  save(0)
  local to = neighbor(name, dir)
  if to then
    leave()
    open(to)
    api.nvim_win_set_cursor(0, { 1, 0 })
  else
    say(dir > 0 and T('ここが最後です') or T('ここが最初です'))
  end
  if writing then M.write(true) end
end

--- Ctrl＋矢印で動く前にいた所。下の階層へ戻った時に、続きから見られるように
local spots = {}
function M._spots() spots = {} end

local function spot()
  local on = valid()
  local win = on and S.right or api.nvim_get_current_win()
  local s = { pos = api.nvim_win_get_cursor(win), view = api.nvim_win_call(win, fn.winsaveview) }
  if on then
    s.id, s.page, s.child = S.id, S.page, S.child
    s.left = api.nvim_win_call(S.left, fn.winsaveview)
  end
  return s
end

local function restore(name, s)
  if not s then return end
  local on = valid()
  local win, last = on and S.right or api.nvim_get_current_win(), api.nvim_buf_line_count(0)
  local at = { math.min(s.pos[1], last), s.pos[2] }
  if not on then
    if s.id then return end -- 書く画面で見ていた所は、1画面では使わない
    fn.winrestview(s.view)
    return api.nvim_win_set_cursor(win, at)
  end
  if S.kind == 'toc' then
    if s.id and doc.chunk(doc.parse(S.buf), s.id) then look(s.id, nil, s.page) end
    return
  end
  if not s.child then return end
  api.nvim_win_set_cursor(win, at)
  local n = section_at(S.buf, at[1])
  if n then show_child(n) end
  if S.child == s.child then api.nvim_win_call(S.left, function() fn.winrestview(s.left) end) end
end

--- 日に、読むもの（ジャーナル）があるか
local function has_journal(name)
  if dates.kind(name) ~= 'day' then return true end
  if fn.filereadable(path(name)) == 0 then return false end
  local on = false
  for _, l in ipairs(stamp.texts(stamp.parse(fn.readfile(path(name))))) do
    if on and l:match('%S') and not doc.is_mark(l) then return true end
    on = on or l == doc.JOURNAL
  end
  return false
end

--- Ctrl＋矢印: 上（up）・下（down）の階層、同じ階層の前（prev）・次（next）へ。
--- 書く画面では、画面を開いたまま、左右の中身だけを入れ替える
function M._go(dir)
  local on = valid()
  local name = name_of(on and S.buf or 0)
  if not name then return say(T('almanote のファイルで使います')) end
  save_all()
  local to
  if dir == 'up' then
    to = dates.parent(name)
    if not to then return say(T('ここが一番上です')) end
  elseif dir == 'down' then
    if dates.kind(name) == 'day' then return say(T('ここが一番下です')) end
    to = section_at(on and S.buf or 0, api.nvim_win_get_cursor(on and S.right or 0)[1])
    if not to or dates.kind(to) == 'day' and fn.filereadable(path(to)) == 0 or on and not has_journal(to) then return say(T('下にまだ何もありません')) end
  else
    local d = dir == 'next' and 1 or -1
    to = neighbor(name, d)
    while on and to and not has_journal(to) do to = neighbor(to, d) end
    if not to then return say(d > 0 and T('ここが最後です') or T('ここが最初です')) end
  end
  if fn.mode() == 'i' then vim.cmd('stopinsert') end
  leave()
  spots[name] = spot()
  local wide = on and api.nvim_win_get_width(S.left)
  local reading = on and api.nvim_get_current_win() == S.left
  if on then close_screen(S.right) end
  save(0)
  open(to)
  plain(0)
  goto_section(api.nvim_get_current_buf(), dir == 'up' and name or nil)
  if on then
    M.write(true)
    if not valid() then return end
    api.nvim_win_set_width(S.left, wide)
  end
  if dir == 'down' then restore(to, spots[to]) end
  if reading then api.nvim_set_current_win(S.left) end
end

---------------------------------------------------------------------------
-- 日の行をコピーして、週・月・年・indexに貼るとリンクになる
---------------------------------------------------------------------------
local ns_yank = api.nvim_create_namespace('almanote.yank')
local yanked

local function on_yank(buf)
  local e = vim.v.event
  yanked = nil
  local name = name_of(buf)
  if e.operator ~= 'y' or e.regtype ~= 'V' or not name or dates.kind(name) ~= 'day' then return end
  local row = api.nvim_buf_get_mark(buf, '[')[1]
  for i, l in ipairs(e.regcontents) do
    if l:match('%S') and not doc.is_mark(l) then
      api.nvim_buf_clear_namespace(buf, ns_yank, 0, -1)
      local id = api.nvim_buf_set_extmark(buf, ns_yank, row + i - 2, 0, {})
      yanked = { buf = buf, name = name, mark = id, line = l, text = table.concat(e.regcontents, '\n') .. '\n' }
      return
    end
  end
end

--- いま貼るものが、日からコピーした行か
local function can_link()
  if not (yanked and api.nvim_buf_is_loaded(yanked.buf)) then return false end
  local r = fn.getreg(vim.v.register)
  if r == '' then r = fn.getreg('0') end -- クリップボードが使えない環境
  return vim.trim(r) == vim.trim(yanked.text)
end

function M._paste_link(above)
  local y = yanked
  local pos = api.nvim_buf_get_extmark_by_id(y.buf, ns_yank, y.mark, {})
  local lnum = pos[1] and pos[1] + 1
  if not lnum or api.nvim_buf_get_lines(y.buf, lnum - 1, lnum, false)[1] ~= y.line then
    return say(T('コピー元の行が変わっています。もう一度コピーしてください'))
  end
  local title = y.line
  local id, len = doc.item(y.line)
  if id then
    title = title:sub(len + 1)
  else
    id = doc.anchor(y.buf, lnum)
    render(y.buf)
    save(y.buf)
  end
  title = title:gsub('^%s*#+%s+', ''):gsub('^%s*[-*]%s+', ''):gsub('%[([^%]]*)%]%([^)]*%)', '%1'):gsub('[%[%]]', '')
  title = vim.trim(title)
  if fn.strchars(title) > 60 then title = fn.strcharpart(title, 0, 60) .. '…' end
  local row = api.nvim_win_get_cursor(0)[1]
  local at = above and row - 1 or row
  api.nvim_buf_set_lines(0, at, at, false, { ('- [%s](%s.md#%s)'):format(title, y.name, id) })
  api.nvim_win_set_cursor(0, { at + 1, 3 })
end

---------------------------------------------------------------------------
-- 探す
---------------------------------------------------------------------------
--- gs: 行で探して、そこへ飛ぶ
function M.search()
  save_all()
  if fn.isdirectory(M.dir) == 0 then return say(T('まだ何も書いてありません')) end
  local function choose(it, words)
      leave()
      single()
      open(it.name)
      plain(0)
      -- 開いた時に一番上の行が揃えられて、ずれることがある
      local lines, at = api.nvim_buf_get_lines(0, 0, -1, false), nil
      for i, l in ipairs(lines) do
        if l == it.raw and (not at or math.abs(i - it.lnum) < math.abs(at - it.lnum)) then at = i end
      end
      at = at or math.min(it.lnum, #lines)
      -- 当たった言葉の上へ
      local from = select(2, doc.item(lines[at])) or 0
      local hit = words[1] and lines[at]:lower():find(words[1], from + 1, true)
      local col = hit and hit - 1 or from
      -- 書くモードが終わる時に、カーソルが1字戻る分
      if col > 0 and fn.mode() == 'i' then col = col + #fn.matchstr(lines[at]:sub(col + 1), '^.') end
      api.nvim_win_set_cursor(0, { at, col })
      vim.cmd('normal! zz')
  end
  pick.open({
    title = T('検索'), enter = T('そこへ飛ぶ'), tab = T('目次'), items = pick.lines(M.dir), render = render, again = true, keep = 'gs', choose = choose,
    other = function()
      return { title = T('目次を検索'), enter = T('本文へ飛ぶ'), tab = T('本文'), items = pick.toc(M.dir), render = render, choose = choose }
    end,
  })
end

--- 日のファイルに、区切りの目印 id を付ける（もうあれば何もしない）
--- 日のファイルの、その行に飛び先の目印を付ける。返すのは目印の名前（r1 など）。行が無くなっていれば nil
local function anchor_line(name, lnum, raw)
  local buf = fn.bufadd(path(name))
  fn.bufload(buf)
  if not base[buf] then load(buf) end
  local at
  for i, l in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
    if l == raw and (not at or math.abs(i - lnum) < math.abs(at - lnum)) then at = i end
  end
  if not at then return end
  -- 飛び先は、選んだ行のある話（---）の一番上
  local id = doc.anchor(buf, doc.section_top(api.nvim_buf_get_lines(buf, 0, -1, false), at) or at)
  after_sync(buf)
  save(buf)
  return id
end

--- カーソルの下（空の行ならそこ）に、リンクの行を入れる
local function put_link(buf, link)
  local row = api.nvim_win_get_cursor(0)[1]
  local d = doc.parse(buf)
  local line = d.lines[row]
  local first = row
  if dates.kind(name_of(buf)) == 'day' then
    local id, _, ind = doc.item(line)
    if id then link = doc.prefix(id, ind) .. link
    elseif d.journal and row < d.journal then row = d.journal end
  else
    local _, top = doc.head(d.lines)
    row = math.max(row, top)
    local _, ind = doc.bullet(line)
    link = (ind or '') .. '- ' .. link
  end
  -- 空の行（空の箇条書き）にいたら、その行に入れる
  if row == first and not line:sub((doc.bullet(line) or 0) + 1):match('%S') then first = row - 1 else first = row end
  -- 上に文か区切りがあれば、空行を入れる。見出し・目印・箇条書きの後と、箇条書きのリンクには足さない
  local above = buf_lines(buf)[first] or ''
  local _, top = doc.head(d.lines)
  local gap = first > top and above:match('%S') and not above:match('^# ')
    and not above:match('^%s*[-*+] ') and not doc.is_mark(above) and not link:match('^%s*[-*+] ')
  api.nvim_buf_set_lines(buf, first, row, false, gap and { '', link } or { link })
  after_sync(buf)
  api.nvim_win_set_cursor(0, { first + (gap and 2 or 1), #link - #link:match('%[[^%[]*$') + 1 })
  save_soon(buf)
end

--- gr: ジャーナルの行（Tab で目次）を探して、カーソルの下にリンクを入れる
function M.link_block()
  local buf = api.nvim_get_current_buf()
  if not name_of(buf) then return say(T('almanote のファイルで使います')) end
  save_all()
  local items = fn.isdirectory(M.dir) == 1 and pick.journal(M.dir) or {}
  if #items == 0 then return say(T('ジャーナルにまだ何も書いてありません')) end
  local function choose(it)
      local id, label = it.block, it.title
      if it.slug then return put_link(buf, ('[%s](%s.md#%s)'):format(label, it.name, it.slug)) end
      if it.line then
        id = anchor_line(it.name, it.line, it.raw)
        if not id then return say(T('中身が変わりました。もう一度押してください')) end
        label = ('%s(%s)'):format(it.name, id:sub(2))
      end
      local link = ('[%s](%s.md#%s)'):format(label, it.name, id)
      put_link(buf, link)
  end
  pick.open({
    title = T('リンク'), enter = T('下に入れる'), tab = T('目次'), items = items, render = render, keep = 'gr', choose = choose,
    other = function()
      return { title = T('目次を引用'), enter = T('下に入れる'), tab = T('行'), items = pick.toc(M.dir), render = render, choose = choose }
    end,
  })
end

--- gn で作るファイルの一番上に書く、作った所へのリンク。日なら、入れたリンクの行へ
local function back_link(buf, link)
  local name = name_of(buf)
  if dates.kind(name) == 'day' then
    local lines, journal = buf_lines(buf), nil
    for i, l in ipairs(lines) do
      if l == doc.JOURNAL then journal = i
      elseif journal and l:find(link, 1, true) then
        local col = api.nvim_win_get_cursor(0)[2]
        local id = doc.anchor(buf, doc.section_top(lines, i) or i)
        after_sync(buf)
        local row = api.nvim_win_get_cursor(0)[1]
        api.nvim_win_set_cursor(0, { row, col })
        return ('[%s(%s)](%s.md#%s)'):format(name, id:sub(2), name, id)
      end
    end
    return ('[%s](%s.md)'):format(name, name)
  end
  local label = dates.kind(name) == 'note' and doc.note_title(name, buf_lines(buf)) or dates.label(name)
  return ('[%s](%s.md)'):format(label, name)
end

--- gn: 名前を聞かずにファイルを作って、カーソルの下にリンクを入れる
function M.new_note()
  local buf = api.nvim_get_current_buf()
  if not name_of(buf) then return say(T('almanote のファイルで使います')) end
  local stem = os.date('%Y%m%d%H%M%S')
  local name, n = stem, 1
  while vim.uv.fs_stat(path(name)) do
    n = n + 1
    name = stem .. '-' .. n
  end
  local link = ('[%s](%s.md)'):format(name, name)
  put_link(buf, link)
  tree.write(path(name), '# ' .. name .. '\n\n' .. back_link(buf, link) .. '\n\n')
  save(buf)
end

--- 名前を聞く。やめたら nil
local function ask(prompt, now)
  local ok, got = pcall(fn.input, { prompt = prompt, default = doc.untitled(now) and '' or now, cancelreturn = '' })
  if M.config.ime then M._ime_off() end
  local new = ok and doc.title((got:gsub('[\r\n%z]+', ' '))) or ''
  if new ~= '' then return new end
end

--- gn で作ったファイル file の名前を変える。「# 名前」と、前の名前のままのリンク。ファイル名は変えない
local function retitle(file, new)
  save_all()
  local lines = tree.raw(path(file))
  if not lines then return say(T('%s がありません'):format(file .. '.md')) end
  local old = doc.note_title(file, lines)
  if new == old then return end
  for f in vim.fs.dir(M.dir) do
    local n = f:match('^(.*)%.md$')
    local got = n and dates.kind(n) and tree.raw(M.dir .. '/' .. f)
    if got then
      local out = doc.retitled(got, file, old, new, n == file)
      if not vim.deep_equal(got, out) then tree.write(M.dir .. '/' .. f, table.concat(out, '\n') .. '\n') end
    end
  end
  for _, b in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(b) and name_of(b) then sync(b) end
  end
end

--- 引用の元（file の見出し slug か、番号 id の目次の行）の名前を new にする
local function rename_source(file, anchor, label, new)
  local b = fn.bufadd(path(file))
  fn.bufload(b)
  if not base[b] then load(b) end
  local lines = buf_lines(b)
  local id = tonumber(anchor)
  local row, text
  if id then
    for _, it in ipairs(doc.parse_lines(lines).items) do
      local _, len = doc.item(lines[it.lnum])
      if it.id == id and (not row or doc.title(lines[it.lnum]:sub(len + 1)) == label) then row, text = it.lnum, lines[it.lnum]:sub(1, len) .. new end
    end
  else
    for _, a in ipairs(doc.anchors(lines)) do
      if a.slug == anchor then row, text = a.row, lines[a.row]:match('^#+') .. ' ' .. new end
    end
  end
  if not row then return end
  api.nvim_buf_set_lines(b, row - 1, row, false, { text })
  api.nvim_buf_call(b, function()
    if doc.headed(buf_lines(b)) then
      local now = buf_lines(b)
      local toc = doc.heading_toc(now)
      if not vim.deep_equal(toc, now) then put(b, toc) end
      heads[b] = titles(toc)
    end
    save(b)
  end)
  return true
end

---------------------------------------------------------------------------
-- リンク
---------------------------------------------------------------------------
--- gy: そこの表示名だけを直す。gY（source）: 元の名前も直す。目次の行は、どちらも見出しを直す。
--- gn で作ったファイルの「# 名前」の上では、そのファイルの名前
function M.rename(source)
  local buf = api.nvim_get_current_buf()
  local name = name_of(buf)
  -- gn で作ったファイルの、リンクでも目次の行でもない所では、そのファイルの名前
  if name and dates.kind(name) == 'note' then
    local col, line = api.nvim_win_get_cursor(0)[2], api.nvim_get_current_line()
    local on = doc.item(line) ~= nil
    for s, _, _, e in line:gmatch(LINK) do on = on or (col >= s - 1 and col < e - 1) end
    if not on then
      local new = ask(T('名前: '), doc.note_title(name, buf_lines(buf)))
      if new then retitle(name, new) end
      return
    end
  end
  local function find()
    local row, col = unpack(api.nvim_win_get_cursor(0))
    local line = api.nvim_get_current_line()
    local id, len = doc.item(line)
    local all, hit = {}, nil
    for s, _, _, e in line:gmatch('()%[([^%]]*)%]%(([^)]*)%)()') do
      if not (id and s <= len) and line:sub(s - 1, s - 1) ~= '!' then
        all[#all + 1] = { s = s, e = e }
        if col >= s - 1 and col < e - 1 then hit = all[#all] end
      end
    end
    hit = hit or (not id and #all == 1 and all[1]) or nil
    if hit then
      local text, to = line:sub(hit.s, hit.e - 1):match('^%[([^%]]*)%](%b())$')
      return { row = row, line = line, name = text, to = to:sub(2, -2), make = function(n) return line:sub(1, hit.s - 1) .. '[' .. n .. ']' .. to .. line:sub(hit.e) end }
    elseif id and line:sub(len + 1):match('%S') then
      return { row = row, line = line, name = line:sub(len + 1), make = function(n) return line:sub(1, len) .. n end }
    end
  end
  local at = find()
  if not at then return say(T('リンクの上で使います')) end
  local label = ask(source and T('名前（元も変える）: ') or T('表示名: '), at.name)
  if not label then return end
  if api.nvim_buf_get_lines(buf, at.row - 1, at.row, false)[1] ~= at.line then return say(T('中身が変わりました。もう一度押してください')) end
  -- 目次の行で直す時は、見出しの方を直す（目次は写し直される）
  if at.line:match('^%s*%- %[.*%]%(#[^)]*%)%s*$') and doc.headed(buf_lines(buf)) then
    local to = doc.with_url(buf_lines(buf), at.row):match('%(#([^)]*)%)%s*$')
    for _, a in ipairs(doc.anchors(buf_lines(buf))) do
      if a.slug == to then
        local l = api.nvim_buf_get_lines(buf, a.row - 1, a.row, false)[1]
        api.nvim_buf_set_lines(buf, a.row - 1, a.row, false, { l:match('^#+') .. ' ' .. label })
        tidy(buf)
        after_sync(buf)
        return save_soon(buf)
      end
    end
  end
  api.nvim_buf_set_lines(buf, at.row - 1, at.row, false, { at.make(label) })
  after_sync(buf)
  save(buf)
  if not source or not at.to then return end
  local file, anchor = at.to:match('^([^#:]*)%.md#(.+)$')
  file = file or at.to:match('^([^#:]*)%.md$')
  if not file then return end
  if dates.kind(file) == 'note' and not anchor then return retitle(file, label) end
  if anchor and anchor:sub(1, 1) ~= 'r' and fn.filereadable(path(file)) == 1 then rename_source(file, anchor, at.name, label) end
end

--- このファイルのリンク { lnum, col（カーソルを置く所）, to, s, e }
local function links()
  local out = {}
  local lines = api.nvim_buf_get_lines(0, 0, -1, false)
  for i, l in ipairs(lines) do
    if in_toc() and l == doc.JOURNAL then break end
    local id, len = doc.item(l)
    for s, _, to, e in l:gmatch(LINK) do
      if id and s <= len then
        out[#out + 1] = { lnum = i, col = math.min(len, #l - 1), to = to, s = 0, e = #l + 1 }
      else
        out[#out + 1] = { lnum = i, col = s, to = to, s = s - 1, e = e - 1 }
      end
    end
  end
  return out
end

function M._link(dir)
  if valid() and S.kind == 'toc' and api.nvim_get_current_win() == S.left then return M._step(dir) end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local all = links()
  if #all == 0 then return end
  local hit
  if dir > 0 then
    for _, l in ipairs(all) do
      if l.lnum > row or (l.lnum == row and l.col > col) then hit = l break end
    end
  else
    for i = #all, 1, -1 do
      local l = all[i]
      if l.lnum < row or (l.lnum == row and l.col < col) then hit = l break end
    end
    -- 目次の行では、行の途中にいても一つ前の行へ
    if hit and hit.lnum == row and hit.s == 0 then
      for i = #all, 1, -1 do if all[i].lnum < row then hit = all[i] break end end
    end
  end
  if not hit then return end -- 端では止まる（反対の端へ回らない）
  vim.cmd("normal! m'")
  api.nvim_win_set_cursor(0, { hit.lnum, hit.col })
end

--- Enter: リンクを開く
function M._follow()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local hit
  for _, l in ipairs(links()) do
    -- リンクの上にいなくても、その行にリンクがあれば開く
    if l.lnum == row and (not hit or (col >= l.s and col < l.e)) then hit = l end
  end
  if not hit then
    -- 一番上の行（YAML・名前）では、親へのリンクを開く
    local _, top = doc.head(api.nvim_buf_get_lines(0, 0, -1, false))
    for _, l in ipairs(links()) do
      if row <= top and l.lnum == top then hit = l end
    end
  end
  if not hit then
    -- 左で本文を見ていたら、目次に戻る。そこから来たのでなければ、右へ戻る
    local d = doc.parse(0)
    if valid() and S.kind == 'up' and api.nvim_get_current_win() == S.left and d.journal and row >= d.journal and S.back then
      api.nvim_win_set_cursor(0, { math.min(S.back, #d.lines), 0 })
      S.back = nil
    elseif valid() and api.nvim_get_current_win() == S.left then
      api.nvim_set_current_win(S.right)
    else
      vim.cmd('normal! +')
    end
    return
  end
  if hit.to == '#' then hit.to = doc.with_url(buf_lines(0), row):match('%((#[^)]*)%)$') or '#' end
  vim.cmd("normal! m'")
  if not hit.to:match('^%a+://') and (hit.to:match('%.md$') or hit.to:match('%.md#')) or hit.to:match('#r?%d+$') then leave() end
  if valid() and S.kind == 'up' and api.nvim_get_current_win() == S.right and hit.to == (S.child or '') .. '.md' then
    return api.nvim_set_current_win(S.left) -- もう左に出ている
  end
  local file, id = hit.to:match('^(.-)#(r?%d+)$')
  local label = api.nvim_get_current_line():sub(math.max(hit.s or 1, 1), (hit.e or 1) - 1):match('%[([^%]]*)%]')
  local from = file == '' and row or nil
  local f, anchor = hit.to:match('^([^#:]*)#(.+)$')
  if anchor and not id and (f == '' or f:match('%.md$')) then -- 見出しへのリンク（「##」の日の目次）
    if f ~= '' then
      local n = f:match('^(.*)%.md$')
      if fn.filereadable(path(n)) == 0 then return say(T('%s がありません'):format(f)) end
      save(0)
      open(n)
      plain(0)
    end
    for _, a in ipairs(doc.anchors(api.nvim_buf_get_lines(0, 0, -1, false))) do
      if a.slug == anchor then
        api.nvim_win_set_cursor(0, { a.row, 0 })
        return vim.cmd('normal! zt')
      end
    end
    return say(T('本文のその場所が見つかりません'))
  end
  if id then
    if valid() and api.nvim_get_current_win() == S.right then api.nvim_set_current_win(S.left) end
    if file ~= '' then
      local n = file:match('^(.*)%.md$')
      if not n or fn.filereadable(path(n)) == 0 then return say(T('%s がありません'):format(file)) end
      save(0)
      open(n)
      plain(0)
      if valid() then S.child = n end
    end
    local lines = api.nvim_buf_get_lines(0, 0, -1, false)
    -- 目次の番号は、その話の一番上へ
    local at = tonumber(id) and doc.toc_place(lines, tonumber(id), label, from) or doc.target(lines, id)
    if not at then return say(T('本文のその場所が見つかりません')) end
    if valid() then S.back = file == '' and row or nil end
    api.nvim_win_set_cursor(0, { at, 0 })
    vim.cmd('normal! zt')
  elseif hit.to:match('^%a+://') then
    vim.ui.open(hit.to)
  elseif not hit.to:match('%.md$') then
    local p = M.dir .. '/' .. hit.to
    if fn.filereadable(p) == 0 then return say(T('%s がありません'):format(hit.to)) end
    vim.ui.open(p)
  else
    save(0)
    local n = hit.to:match('^(.*)%.md$')
    if n and dates.kind(n) then
      local from = name_of(0)
      if valid() then
        if S.kind == 'up' and n == name_of(S.buf) then return api.nvim_set_current_win(S.right) end -- もう右に出ている
        if S.kind == 'toc' or api.nvim_get_current_win() == S.right then close_screen(api.nvim_get_current_win()) end
      end
      goto_section(open(n), from)
    else edit(vim.fs.normalize(M.dir .. '/' .. hit.to)) end
    if not valid() then plain(0) end
  end
end

--- gM: いつものアプリで開く。カーソルの行に画像・ファイル・リンクがあればそれを、無ければ今の md を
function M.open_media()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local hit
  for _, l in ipairs(links()) do
    if l.lnum == row and not l.to:match('^#') and (not hit or (col >= l.s and col < l.e)) then hit = l end
  end
  save_all() -- 外のアプリで、今の中身が見えるように
  local to = hit and hit.to or name_of(0) .. '.md'
  if not to:match('^%a+://') then
    to = to:gsub('#r?%d+$', '')
    if fn.filereadable(M.dir .. '/' .. to) == 0 then return say(T('%s がまだありません'):format(to)) end
    to = M.dir .. '/' .. to
  end
  local _, err = vim.ui.open(to)
  if err then say(err) end
end

--- 全部の窓を描き直す
local function repaint()
  for _, w in ipairs(api.nvim_list_wins()) do
    local b = api.nvim_win_get_buf(w)
    if name_of(b) then render(b) end
  end
end

--- 一番下の行
local function bar()
  local k = M.config.keys
  local function one(key, text) return (vim.trim(key .. ' ' .. T(text)):gsub('%%', '%%%%')) end
  vim.o.statusline = ' %{expand("%:t:r")}%{%v:lua.require\'almanote\'.hint()%}%<%=' .. table.concat({
    one(k.today, '今日'), one(k.write, '書く '), one(k.up, '上'), one(k.prev .. '/' .. k.next, '前後'), one(k.top, 'index'),
    one(k.search, '検索'), one(k.block, 'リンク'), one(k.settings, '設定'),
  }, '  ') .. ' '
end
M.bar = bar

--- 設定を、今の画面に効かせる
local function apply(key)
  if key == 'lang' then lang.set(M.config.lang) bar() tell()
  elseif key == 'colors' then set_colors() bar()
  elseif key == 'web' or key == 'ai' then M.web()
  elseif key == 'left' then set_width()
  elseif key == 'image_width' then media.width = M.config.image_width
  elseif key == 'thumb' then media.thumb = M.config.thumb end
  repaint()
  if valid() and S.kind == 'toc' and S.id then show_chunk(S.id) end
end

--- 「AI とつなぐ」を開き、終わったら元の画面へ戻る
function M.connect()
  if require('almanote.tutorial').running() then return say(T('練習を終えてから変えてください')) end
  M.finish()
  save_all()
  local back = api.nvim_get_current_buf()
  require('almanote.connect').open(M.config, function()
    if api.nvim_buf_is_valid(back) and name_of(back) then
      api.nvim_win_set_buf(0, back)
      plain(0)
      render(back)
    else
      M.today()
    end
  end)
end

--- 設定に合わせて、外の AI からの入口を開く・閉じる
function M.web()
  local link = require('almanote.link')
  if not M.config.web or M.config.ai == false then return link.stop() end
  link.on('app', function(ev)
    if ev.event == 'closed' and not require('almanote.connect').running() then
      say(T('AI との接続が切れました。g T の「AI とつなぐ」から、つなぎ直せます。'))
    end
  end)
  if require('almanote.tunnel').have(M.config) then link.start() end
end

--- gt: よく切り替えるもの
function M.quick() require('almanote.panel').quick({ conf = M.config, dir = M.dir, changed = apply }) end

--- gT: 設定の画面
function M.settings()
  save_all()
  require('almanote.panel').open({
    conf = M.config, dir = M.dir, changed = apply, ime = M._ime_off,
    tutorial = function() require('almanote.tutorial').start() end,
    connect = M.connect,
    usb = function() require('almanote.usb').open(M.dir, save_all) end,
    vault = function()
      if require('almanote.tutorial').running() then return say(T('練習を終えてから変えてください')) end
      if M.fixed_dir then return say(T('vault は設定（config.lua の dir か ALMANOTE_DIR）で決めてあります。そちらを変えてください')) end
      if valid() then close_screen() end
      S = nil
      local back = api.nvim_get_current_buf()
      local to = require('almanote.vault').choose({ now = M.dir })
      if api.nvim_buf_is_valid(back) then api.nvim_win_set_buf(0, back) plain(0) render(back) end
      if to and to ~= M.dir then say(T('vault を変えました。almanote を開き直すと、そこに書くようになります')) end
    end,
  })
end

---------------------------------------------------------------------------
-- カーソル
---------------------------------------------------------------------------

--- 一番下で書いている時、その行が画面の下に張り付かないように、少し持ち上げる
local function lift()
  if fn.mode() ~= 'i' or fn.line('w$') < fn.line('$') then return end
  local target = math.max(1, math.ceil(api.nvim_win_get_height(0) * M.config.write_at))
  local pos = api.nvim_win_get_cursor(0)
  for _ = 1, 200 do
    local at = fn.winline()
    if at <= target or fn.line('w0') >= fn.line('.') then break end
    vim.cmd('normal! \5')
    if fn.winline() >= at then break end
  end
  -- normal! を通ると、行末にいたカーソルが1文字左へずれる
  if not vim.deep_equal(pos, api.nvim_win_get_cursor(0)) then api.nvim_win_set_cursor(0, pos) end
end

local function moved(buf)
  if busy then return end
  local win = api.nvim_get_current_win()
  local row, col = unpack(api.nvim_win_get_cursor(win))
  local line = api.nvim_get_current_line()
  if doc.is_mark(line) then
    -- 隠れている目印の行には止まらない
    local up = row < (last_row[win] or 0) and row > 1
    local d, n = up and -1 or 1, api.nvim_buf_line_count(buf)
    if d > 0 and row == n then d = -1 end
    while row + d >= 1 and row + d <= n and doc.is_mark(fn.getline(row)) do row = row + d end
    api.nvim_win_set_cursor(win, { row, col })
  elseif in_toc() then
    local d = doc.parse(buf)
    if d.journal and row >= d.journal then
      local it = d.items[#d.items]
      row = it and it.lnum or d.toc
      api.nvim_win_set_cursor(win, { row, col })
      line = d.lines[row]
    end
    local id, len = doc.item(line)
    if id then
      if col < len then pcall(api.nvim_win_set_cursor, win, { row, len }) end
      if id ~= S.id and row ~= last_row[win] then show_chunk(id) end
    end
  end
  if valid() and S.kind == 'toc' and win == S.left then
    -- 左で読み進めたら、右の目次もそのブロックへ
    local id
    row = api.nvim_win_get_cursor(win)[1]
    for _, m in ipairs(doc.parse(buf).marks) do if m.lnum <= row then id = m.id end end
    if id then look(id, nil, nil, row) end
  end
  if valid() and S.kind == 'up' and win == S.right then
    local n = section_at(buf, row)
    if n then show_child(n) end
  end
  last_row[win] = row
  lift()
end

---------------------------------------------------------------------------
-- 用意
---------------------------------------------------------------------------
local function attach(buf)
  if vim.b[buf].almanote or not name_of(buf) then return end
  vim.b[buf].almanote = true
  local day = dates.kind(name_of(buf)) == 'day'
  local function map(mode, lhs, rhs, opts)
    vim.keymap.set(mode, lhs, rhs, vim.tbl_extend('force', { buffer = buf, silent = true }, opts or {}))
  end
  local function act(name, arg) return ("<Cmd>lua require'almanote'.%s(%s)<CR>"):format(name, arg or '') end
  local function expr(mode, lhs, f) map(mode, lhs, function() return f() or lhs end, { expr = true }) end

  map('n', M.config.keys.write, function() M.write() end, { desc = 'almanote: 書く画面' })
  map({ 'n', 'i' }, M.config.keys.finish, M.finish, { desc = 'almanote: 書く画面を終える' })
  map('n', M.config.keys.up, M.up, { desc = 'almanote: 上へ' })
  map('n', M.config.keys.prev, function() M.sibling(-1) end, { desc = 'almanote: 前へ' })
  map('n', M.config.keys.next, function() M.sibling(1) end, { desc = 'almanote: 次へ' })
  map({ 'n', 'x' }, '{', function() M._para(-1) end, { desc = 'almanote: まだ目次に入れていない前の話へ' })
  map({ 'n', 'x' }, '}', function() M._para(1) end, { desc = 'almanote: まだ目次に入れていない次の話へ' })
  local function writing() return valid() and api.nvim_get_current_win() == S.right end
  map('n', '<Tab>', function() if writing() then M._step(1) else M._link(1) end end, { desc = 'almanote: 次のリンク' })
  map('n', '<S-Tab>', function() if writing() then M._step(-1) else M._link(-1) end end, { desc = 'almanote: 前のリンク' })
  map({ 'n', 'i' }, '<C-v>', M._paste, { desc = 'almanote: 画像・ファイル・文字を貼る' })
  map('n', M.config.keys.new, M.new_note, { nowait = true, desc = 'almanote: 名前をつけたファイルを作ってリンク' })
  map('n', M.config.keys.block, M.link_block, { nowait = true, desc = 'almanote: ブロック・目次へのリンク' })
  map('n', M.config.keys.rename, function() M.rename() end, { desc = 'almanote: 表示名を直す' })
  map('n', M.config.keys.rename_all, function() M.rename(true) end, { desc = 'almanote: 元の名前も直す' })
  map({ 'n', 'i' }, M.config.keys.bottom, M._bottom, { desc = 'almanote: 一番下で書く・区切り' })
  map('n', M.config.keys.media, M.open_media, { desc = 'almanote: いつものアプリで開く' })
  map('n', M.config.keys.quick, M.quick, { desc = 'almanote: よく切り替えるもの' })
  for k, to in pairs({ Up = 'up', Down = 'down', Left = 'prev', Right = 'next' }) do
    expr({ 'n', 'i' }, '<C-' .. k .. '>', function() return M.config.arrows and act('_go', "'" .. to .. "'") end)
  end
  map('n', '<BS>', M.back, { desc = 'almanote: 元の場所に戻る' })
  map('n', '<CR>', M._follow, { desc = 'almanote: リンクを開く' })
  vim.bo[buf].formatlistpat = [[^\s*-\s]]
  -- 続き（字下げ）。日では目次の行だけ
  local function bullet()
    local line = api.nvim_get_current_line()
    if not day or doc.item(line) then return doc.bullet(line) end
  end
  for _, k in ipairs({ '<Space>', '　' }) do
    expr('i', k, function()
      local len = bullet()
      return len and api.nvim_win_get_cursor(0)[2] <= len and act('_indent', '1')
    end)
  end
  for _, m in ipairs({ 'n', 'i' }) do
    expr(m, '<C-u>', function() return api.nvim_get_current_line():match('^##+[ \t]+[^ \t]') and act('_cut_head') end)
    expr(m, M.config.keys.size, function() return valid() and act('_size') end)
  end
  map('n', 'gb', M._copy_block, { nowait = true, desc = 'almanote: ブロックをコピー' })
  map({ 'n', 'x' }, 'gc', M._box, { nowait = true, desc = 'almanote: チェックボックスにする・戻す' })
  expr('n', '<Space>', function() return api.nvim_get_current_line():match('^%s*%- %[[ xX]%]') and act('_check') end)
  expr('n', '>>', function() return bullet() and act('_indent', '1') end)
  expr('n', '<lt><lt>', function() return bullet() and act('_indent', '-1') end)
  local note = dates.kind(name_of(buf)) == 'note'
  if day or note then
    map('n', M.config.keys.entry, function() M.entry() end, { desc = 'almanote: 目次に入れる' })
    map('n', M.config.keys.entry_auto, function() M.entry(true) end, { desc = 'almanote: 初めの40文字を目次に入れる' })
    remember(buf)
    -- nowait: [ で始まる Vim の2文字のキー（[[ など）を待たずに、すぐ動く
    map({ 'n', 'x' }, M.config.keys.topic_prev, function() M._topic(-1) end, { nowait = true, desc = 'almanote: 前の区切りへ' })
    map({ 'n', 'x' }, M.config.keys.topic_next, function() M._topic(1) end, { nowait = true, desc = 'almanote: 次の区切りへ' })
    map({ 'n', 'i' }, M.config.keys.rule, M._rule, { desc = 'almanote: 区切り' })
  end
  if day then
    expr('i', '<Tab>', function() return in_toc() and act('_step', '1') end)
    expr('i', '<S-Tab>', function() return in_toc() and act('_step', '-1') end)
    expr('i', '<CR>', function()
      if in_toc() then return act('_enter') end
      local line = api.nvim_get_current_line()
      return line:match('^##') and api.nvim_win_get_cursor(0)[2] >= #line and act('_after_head')
    end)
    expr('i', '<BS>', function()
      local row, col = unpack(api.nvim_win_get_cursor(0))
      if in_toc() then
        local _, len = doc.item(api.nvim_get_current_line())
        if len and col <= len then return act('_bs') end
      elseif col == 0 and row > 1 and doc.is_mark(fn.getline(row - 1)) then
        return act('_bs_mark')
      elseif col == 0 and row > 1 and fn.getline(row - 1) == doc.JOURNAL then
        return '' -- 見出しとはつなげない
      end
    end)
    expr('n', 'o', function() return in_toc() and act('_open') end)
    expr('n', 'O', function() return in_toc() and act('_open', 'true') end)
    for _, k in ipairs({ 'cc', 'S' }) do
      expr('n', k, function() return in_toc() and doc.item(api.nvim_get_current_line()) and act('_change') end)
    end
  else
    -- 週・月では、箇条書きの続きを Enter で
    vim.bo[buf].comments = 'b:-'
    vim.bo[buf].formatoptions = 'roqj'
    expr('i', '<BS>', function()
      if note then
        local row, col = unpack(api.nvim_win_get_cursor(0))
        if col == 0 and row > 1 and doc.is_mark(fn.getline(row - 1)) then return act('_bs_mark') end
        if col == 0 and row > 1 and fn.getline(row - 1) == doc.BODY then return '' end
      end
      local len, ind = bullet()
      if not len or api.nvim_win_get_cursor(0)[2] > len then return end
      local row = api.nvim_win_get_cursor(0)[1]
      if ind ~= '' or (row > 1 and doc.bullet(fn.getline(row - 1))) then return act('_bs') end
    end)
    expr('n', 'p', function() return can_link() and act('_paste_link') end)
    expr('n', 'P', function() return can_link() and act('_paste_link', 'true') end)
    expr('i', '<Tab>', function() return writing() and act('_step', '1') end)
    expr('i', '<S-Tab>', function() return writing() and act('_step', '-1') end)
    expr('n', 'o', function() return api.nvim_get_current_line():match('^# ') and 'o- ' end)
  end

  local g = api.nvim_create_augroup('almanote.buf' .. buf, { clear = true })
  local function au(ev, cb) api.nvim_create_autocmd(ev, { group = g, buffer = buf, callback = cb }) end
  api.nvim_create_autocmd('BufWriteCmd', { group = g, buffer = buf, callback = function(a)
    local p = vim.fn.fnamemodify(a.match, ':p')
    -- 見張りが気づく前に外（GUI・AI・同期）で書かれた分を、上書きして消さない
    if vim.fs.normalize(p) == vim.fs.normalize(api.nvim_buf_get_name(buf)) then sync(buf) end
    write_file(buf, p)
    watch()
  end })
  au({ 'TextChanged', 'TextChangedI', 'TextChangedP' }, function()
    if day or note then
      tidy(buf)
      track(buf)
    end
    render(buf)
    if valid() and S.kind == 'toc' and S.buf == buf then fold_journal() labels() end
    save_soon(buf)
  end)
  au({ 'CursorMoved', 'CursorMovedI' }, function() moved(buf) end)
  au({ 'CursorMovedI', 'InsertEnter' }, function() if day then vim.schedule(function() if api.nvim_buf_is_loaded(buf) then show_url(buf) end end) end end)
  au('InsertEnter', function() vim.schedule(function() if api.nvim_get_current_buf() == buf then moved(buf) end end) end)
  if day or note then au('InsertLeave', function() if not busy then vim.schedule(function() if api.nvim_buf_is_loaded(buf) and fn.mode() == 'n' then tidy(buf) render(buf) if valid() and S.kind == 'toc' and S.buf == buf then fold_journal() labels() end save_soon(buf) end end) end end) end
  au({ 'InsertLeave', 'BufLeave' }, function() if not busy then save(buf) end end)
  au('BufWinEnter', function() if not valid() then plain(0) render(buf) end end)
  render(buf)
  plain(0)
end

M._attach = attach

local function ime_off()
  if vim.env.ALMANOTE_NO_IME then return end
  if fn.has('win32') == 1 then return pcall(require('almanote.windows').ime_off) end
  for _, c in ipairs({ { 'fcitx5-remote', '-c' }, { 'fcitx-remote', '-c' }, { 'ibus', 'engine', 'xkb:us::eng' }, { 'macism', 'com.apple.keylayout.ABC' }, { 'im-select', 'com.apple.keylayout.ABC' } }) do
    if fn.executable(c[1]) == 1 then return pcall(vim.system, c, {}, function() end) end
  end
end

M._ime_off = ime_off

--- 今の書く画面。無ければ空
function M._state() return valid() and { kind = S.kind, buf = S.buf } or {} end

--- 別の置き場に切り替える（練習の始めと終わり）
function M._switch(dir)
  save_all()
  timer:stop()
  if watcher then
    watcher:close()
    watch_timer:close()
    watcher = nil
  end
  linked = {}
  M._forget()
  M.set_dir(dir)
end

--- vault（置き場所）を決める
function M.set_dir(dir) M.dir = require('almanote.vault').full(dir) end

function M.setup(opts)
  if fn.has('nvim-0.11') == 0 then return vim.notify('almanote: ' .. T('Neovim 0.11 以上が必要です'), vim.log.levels.ERROR) end
  M.config = vim.tbl_deep_extend('force', M.config, opts or {})
  M.set_dir(M.config.dir)
  lang.set(M.config.lang)
  set_colors()
  require('almanote.font').setup(tonumber(M.config.font) or 0)
  media.width = M.config.image_width
  media.thumb = math.max(1, tonumber(M.config.thumb) or 12)
  media.setup(function()
    for _, w in ipairs(api.nvim_list_wins()) do
      local b = api.nvim_win_get_buf(w)
      if name_of(b) then render(b) end
    end
    if valid() and S.kind == 'toc' and S.id then show_chunk(S.id) end
  end)
  hook_paste()
  pick.on_leave = function() if M.config.ime then ime_off() end end

  local g = api.nvim_create_augroup('almanote', { clear = true })
  local function au(ev, cb) api.nvim_create_autocmd(ev, { group = g, callback = cb }) end
  if vim.v.vim_did_enter == 1 then require('almanote.phone').start() else au('VimEnter', function() require('almanote.phone').start() end) end
  au({ 'BufReadPost', 'BufNewFile' }, function(a)
    if a.event == 'BufReadPost' and name_of(a.buf) then load(a.buf) end
    attach(a.buf)
  end)
  au('BufWipeout', function(a) times[a.buf], gone[a.buf], base[a.buf], shapes[a.buf], blank[a.buf] = nil, nil, nil, nil, nil
    named[a.buf], heads[a.buf] = nil, nil end)
  au('BufReadPost', function(a)
    if not name_of(a.buf) then return end
    watch()
    render(a.buf)
  end)
  au('BufNewFile', function(a) if name_of(a.buf) then base[a.buf] = {} end end)
  -- 外で変わった時の Neovim の確認は出さず、こちらで合わせる
  au('FileChangedShell', function(a)
    vim.v.fcs_choice = name_of(a.buf) and '' or 'ask'
    if name_of(a.buf) then vim.schedule(function() sync(a.buf) end) end
  end)
  au('ColorScheme', set_colors)
  api.nvim_create_autocmd('OptionSet', { group = g, pattern = 'background', callback = set_colors })
  au('TextYankPost', function(a) on_yank(a.buf) end)
  au({ 'WinScrolled', 'WinResized', 'CursorMoved', 'CursorMovedI', 'TextChanged', 'TextChangedI', 'WinClosed' }, tell_soon)
  au('VimResized', set_width)
  au('FocusLost', save_all)
  au('FocusGained', function() vim.cmd('silent! checktime') end)
  au('ExitPre', function()
    if valid() then
      for _, w in ipairs({ S.left, S.right }) do doc.clean(api.nvim_win_get_buf(w)) end
      if S.kind == 'toc' then put(S.buf, doc.seal(buf_lines(S.buf), S.had)) untile(S) S.fresh = {} end
    end
    save_all()
  end)
  au('WinClosed', function(a)
    if busy or not S then return end
    local w = tonumber(a.match)
    if w ~= S.left and w ~= S.right then return end
    local keep = w == S.left and S.right or S.left
    vim.schedule(function() if S then close_screen(keep) end end)
  end)
  au('InsertLeave', function(a) if M.config.ime and name_of(a.buf) then ime_off() end end)

  vim.keymap.set('n', M.config.keys.today, M.today, { desc = 'almanote: 今日' })
  vim.keymap.set('n', M.config.keys.top, function() M.top(false) end, { desc = 'almanote: 暦の一覧' })
  vim.keymap.set('n', M.config.keys.top_side, function() M.top(true) end, { desc = 'almanote: 暦の一覧を左に' })
  vim.keymap.set('n', M.config.keys.settings, M.settings, { desc = 'almanote: 設定' })
  vim.keymap.set('n', M.config.keys.search, M.search, { desc = 'almanote: 検索' })
  api.nvim_create_user_command('Almanote', M.today, {})
end

return M
