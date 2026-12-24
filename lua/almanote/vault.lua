-- vault（書いたものを置くフォルダ）。初めて起動した時に決めて、~/.config/almanote/vault に覚えておく
local dates = require('almanote.dates')
local T = require('almanote.lang').t
local M = {}
local uv, fn = vim.uv, vim.fn

M.DEFAULT = '~/almanote'
M.OLD = { '~/koyomi-note', '~/almalog' } -- 前の名前の時の置き場所

local function full(p)
  local s = vim.fs.normalize(fn.fnamemodify(fn.expand(vim.trim(p):gsub('^(["\'])(.*)%1$', '%2')), ':p'))
  return #s > 1 and (s:gsub('/$', '')) or s
end
M.full = full

local function file() return fn.stdpath('config') .. '/vault' end
local function is_dir(p) return fn.isdirectory(p) == 1 end
local function short(p) return fn.fnamemodify(p, ':~') end

--- フォルダの中の、日付の名前（と index）の md
local function notes(dir)
  local out = {}
  if not is_dir(dir) then return out end
  for f in vim.fs.dir(dir) do
    local n = f:match('^(.*)%.md$')
    if n and dates.kind(n) then out[#out + 1] = n end
  end
  return out
end

--- 前の名前の時のジャーナルがあれば、そのフォルダ
function M.legacy()
  for _, o in ipairs(M.OLD) do
    local p = full(o)
    if #notes(p) > 0 then return p end
  end
end

--- 決めてある vault。無ければ nil。決めてあるのにフォルダが無ければ nil とその場所
function M.find(conf)
  if vim.env.ALMANOTE_DIR then return full(vim.env.ALMANOTE_DIR) end
  if type(conf.dir) == 'string' then return full(conf.dir) end
  local ok, l = pcall(fn.readfile, file())
  local p = ok and l[1] and l[1]:match('%S') and l[1]
  if not p then return end
  if is_dir(p) then return p end
  return nil, p
end

--- 前の名前のままの vault で、まだ「今のまま使う」と決めていないか
function M.renamed(dir)
  local ok, l = pcall(fn.readfile, file())
  return ok and l[1] == dir and l[2] ~= 'keep' and dir == full(M.OLD[1]) and #notes(dir) > 0
end

function M.save(dir)
  fn.mkdir(dir, 'p')
  fn.mkdir(fn.stdpath('config'), 'p')
  require('almanote.tree').write(file(), dir .. '\nkeep\n')
end

--- フォルダごと写す。更新した日時も同じにする
local function copy(from, to)
  local st, why = uv.fs_lstat(from)
  if not st then return nil, why end
  if st.type == 'link' then
    local at = uv.fs_readlink(from)
    return uv.fs_symlink(at, to, { dir = is_dir(from) })
  elseif st.type == 'directory' then
    local ok, err = uv.fs_mkdir(to, 448)
    if not ok then return nil, err end
    for f in vim.fs.dir(from) do
      ok, err = copy(from .. '/' .. f, to .. '/' .. f)
      if not ok then return nil, err end
    end
    uv.fs_chmod(to, st.mode % 4096)
  elseif st.type == 'file' then
    local ok, err = uv.fs_copyfile(from, to, { excl = true })
    if not ok then return nil, err end
  else
    return nil, short(from)
  end
  uv.fs_utime(to, st.atime.sec, st.mtime.sec)
  return true
end

local function bytes(p)
  local f = io.open(p, 'rb')
  if not f then return end
  local s = f:read('*a')
  f:close()
  return s
end

--- 写したものが、元と同じか
local function same(a, b)
  local x, y = uv.fs_lstat(a), uv.fs_lstat(b)
  if not x or not y or x.type ~= y.type then return nil, short(a) end
  if x.type == 'link' then return uv.fs_readlink(a) == uv.fs_readlink(b), short(a) end
  if x.type == 'file' then return x.size == y.size and bytes(a) == bytes(b), short(a) end
  for f in vim.fs.dir(a) do
    local ok, why = same(a .. '/' .. f, b .. '/' .. f)
    if not ok then return nil, why end
  end
  return true
end

--- from を to に移す。先に控えを取り、同じ中身か確かめてから動かす。返すのは控えの場所か、nil と理由
function M.move(from, to)
  if (uv.fs_lstat(from) or {}).type == 'link' then return nil, short(from) .. T(' は別の場所へのリンクなので、移せません') end
  if vim.startswith(to .. '/', from .. '/') then return nil, T('同じフォルダの中には移せません') end
  if uv.fs_lstat(to) then
    if not uv.fs_rmdir(to) then return nil, short(to) .. T(' には、もう何か入っています') end
  end
  local keep = fn.stdpath('data') .. '/backup/' .. vim.fs.basename(from) .. '-' .. os.date('%Y%m%d-%H%M%S')
  fn.mkdir(vim.fs.dirname(keep), 'p')
  local ok, why = copy(from, keep)
  if ok then ok, why = same(from, keep) end
  if not ok then return nil, T('控えを取れなかったので、移していません。') .. tostring(why) end
  local undo = {} -- 取り消しの記録は場所ごとなので、一緒に移す
  for _, n in ipairs(notes(from)) do undo[n] = fn.undofile(from .. '/' .. n .. '.md') end
  fn.mkdir(vim.fs.dirname(to), 'p')
  ok, why = uv.fs_rename(from, to)
  if not ok and tostring(why):find('EXDEV') then -- 別のディスクへは、写してから元を消す
    ok, why = copy(from, to)
    if ok then ok, why = same(from, to) end
    if ok then fn.delete(from, 'rf') else fn.delete(to, 'rf') end
  end
  if not ok then return nil, T('移せませんでした。') .. tostring(why) .. T('（控え: ') .. short(keep) .. T('）') end
  for n, u in pairs(undo) do
    if uv.fs_stat(u) then uv.fs_rename(u, fn.undofile(to .. '/' .. n .. '.md')) end
  end
  return keep
end

--- そこに置いてよいか。だめなら理由、確かめが要るなら nil と聞くこと
function M.check(dir)
  local st = uv.fs_stat(dir)
  if st and st.type ~= 'directory' then return T('フォルダではありません') end
  local up = dir
  while not uv.fs_stat(up) do up = vim.fs.dirname(up) end
  if not uv.fs_access(up, 'W') then return T('書き込めない場所です') end
  local other = 0
  for _, n in ipairs(notes(dir)) do
    local lines = require('almanote.tree').read(dir .. '/' .. n .. '.md') or {}
    local yaml = require('almanote.doc').head(lines)
    if not (lines[yaml + 1] or ''):find('# ' .. dates.title(n), 1, true) then other = other + 1 end
  end
  if other > 0 then
    return nil, (T('日付の名前（か index）のノートが、もう%d個あります。暦ノートとして使われ、一番上に作成日・名前・リンクの行が足されます。')):format(other)
  end
end

--- 画面で決める。やめたら nil。o = { now = 今の vault, missing = 見つからなかった場所, old = 前の名前のままの vault }
function M.choose(o)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.api.nvim_win_set_buf(0, buf)
  local win = vim.wo[0][0]
  win.number, win.wrap, win.linebreak = false, true, true
  win.fillchars = 'eob: '
  local last = vim.o.laststatus
  vim.o.laststatus = 0
  local note
  local function show(lines)
    local out = { '', '  almanote', '' }
    for _, l in ipairs(lines) do out[#out + 1] = l == '' and '' or '  ' .. l end
    if note then vim.list_extend(out, { '', '  ! ' .. note }) end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, out)
    note = nil
    vim.cmd('redraw!')
  end
  local function ask(prompt, default, complete)
    local a = { prompt = prompt, default = default or '', cancelreturn = '\1' }
    if complete then a.completion = complete end
    local ok, r = pcall(fn.input, a)
    if not ok or r == '\1' then return end
    return vim.trim(r)
  end
  local function yes(q)
    local a = ask(q .. ' [y/N] ')
    return a and a:match('^[yYｙＹ]') ~= nil or a == 'はい'
  end

  local function folder()
    local default = short(o.missing or o.now or full(M.DEFAULT))
    while true do
      show({
        o.missing and T('決めてあった vault が見つかりません: ') .. short(o.missing) or T('vault（書いたものを置くフォルダ）を決めてください。'),
        '',
        o.missing and T('外付けのディスクなら、つないでからもう一度起動してください（Esc でやめる）。') or T('このままでよければ Enter。別の場所なら、書き換えて Enter。'),
        T('Tab でフォルダの名前を補えます。無いフォルダは作ります。Esc でやめます。'),
        '',
        T('あとで変える時は almanote --vault です。'),
      })
      local a = ask('vault: ', default, 'dir')
      if not a then return end
      if a ~= '' then
        local dir = full(a)
        local bad, confirm = M.check(dir)
        if bad then note, default = bad .. ': ' .. short(dir), a
        elseif confirm then
          show({ short(dir), '', confirm })
          if yes(T('ここを使いますか？')) then return dir end
          default = a
        else return dir end
      end
    end
  end

  local function pick()
    local old = o.old or not o.now and not o.missing and M.legacy()
    if not old then return folder() end
    while true do
      show({
        T('名前が almanote になりました。'),
        T('今までのジャーナルが ') .. short(old) .. T(' にあります。vault（置く場所）を決めてください。'),
        '',
        '1  ' .. M.DEFAULT .. T(' に移す（先に控えを取ります）'),
        T('2  今のまま ') .. short(old) .. T(' を使う'),
        T('3  別の場所に移す'),
        '',
        T('Esc でやめます。決めるまで、ジャーナルには触りません。'),
      })
      local a = ask(T('番号: '), '1')
      if not a then return end
      local n = ({ ['1'] = 1, ['１'] = 1, ['2'] = 2, ['２'] = 2, ['3'] = 3, ['３'] = 3 })[a]
      if n == 2 then return old end
      local to = n == 1 and full(M.DEFAULT) or nil
      if n == 3 then
        show({ short(old) .. T(' を、どこに移しますか。'), '', T('書いたパスが、そのまま新しい vault になります。Tab で補えます。Esc で戻ります。') })
        local p = ask('vault: ', '~/', 'dir')
        to = p and p ~= '' and full(p) or nil
      end
      if to then
        local bad = M.check(to)
        local keep, why
        if bad then why = bad .. ': ' .. short(to) else keep, why = M.move(old, to) end
        if keep then return to, keep end
        note = why
      end
    end
  end

  local dir, keep = pick()
  vim.o.laststatus = last
  if not dir then return end
  local ok, why = pcall(M.save, dir)
  if not ok then
    vim.notify('almanote: ' .. T('vault を決められませんでした: ') .. tostring(why), vim.log.levels.ERROR)
    return
  end
  return dir, 'vault: ' .. short(dir) .. (keep and T('（移しました。控えもあります）') or '')
end

return M
