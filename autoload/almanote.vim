vim9script
# almanote の Vim 版。書く → 目次 → 週 → 月。動きは Neovim 版（lua/almanote/init.lua）と同じ
import autoload './almanote/doc.vim'
import autoload './almanote/conf.vim'
import autoload './almanote/wrap.vim'
import autoload './almanote/web.vim'
import autoload './almanote/pick.vim'

const T = conf.T
var dir = ''
# バッファ → { base: 最後にファイルと同じだった中身, times: 行ごとの時刻, gone: 消えた行の時刻, stat }
var st: dict<dict<any>> = {}
# 書く画面。kind = 'toc'（ジャーナル｜目次）か 'up'（下のファイル｜週・月・年・index）。無ければ空
var S: dict<any> = {}
var busy = false
var writing = ''
var linked: dict<bool> = {}
var trail: list<dict<any>> = []
var hint = ''
var last_row: dict<number> = {}

def Say(msg: string)
  redraw
  echomsg strcharpart('almanote: ' .. msg, 0, max([20, &columns - 14]))
enddef
def Warn(msg: string)
  echohl WarningMsg
  Say(msg)
  echohl None
enddef
def Path(name: string): string
  return dir .. '/' .. name .. '.md'
enddef
def Full(p: string): string
  const f = substitute(simplify(fnamemodify(p, ':p')), '\\', '/', 'g')
  return len(f) > 1 ? substitute(f, '/\+$', '', '') : f
enddef
def FileOf(buf: number): string
  return bufname(buf) == '' ? '' : Full(bufname(buf))
enddef
# このファイルの名前（2026-12-23 など）。almanote のファイルでなければ ''
def NameOf(buf = bufnr()): string
  const f = FileOf(buf)
  if f == '' || dir == '' || fnamemodify(f, ':h') !=# dir || f !~# '\.md$'
    return ''
  endif
  const n = fnamemodify(f, ':t:r')
  return doc.Kind(n) == '' ? '' : n
enddef
def Lines(buf = bufnr()): list<string>
  return getbufline(buf, 1, '$')
enddef
def Cur(): list<number>
  return [line('.'), col('.') - 1]
enddef
def Goto(l: number, c = 0)
  cursor(max([1, min([l, line('$')])]), c + 1)
enddef
# l 行の最後の字の後ろで書き始める
def WriteAt(l: number)
  cursor(l, 1)
  if mode() ==# 'i'
    cursor(l, col([l, '$']))
  else
    startinsert!
    cursor(l, col([l, '$']))
  endif
enddef
# 中身を new にする。変わらない行には触らない（カーソルや u の記録が乱れないように）
def Put(buf: number, new0: list<string>)
  const new = empty(new0) ? [''] : new0
  const old = Lines(buf)
  if old == new
    return
  endif
  const [n, m] = [len(old), len(new)]
  var p = 0
  while p < n && p < m && old[p] ==# new[p]
    p += 1
  endwhile
  var s = 0
  while s < n - p && s < m - p && old[n - 1 - s] ==# new[m - 1 - s]
    s += 1
  endwhile
  const [x, y] = [n - p - s, m - p - s]
  const k = min([x, y])
  if k > 0
    setbufline(buf, p + 1, new[p : p + k - 1])
  endif
  if y > k
    appendbufline(buf, p + k, new[p + k : p + y - 1])
  elseif x > k
    deletebufline(buf, p + k + 1, p + x)
  endif
enddef
def Splice(buf: number, first: number, count: number, new: list<string>)
  var l = Lines(buf)
  if count > 0
    remove(l, first - 1, first + count - 2)
  endif
  Put(buf, extend(l, new, first - 1))
enddef

# ---------------------------------------------------------------- 保存（自動）
def Stat(p: string): list<number>
  return [getftime(p), getfsize(p)]
enddef
def Track(buf: number): list<dict<string>>
  final s = st[buf]
  s.times = doc.Update(s.times, Lines(buf), doc.Now(), s.gone)
  return s.times
enddef
def UndoFile(p: string): string
  return conf.StateDir() .. '/undo-vim/' .. substitute(p, '[/\\:]', '%', 'g')
enddef
# 開いたばかりのファイル（今の画面）から時刻を外して、別に持つ
def Read(buf: number)
  const p = FileOf(buf)
  setlocal noautoread noswapfile noundofile bufhidden= tabstop=2 shiftwidth=2 expandtab textwidth=0 fileformat=unix
  if !filereadable(p)
    st[buf] = {base: Lines(buf), times: doc.Entries(Lines(buf)), gone: {}, stat: Stat(p)}
    return
  endif
  const e = doc.Entries(doc.Raw(p))
  const lines = doc.Texts(e)
  if lines != Lines(buf)
    const levels = &l:undolevels
    setlocal undolevels=-1
    Put(buf, lines)
    &l:undolevels = levels
    setlocal nomodified
  endif
  if filereadable(UndoFile(p))
    execute 'silent! rundo' fnameescape(UndoFile(p))
  endif
  st[buf] = {base: lines, times: e, gone: {}, stat: Stat(p), tocs: TocTexts(lines), named: doc.Anchors(lines)}
enddef
def SetModified(buf: number, on: bool)
  if getbufvar(buf, '&modified') != on
    setbufvar(buf, '&modified', on)
  endif
enddef
def WriteFile(buf: number, p: string)
  const mine = p ==# FileOf(buf)
  if mine && !filereadable(p) && buf == bufnr()
    # 新しいファイルだと Vim に覚えさせておく（しないと、外で作られたと聞かれて止まる）
    noautocmd silent keepalt write!
  endif
  doc.Write(p, doc.Join(Track(buf)))
  if !mine
    return
  endif
  st[buf].base = Lines(buf)
  st[buf].stat = Stat(p)
  SetModified(buf, false)
  if buf == bufnr() && has('persistent_undo')
    mkdir(fnamemodify(UndoFile(p), ':h'), 'p', 0o700)
    execute 'silent! wundo!' fnameescape(UndoFile(p))
  endif
enddef
# 外（Neovim 版・画面版・AI）で書かれた分を、書きかけのものに合わせる
def Sync(buf: number)
  if !has_key(st, buf) || !bufloaded(buf)
    return
  endif
  const p = FileOf(buf)
  if !filereadable(p)
    return
  endif
  final s = st[buf]
  s.stat = Stat(p)
  const e = doc.Entries(doc.Raw(p))
  const disk = doc.Texts(e)
  if disk == s.base
    return
  endif
  for x in Track(buf)
    if x.c != '' && doc.Text(x.t)
      s.gone[x.t] = x.c
    endif
  endfor
  const mine = Lines(buf)
  if disk != mine
    const m = doc.Merge(s.base, mine, disk)
    if m.ok
      Put(buf, m.lines)
    else
      # 同じ所が両方で変わっていた。書いている方を残して、外の版も別に取っておく
      const keep = printf('%s/conflict-%s-%s', conf.StateDir(), strftime('%Y%m%d-%H%M%S'), fnamemodify(p, ':t'))
      doc.Write(keep, doc.Raw(p))
      Warn(T('外でも同じ所が書き換えられていました。書いている方を残しました。外の版: ') .. keep)
    endif
  endif
  s.times = doc.Update(e, Lines(buf), doc.Now(), s.gone)
  s.base = disk
  SetModified(buf, Lines(buf) != disk)
  After(buf)
enddef
def TocTexts(lines: list<string>): dict<list<string>>
  var out: dict<list<string>> = {}
  for it in doc.Parse(lines).items
    const k = string(it.id)
    if !has_key(out, k)
      out[k] = []
    endif
    const l = lines[it.lnum - 1]
    add(out[k], doc.PlainTitle(strpart(l, doc.Item(l)[1])))
  endfor
  return out
enddef
# ほかのファイルのリンクを F(行) で直す
def EachLink(F: func(string): string)
  for p in glob(dir .. '/*.md', true, true)
    if doc.Kind(fnamemodify(p, ':t:r')) == ''
      continue
    endif
    const lines = doc.RawFile(p)
    const out = mapnew(lines, (_, l) => F(l))
    if out != lines
      doc.Write(p, out)
      const b = bufnr('^' .. escape(p, '.*[]^$~\') .. '$')
      if b > 0
        Sync(b)
      endif
    endif
  endfor
enddef
# 「##」の名前を変えたら、引用の飛び先を追いかける。表示名は、前の名前のままの所だけ直す
def FollowHeads(name: string, old: list<dict<any>>, new: list<dict<any>>)
  if len(old) != len(new)
    return
  endif
  var moved: dict<any> = {}
  for k in range(len(old))
    if old[k].slug !=# new[k].slug || old[k].title !=# new[k].title
      moved['k' .. old[k].slug] = {from: old[k].title, to: new[k]}
    endif
  endfor
  if empty(moved)
    return
  endif
  const pat = '\[\([^\]]*\)\](\V' .. escape(name, '\') .. '\m\.md#\([^)]*\))'
  EachLink((l: string): string => substitute(l, pat, (m) => {
    const x = get(moved, 'k' .. m[2], {})
    return empty(x) ? m[0] : printf('[%s](%s.md#%s)', m[1] ==# x.from ? x.to.title : m[1], name, x.to.slug)
  }, 'g'))
enddef
# 番号の目次の文を直したら、引用の表示名も直す
def FollowTexts(name: string, old: dict<any>, new: dict<list<string>>)
  var changes: list<list<string>> = []
  for [id, o] in items(old)
    var n: list<string> = get(new, id, [])
    if len(n) == len(o)
      for i in range(len(n))
        if n[i] == ''
          n[i] = o[i] # 書き直している途中。前の文を覚えておく
        elseif o[i] != '' && n[i] !=# o[i] && index(n, o[i]) < 0
          add(changes, [printf('[%s](%s.md#%s)', o[i], name, id), printf('[%s](%s.md#%s)', n[i], name, id)])
        endif
      endfor
    endif
  endfor
  if empty(changes)
    return
  endif
  EachLink((l0: string): string => {
    var l = l0
    for [from, to] in changes
      if stridx(l, from) >= 0
        l = join(split(l, '\V' .. escape(from, '\'), true), to)
      endif
    endfor
    return l
  })
enddef
# 目次の文を直したら、ほかの所へ引用したリンクの表示名も直す（gy で変えた所は、前の文と違うのでそのまま）
def Follow_(buf: number)
  const name = NameOf(buf)
  if (doc.Kind(name) != 'day' && doc.Kind(name) != 'note') || mode() =~# '^i'
    return
  endif
  if doc.Kind(name) == 'day'
    const heads = doc.Anchors(Lines(buf))
    const before: list<dict<any>> = get(st[buf], 'named', [])
    st[buf].named = heads
    FollowHeads(name, before, heads)
  endif
  const new = TocTexts(Lines(buf))
  const old: dict<any> = get(st[buf], 'tocs', {})
  st[buf].tocs = new
  FollowTexts(name, old, new)
enddef
def Save(buf: number)
  const name = NameOf(buf)
  if name == '' || !has_key(st, buf) || !bufloaded(buf)
    return
  endif
  try
    Sync(buf)
    Follow_(buf)
    # u で戻した時は、Vim には「変更なし」に見えることがあるので、中身でも確かめる
    if !getbufvar(buf, '&modified') && (!filereadable(FileOf(buf)) || st[buf].base == Lines(buf))
      return
    endif
    mkdir(dir, 'p')
    WriteFile(buf, FileOf(buf))
  catch
    Warn(T('保存できませんでした: ') .. v:exception)
    return
  endtry
  if !has_key(linked, name)
    linked[name] = true
    doc.Link(dir, name)
  endif
enddef
def SaveAll()
  for b in keys(st)
    Save(str2nr(b))
  endfor
enddef
var saver = 0
def SaveSoon()
  timer_stop(saver)
  saver = timer_start(1000, (_) => SaveAll())
enddef
# 外で変わったら、すぐ画面に出す
def Watch(_)
  if pumvisible() || mode(1) !~# '^\%(n\|i\|v\|V\)$'
    return
  endif
  for b in keys(st)
    const buf = str2nr(b)
    if bufloaded(buf) && Stat(FileOf(buf)) != st[b].stat
      Sync(buf)
      if getbufvar(buf, '&modified')
        SaveSoon()
      endif
    endif
  endfor
enddef

# ---------------------------------------------------------------- 見た目（色と隠す所は syntax/almanote.vim）
const PROPS = {alma_time: 'AlmanoteDim', alma_image: 'AlmanoteDim', alma_head: 'Normal', alma_name: 'AlmanoteLink', alma_on: 'AlmanoteRule', alma_off: 'AlmanoteDim', alma_out: 'AlmanoteDim', alma_wait: 'AlmanoteDim', alma_done: 'AlmanoteDone'}
# 話ごとの目次を使うファイル（日と、名前をつけたファイル）
def Marked(buf: number): bool
  const kind = doc.Kind(NameOf(buf))
  return kind == 'day' || kind == 'note'
enddef
# まだ書き足している日か
def Growing(buf: number): bool
  return NameOf(buf) ==# (writing == '' ? doc.Today() : writing)
enddef
def Render(buf: number)
  if NameOf(buf) == '' || !has_key(st, buf)
    return
  endif
  Decorate(buf, NameOf(buf))
  if Marked(buf) # 目次に入れた話の、上の区切り
    prop_remove({type: 'alma_done', bufnr: buf, all: true})
    const lines = Lines(buf)
    const done = doc.Done(lines, Growing(buf))
    var k = 0
    for x in doc.Sections(lines)
      if done[k] && x.rule > 0
        prop_add(x.rule, 1, {type: 'alma_done', bufnr: buf, length: len(lines[x.rule - 1])})
      endif
      k += 1
    endfor
  endif
  if conf.conf.show_time
    var i = 0
    for t in doc.Shown(Track(buf))
      i += 1
      if t != '-'
        prop_add(i, 1, {type: 'alma_time', bufnr: buf, text: t == '' ? '      ' : t[11 : 15] .. ' '})
      endif
    endfor
  endif
enddef
# 画像の名前と、日本語でない時の決まった見出し（探す画面の右でも使う）
def Decorate(buf: number, name: string)
  prop_remove({types: ['alma_time', 'alma_image', 'alma_head', 'alma_name'], bufnr: buf, all: true})
  const lines = Lines(buf)
  const ja = conf.conf.lang == 'ja'
  const title = '# ' .. doc.Title(name)
  var i = 0
  for l in lines
    i += 1
    if l =~ '^\s*!\['
      const src = doc.ImageLine(l)
      if src != ''
        prop_add(i, 1, {type: 'alma_image', bufnr: buf, text: T('画像 ') .. fnamemodify(src, ':t')})
      endif
    elseif !ja
      if l ==# doc.TOC || doc.IsBody(l)
        prop_add(i, 3, {type: 'alma_head', bufnr: buf, text: conf.Head(l)})
      elseif i < 9 && stridx(l, title) == 0
        prop_add(i, 3, {type: 'alma_head', bufnr: buf, text: conf.Title(name)})
      endif
      for [n, at] in Names(l)
        prop_add(i, at, {type: 'alma_name', bufnr: buf, text: conf.Label(n)})
      endfor
    endif
  endfor
enddef
# 決まった名前のリンク（syntax の almaName と同じ所）
def Names(l: string): list<list<any>>
  var out: list<list<any>> = []
  var at = 0
  while stridx(l, '.md)', at) >= 0
    const [s, a, e] = matchstrpos(l, '\C\[\%(第[0-9〜]\+週（[^）]*）\|\d\{1,2}月\|\d\{4}年\)\]([0-9w-]\+\.md)', at)
    if a < 0
      break
    endif
    add(out, [matchstr(s, '](\zs[^.]\+'), a + 1])
    at = e
  endwhile
  return out
enddef

# 1画面の時の、窓の設定
def Plain(win = win_getid())
  win_execute(win, 'setlocal wrap nolinebreak breakindent breakindentopt=list:-1 formatlistpat=^\\s*-\\s conceallevel=2 concealcursor=nc nofoldenable nospell nolist nonumber norelativenumber signcolumn=no scrolloff=0 statusline=%!almanote#Bar()')
enddef
def Dedicated(): string
  return join([' gj ' .. T('今日'), 'gm ' .. trim(T('書く ')), 'gu ' .. T('上'), 'gh/gl ' .. T('前後'), 'gi index', 'gs ' .. T('検索'), 'gr ' .. T('リンク'), 'gT ' .. T('設定')], '  ') .. ' '
enddef
export def Bar(): string
  const win = g:statusline_winid
  const name = fnamemodify(bufname(winbufnr(win)), ':t:r')
  if win != win_getid()
    return '%#AlmanoteBar# ' .. name .. ' '
  endif
  const keys = strdisplaywidth(Dedicated()) + strdisplaywidth(name .. hint) + 6 <= winwidth(win) ? Dedicated() : ''
  return '%#AlmanoteBar# ' .. name .. (hint == '' ? '' : '  ' .. hint) .. '%<%=' .. keys
enddef

def Valid(): bool
  return !empty(S) && winbufnr(S.left) > 0 && winbufnr(S.right) > 0
enddef
def InToc(): bool
  return Valid() && S.kind == 'toc' && win_getid() == S.right
enddef
def Repaint(buf: number)
  Render(buf)
  if Valid() && S.kind == 'toc' && S.buf == buf
    FoldJournal()
    Labels()
  endif
enddef
def After(buf: number)
  Repaint(buf)
enddef

# 書く画面の、ブロックの見出し「--- ブロック1」。左は目印の行に、右はそのブロックの箇条書きの上に出す。画面だけで、ファイルには入らない
def Labels()
  const buf = S.buf
  prop_remove({types: ['alma_on', 'alma_off'], bufnr: buf, all: true})
  const d = doc.Parse(Lines(buf))
  const Add = (lnum: number, id: number, more: dict<any>) => {
    prop_add(lnum, get(more, 'text_align', '') == '' ? 1 : 0, extend({type: id == S.id ? 'alma_on' : 'alma_off', bufnr: buf, text: '--- ' .. printf(T('ブロック%d'), id)}, more))
  }
  var order: dict<number> = {}
  var i = 0
  for m in d.marks
    i += 1
    order[m.id] = i
    if doc.IsMark(d.lines[m.lnum - 1])
      Add(m.lnum, m.id, {})
    endif
  endfor
  var done = 0
  for it in d.items
    const to = get(order, it.id, 0)
    if to > done
      for m in d.marks[done : to - 1]
        Add(it.lnum, m.id, {text_align: 'above'})
      endfor
      done = to
    endif
  endfor
enddef
# 右の目次では、ジャーナルの所を畳んで見えなくする
def FoldJournal()
  const d = doc.Parse(Lines(S.buf))
  if d.journal > 0
    win_execute(S.right, printf('call almanote#Fold(%d, %d)', d.journal, len(d.lines)))
  endif
enddef
export def Fold(first: number, last: number)
  if foldclosed(first) == first && foldclosedend(first) == last
    return
  endif
  const view = winsaveview()
  silent! normal! zE
  execute ':' .. first .. ',' .. last .. 'fold'
  winrestview(view)
enddef

# 今の目次の形と、まだ何も書いていないかを覚える
def Titles(lines: list<string>): list<string>
  return mapnew(doc.Anchors(lines), (_, a) => a.title)
enddef
def Remember(buf: number)
  if has_key(st, buf)
    st[buf].shape = doc.Shape(Lines(buf))
    st[buf].blank = doc.Blank(Lines(buf))
    st[buf].heads = Titles(Lines(buf))
  endif
enddef
# 目次の行の文を直した所は、その「##」の名前にする
def TocToHeads(lines: list<string>, prev: list<string>): list<string>
  const d = doc.Parse(lines)
  if d.toc == 0 || d.journal == 0
    return lines
  endif
  var got: list<string> = []
  for k in doc.Span(d.toc + 1, d.journal - 1)
    const m = matchlist(lines[k - 1], '^\s*- \[\(.*\)\](#\([^)]*\))$')
    if !empty(m) && m[2] !~ '^\d\+$'
      add(got, m[1])
    endif
  endfor
  const all = doc.Anchors(lines)
  if len(got) != len(all) || len(all) != len(prev)
    return lines
  endif
  var out = copy(lines)
  for k in range(len(all))
    const t = doc.PlainTitle(got[k])
    if t != '' && t !=# prev[k] && all[k].title ==# prev[k] && index(prev, t) < 0
      out[all[k].row - 1] = matchstr(lines[all[k].row - 1], '^#\+') .. ' ' .. t
    endif
  endfor
  return out
enddef
# インサート中は、カーソルのある目次の行だけ、リンク先を出す（ふだんは隠れた文字の分の空行ができないように持たない）
def ShowUrl(buf: number)
  if buf != bufnr() || mode() !~# '^i' || doc.Kind(NameOf(buf)) != 'day' || getline('.') !~# '^\s*- \[.*\](#)$'
    return
  endif
  const full = doc.WithUrl(Lines(buf), line('.'))
  if full !=# getline('.')
    try
      undojoin
    catch /^Vim\%((\a\+)\)\=:E790/
    endtry
    setline('.', full)
  endif
enddef
# 書いた後の、区切りの直し。その日の最初に書いた時は、一番上に区切りを足す。
# 目次の行を消した時は、その話の区切りを「まだ」に戻す（書き直している途中では見ない）
def Tidy(buf: number)
  if !has_key(st[buf], 'shape')
    Remember(buf)
    return
  endif
  const lines = Lines(buf)
  var new = lines
  if st[buf].blank && doc.Kind(NameOf(buf)) != 'note' && !doc.Blank(lines)
    const s = doc.Sections(lines)[0]
    if s.rule == 0 && lines[s.first - 1] !~# '^#'
      new = doc.TopRule(lines, doc.HeadingDay(lines) ? '##' : '---')
    endif
  endif
  if mode() !=# 'i'
    new = doc.Revert(new, st[buf].shape)
  endif
  if mode() !=# 'i'
    new = doc.HeadingToc(TocToHeads(new, get(st[buf], 'heads', [])))
    # 画面の中の形と同じなら、書き換えない
    if new == lines
      new = lines
    endif
  endif
  if new != lines
    try
      undojoin
    catch /^Vim\%((\a\+)\)\=:E790/
    endtry
    Put(buf, new)
  endif
  st[buf].blank = doc.Blank(new)
  if mode() !=# 'i'
    st[buf].shape = doc.Shape(new)
    st[buf].heads = Titles(new)
  endif
enddef

# 2画面を終える。keep の窓だけを残す
def CloseScreen(keep0 = 0)
  if empty(S)
    return
  endif
  const s = S
  S = {}
  busy = true
  hint = ''
  for w in [s.left, s.right]
    const b = winbufnr(w)
    if b > 0 && NameOf(b) != ''
      const clean = doc.Clean(Lines(b))
      Put(b, clean)
      if s.kind == 'toc' && b == s.buf
        if w == s.left
          Put(b, doc.Seal(doc.Revert(clean, get(st[b], 'shape', {})), s.had))
        endif
        Put(b, Untile(s, Lines(b)))
        Remember(b)
      endif
      prop_remove({types: ['alma_on', 'alma_off', 'alma_out'], bufnr: b, all: true})
      Render(b)
      Save(b)
    endif
  endfor
  const keep = keep0 > 0 ? keep0 : s.kind == 'up' ? s.right : s.left
  for w in [s.left, s.right]
    if w != keep && winbufnr(w) > 0 && winnr('$') > 1
      win_execute(w, 'close!')
    endif
  endfor
  if !empty(s.folded)
    hlset(mapnew(s.folded, (_, h) => extend({force: true}, h)))
  endif
  if winbufnr(keep) > 0
    win_gotoid(keep)
    setlocal foldmethod=manual fillchars<
    silent! normal! zE
    Plain(keep)
  endif
  busy = false
enddef
def SetWidth()
  if Valid()
    win_execute(S.left, 'vertical resize ' .. &columns * min([90, max([10, float2nr(conf.conf.left * 100 + 0.5)])]) / 100)
  endif
enddef

# 左の from〜to 行の、折り返しも入れた高さ
var measured: list<number> = []
export def Measure(from: number, to: number, width = 0)
  const w = max([1, width > 0 ? width : winwidth(0)])
  measured = from > to ? [] : mapnew(range(from, to), (_, l) => max([1, (virtcol([l, '$']) - 2 + w) / w]))
enddef
def Heights(from: number, to: number): list<number>
  if has_key(S, 'room') # gm を開かずに、開いた時の大きさで数える
    Measure(from, to, S.room[0])
  else
    win_execute(S.left, printf('call almanote#Measure(%d, %d)', from, to))
  endif
  return measured
enddef
def Sum(l: list<number>): number
  return reduce(l, (a, b) => a + b, 0)
enddef
# 日の gm では、区切りと、表示するページを分ける。[行, その行の何段目から]
def Pages(first0: number, last: number): list<list<number>>
  const above = get(getbufline(S.buf, first0 - 1), 0, '')
  const first = doc.IsMark(above) ? first0 - 1 : first0 # 見出しから
  const height = max([1, has_key(S, 'room') ? S.room[1] : winheight(S.left)])
  var pages: list<list<number>> = []
  var used = 0
  var row = first - 1
  for h in Heights(first, last)
    row += 1
    var n = h
    if n + used > height
      used = 0
    endif
    if used == 0
      add(pages, [row, 0])
    endif
    var offset = 0
    while n + used > height
      const take = height - used
      offset += take
      n -= take
      used = 0
      add(pages, [row, offset])
    endwhile
    used = (used + n) % height
  endfor
  return empty(pages) ? [[first, 0]] : pages
enddef
export def ShowPage(l: number, offset: number)
  winrestview({topline: l, lnum: l, col: 0, leftcol: 0, skipcol: 0})
  if offset > 0
    execute 'normal! ' .. offset .. "\<C-E>"
  endif
enddef
# 左に id の区切りの、指定のページを出す。target が 0 なら今のページ、-1 なら最後
# row は、左で本文を読んでいる行。その時は左の画面を動かさず、今いるページだけを合わせる
def ShowChunk(id: number, target = 0, row = 0)
  const d = doc.Parse(Lines(S.buf))
  const c = doc.Chunk(d, id)
  if empty(c)
    return
  endif
  const [first, last, _] = c
  if id != S.id
    S.id = id
    S.page = 1
  endif
  const pages = Pages(first, last)
  S.total = len(pages)
  S.page = target == -1 ? len(pages) : max([1, min([len(pages), target > 0 ? target : S.page])])
  if row > 0
    while S.page > 1 && pages[S.page - 1][0] > row
      S.page -= 1
    endwhile
    while S.page < len(pages) && pages[S.page][0] <= row && pages[S.page - 1][0] < row
      S.page += 1
    endwhile
  else
    const p = pages[S.page - 1]
    win_execute(S.left, printf('call almanote#ShowPage(%d, %d)', p[0], p[1]))
  endif
  Labels()
  prop_remove({type: 'alma_out', bufnr: S.buf, all: true})
  # 1行ずつ付ける。行をまたぐ印があると、後でその中の行を消した時に Vim の内部エラーになる
  for l in filter(range(d.journal, first - 1) + (last < len(d.lines) ? range(last + 1, len(d.lines)) : []), (_, x) => d.lines[x - 1] != '')
    prop_add(l, 1, {type: 'alma_out', bufnr: S.buf, length: len(d.lines[l - 1])})
  endfor
  Tell()
enddef
# 日の gm では、画面に入る分ずつが1つのブロックになる。もう付いている目印は動かさず、最後の目印より後ろを、
# 今の窓の高さで分ける。ここで付けた目印（S.fresh）は、使わなければ閉じる時に消す
def Tile()
  while true
    const lines = Lines(S.buf)
    const d = doc.Parse(lines)
    if empty(d.marks)
      return
    endif
    const [first, last; _] = doc.Chunk(d, d.marks[-1].id)
    var at = 0
    for p in Pages(first, last)
      if p[0] > first && p[1] == 0
        at = doc.Place(lines, p[0], first)
        break
      endif
    endfor
    if at <= first || at > last
      return
    endif
    const [new, id] = doc.AddMark(lines, at)
    S.fresh[id] = true
    Put(S.buf, new)
  endwhile
enddef
# 使わなかった目印を消した並び。ほかのファイルから指されていれば残す
def Untile(s: dict<any>, lines0: list<string>): list<string>
  const name = NameOf(s.buf)
  var keep = doc.Used(lines0, name)
  if empty(filter(keys(s.fresh), (_, id) => str2nr(id) > keep))
    return lines0
  endif
  for f in readdir(dir, (n) => n =~ '\.md$' && n !=# name .. '.md')
    keep = max([keep, doc.Used(readfile(dir .. '/' .. f), name, false)])
  endfor
  var lines = lines0
  for id in keys(s.fresh)
    if str2nr(id) > keep
      lines = doc.DropMark(lines, str2nr(id))
    endif
  endfor
  return lines
enddef
# 左を動かして見ていたら、今見えている所から始まるブロックにする。もう使っているブロックは変えない
def Settle()
  var lines = Lines(S.buf)
  var d = doc.Parse(lines)
  const top = line('w0', S.left)
  if doc.IsMark(lines[top - 1])
    return
  endif
  const n = len(filter(copy(d.marks), (_, m) => m.lnum < top)) - 1
  if n < 0
    return
  endif
  const used = doc.Used(lines, NameOf(S.buf))
  const Free = (m: dict<any>): bool => has_key(S.fresh, m.id) && m.id > used
  var after = d.marks[n + 1 :]
  var at = doc.Place(lines, top, d.marks[n].lnum + 1)
  if !empty(filter(copy(after), (_, m) => !Free(m))) || at <= d.marks[n].lnum + 1
    return
  endif
  for m in after
    lines = doc.DropMark(lines, m.id)
    remove(S.fresh, m.id)
  endfor
  if n > 0 && Free(d.marks[n])
    lines = doc.DropMark(lines, d.marks[n].id)
    remove(S.fresh, d.marks[n].id)
    at -= 1
  endif
  const [new, id] = doc.AddMark(lines, at)
  S.fresh[id] = true
  Put(S.buf, new)
  Tile()
  Repaint(S.buf)
  ShowChunk(id, 1)
enddef
# 目次に id の行を用意して、そこで書き始める
def WriteItem(id: number, ind = '', target = 0)
  const [new, lnum] = doc.AddItem(Lines(S.buf), id, ind)
  Put(S.buf, new)
  Repaint(S.buf)
  win_gotoid(S.right)
  Goto(lnum)
  ShowChunk(id, target)
  WriteAt(lnum)
enddef

# 左で読む範囲
def LeftSpan(): list<number>
  const d = doc.Parse(Lines(winbufnr(S.left)))
  if S.kind == 'toc'
    return doc.Chunk(d, S.id)[0 : 1]
  endif
  var first = doc.Head(d.lines)[1] + 1
  var last = len(d.lines)
  while last > first && !doc.Text(d.lines[last - 1])
    last -= 1
  endwhile
  while first < last && !doc.Text(d.lines[first - 1])
    first += 1
  endwhile
  return [first, last]
enddef
# 今いる所と、左の続きを、下のバーで知らせる
def Tell()
  var new = ''
  if Valid()
    # 日の gm では、見えている所がブロックなので、何も出さない
    if S.kind == 'up'
      const [first, last] = LeftSpan()
      var out: list<string> = []
      const [top, bottom] = [line('w0', S.left), line('w$', S.left)]
      if bottom < last
        add(out, printf(T('↓ あと%d行'), Sum(Heights(bottom + 1, last))) .. T('（Tab）'))
      endif
      if top > first && top <= last
        add(out, printf(T('↑ 上に%d行（Shift+Tab）'), Sum(Heights(first, top - 1))))
      endif
      new = join(out, '  ')
    endif
    if S.edge != 0
      new ..= (new == '' ? '' : '  ') .. T(S.edge > 0 ? 'ここが最後です' : 'ここが最初です')
    endif
  endif
  if new != hint
    hint = new
    redrawstatus!
  endif
enddef
export def TellNow()
  if Valid()
    Tell()
  endif
enddef
# 左にまだ画面に出ていない続き（前）があれば、そこを見せて true
def TurnPage(d: number, first: number, last: number): bool
  const [top, bottom0] = [line('w0', S.left), line('w$', S.left)]
  if d > 0
    if bottom0 >= last
      return false
    endif
    const bottom = max([top + 1, bottom0])
    win_execute(S.left, printf('call almanote#ShowPage(%d, 0)', bottom))
  else
    if top <= first
      return false
    endif
    const height = winheight(S.left)
    var at = top
    var sum = 0
    for h in reverse(copy(Heights(first, top)))
      sum += h
      if sum > height
        break
      endif
      at -= 1
    endfor
    win_execute(S.left, printf('call almanote#ShowPage(%d, 0)', max([first, min([at + 1, top - 1])])))
  endif
  return true
enddef

# ---------------------------------------------------------------- 書く画面
def Stop(d: number)
  S.edge = d
  Tell()
enddef
# ノーマルモードで、左を id の区切りにする。目次にその行があれば、そこへ
def Look(id: number, ind: any = 0, target = 0, row = 0)
  var at = 0
  for it in doc.Parse(Lines(S.buf)).items
    if it.id == id
      at = it.lnum
      break
    endif
  endfor
  if at == 0 && type(ind) == v:t_string
    const [new, l] = doc.AddItem(Lines(S.buf), id, ind)
    Put(S.buf, new)
    at = l
    Repaint(S.buf)
  endif
  if at > 0
    win_execute(S.right, printf('call cursor(%d, %d)', at, doc.Item(getbufline(S.buf, at)[0])[1] + 1))
    last_row[S.right] = at
  endif
  ShowChunk(id, target, row)
enddef
# Tab / Shift+Tab: 左を次（前）へ
export def Step(d0: number)
  S.edge = 0
  if S.kind == 'up'
    StepSection(d0)
    return
  endif
  Tile()
  const d = doc.Parse(Lines(S.buf))
  const c = doc.Chunk(d, S.id)
  if !empty(c)
    const total = len(Pages(c[0], c[1]))
    const target = min([S.page, total]) + d0
    if target >= 1 && target <= total
      ShowChunk(S.id, target)
      return
    endif
  endif
  const i = (empty(c) ? -1 : c[2]) + d0
  if i < 0 || i >= len(d.marks)
    Stop(d0)
    return
  endif
  const to = d.marks[i].id
  # まだ何も書いていない「-」は、字下げごと次の区切りへ持っていく
  const row = line('.', S.right)
  const it = doc.Item(d.lines[row - 1])
  var ind: any = 0
  if !empty(it) && !doc.Text(strpart(d.lines[row - 1], it[1]))
    ind = it[2]
    Splice(S.buf, row, 1, [])
  endif
  const target = d0 < 0 ? -1 : 1
  if mode() !=# 'i'
    Look(to, ind, target)
  else
    WriteItem(to, type(ind) == v:t_string ? ind : '', target)
  endif
enddef
# 目次で Enter: 同じ区切り、同じ段の行をもう一つ
export def Enter()
  const line = getline('.')
  const it = doc.Item(line)
  if !empty(it) && !doc.Text(strpart(line, it[1]))
    return
  endif
  Settle()
  const [row, col] = Cur()
  if !empty(it) && it[0] != S.id && col == len(line)
    WriteItem(S.id, it[2]) # 左を先へ進めていたら、その区切りの行
    return
  endif
  const new = doc.Prefix(empty(it) ? S.id : it[0], empty(it) ? '' : it[2])
  Splice(bufnr(), row, 1, [strpart(line, 0, col), new .. strpart(line, col)])
  Goto(row + 1, len(new))
enddef
# 箇条書きの行を、一段下げる（1）、戻す（-1）。すぐ上の行より一段だけ深くできる
export def Indent(d: number)
  const [row, col] = Cur()
  const line = getline('.')
  const b = doc.Bullet(line)
  if empty(b)
    return
  endif
  const step = len(doc.INDENT)
  var new = ''
  if d < 0
    new = strpart(line, min([step, len(b[1])]))
  else
    const above = row > 1 ? doc.Bullet(getline(row - 1)) : []
    if empty(above) || len(b[1]) > len(above[1]) || len(b[1]) >= step * (doc.DEPTH - 1)
      return
    endif
    new = doc.INDENT .. line
  endif
  if new !=# line
    setline(row, new)
    Goto(row, max([0, col + len(new) - len(line)]))
  endif
enddef
# 箇条書きの行の先頭で Backspace: 下がっていれば一段戻す。空なら行ごと消し、文字があれば上の行につなぐ
export def Back()
  const row = line('.')
  const line = getline('.')
  const prev = getline(row - 1)
  const b = doc.Bullet(line)
  if b[1] != ''
    Indent(-1)
  elseif !empty(doc.Bullet(prev))
    Splice(bufnr(), row - 1, 2, [prev .. strpart(line, b[0])])
    Goto(row - 1, len(prev))
  endif
enddef
# 隠れた目印のすぐ下の行頭で Backspace: 目印を残して上の行につなぐ
export def BackMark()
  const row = line('.')
  if row < 3 || doc.IsBody(getline(row - 2)) || doc.IsMark(getline(row - 2))
    return
  endif
  const [a, b, c] = getline(row - 2, row)
  Splice(bufnr(), row - 2, 3, [a .. c, b])
  Goto(row - 2, len(a))
enddef
# o / O（目次の中）
export def Open(above: bool)
  Settle()
  const row = line('.')
  const it = doc.Item(getline('.'))
  if empty(it) || it[0] != S.id
    WriteItem(S.id)
    return
  endif
  const at = above ? row - 1 : row
  append(at, doc.Prefix(it[0], it[2]))
  WriteAt(at + 1)
enddef
# cc / S（目次の中）: 隠れたリンクは残して書き直す
export def Change()
  const it = doc.Item(getline('.'))
  setreg('"', strpart(getline('.'), it[1]), 'l')
  setline('.', doc.Prefix(it[0], it[2]))
  WriteAt(line('.'))
enddef

# 右に今いる所、左にその一つ下を出す。もう一度で閉じる
export def Write(quiet = false)
  if Valid()
    Finish()
    return
  endif
  S = {}
  const buf = bufnr()
  const name = NameOf()
  if name == ''
    Say(T('almanote のファイルで使います'))
    return
  endif
  if doc.Kind(name) == 'note'
    Say(T('名前をつけたファイルでは、gm は使いません'))
    return
  endif
  if doc.Kind(name) != 'day'
    WriteSection(quiet)
    return
  endif
  const bare = empty(doc.Parse(Lines()).marks)
  const marked = doc.EnsureMarks(Lines(), 1 << 30)
  if empty(marked) || doc.Blank(marked)
    Say(T('ジャーナルにまだ何も書いてありません'))
    return
  endif
  Put(buf, doc.EnsureToc(marked))
  busy = true
  silent! only
  const left = win_getid()
  rightbelow vsplit
  const right = win_getid()
  Plain(left)
  Plain(right)
  S = {kind: 'toc', left: left, right: right, buf: buf, from: {name: name, section: ''}, id: 0, page: 1, total: 1, edge: 0, child: '', back: 0, fresh: {}, had: doc.Shape(Lines()), folded: hlget('Folded')}
  if bare
    S.fresh[doc.Parse(Lines()).marks[0].id] = true
  endif
  hlset([{name: 'Folded', cleared: true, force: true}])
  SetWidth()
  setlocal foldmethod=manual foldenable foldminlines=0 foldtext='' fillchars=vert:│,fold:\ ,eob:\  concealcursor=nvic
  win_execute(left, 'setlocal fillchars=vert:│,eob:\ ' .. (exists('+smoothscroll') ? ' smoothscroll' : ''))
  Repaint(buf)
  Tile()
  Remember(buf)
  busy = false
  # 直前に書いた文のあるブロックから。時刻の無い日は、最後のブロック
  const wrote = doc.Latest(Track(buf)) ?? line('$')
  var id = 0
  for m in doc.Parse(Lines()).marks
    if id == 0 || m.lnum <= wrote
      id = m.id
    endif
  endfor
  # まとめがまだ無ければ、すぐ書ける。もうあれば、そのまとめの上で止まる（見返す時に、書き込みにならない）
  # quiet なら、見るだけで書き始めない
  Repaint(buf)
  const has = !empty(filter(doc.Parse(Lines()).items, (_, it) => it.id == id))
  if has || quiet
    if !has
      Goto(doc.Parse(Lines()).toc)
    endif
    Look(id)
  else
    WriteItem(id)
  endif
  const toc = doc.Parse(Lines()).toc
  winrestview({topline: toc})
enddef

# カーソルのある見出しの名前（見出しより上にいれば最初の見出し）
def SectionAt(buf: number, row: number): string
  var first = ''
  var hit = ''
  var i = 0
  for l in Lines(buf)
    i += 1
    const n = doc.SectionName(l)
    if n != ''
      first = first ?? n
      if i <= row
        hit = n
      endif
    endif
  endfor
  return hit ?? first
enddef
export def ShowBody()
  const lines = Lines()
  var top = min([doc.Head(lines)[1] + 1, len(lines)])
  while top < len(lines) && !doc.Text(lines[top - 1])
    top += 1
  endwhile
  winrestview({topline: top, lnum: top, col: 0})
enddef
# 左に、下のファイルを出す
def ShowChild(name: string)
  if S.child ==# name || (!filereadable(Path(name)) && doc.Kind(name) == 'day')
    return
  endif
  S.child = name
  S.back = 0
  Save(winbufnr(S.left))
  busy = true
  win_execute(S.left, printf('call almanote#OpenChild(%s)', string(name)))
  busy = false
  Tell()
enddef
export def OpenChild(name: string)
  OpenName(name)
  Plain()
  ShowBody()
enddef
# name の見出しの最後に、空の箇条書きを足して書き始める
def WriteBullet(name: string)
  const last = doc.Section(Lines(S.buf), name)[1]
  appendbufline(S.buf, last, '- ')
  Render(S.buf)
  win_gotoid(S.right)
  Goto(last + 1)
  ShowChild(name)
  WriteAt(last + 1)
enddef
def WriteSection(quiet: bool)
  const buf = bufnr()
  const name = SectionAt(buf, line('.'))
  if name == ''
    Say(T('下にまだ何もありません'))
    return
  endif
  busy = true
  silent! only
  const right = win_getid()
  leftabove vsplit
  const left = win_getid()
  win_gotoid(right)
  Plain(right)
  S = {kind: 'up', left: left, right: right, buf: buf, from: {name: NameOf(), section: name}, id: 0, page: 1, total: 1, edge: 0, child: '', back: 0, folded: []}
  SetWidth()
  busy = false
  ShowChild(name)
  const [head, last] = doc.Section(Lines(buf), name)
  if head == last && !quiet
    WriteBullet(name)
  endif
enddef
# 週・月・年・index の書く画面で Tab: 書く所と左を、次（前）へ
def StepSection(d: number)
  const row = line('.')
  const name = SectionAt(S.buf, row)
  const all = filter(mapnew(Lines(S.buf), (_, l) => doc.SectionName(l)), (_, n) => n != '')
  # 先に、左の続きを終わりまで見せる
  const [first, last] = LeftSpan()
  if TurnPage(d, first, last)
    Tell()
    return
  endif
  const i = index(all, name) + d
  if i < 0 || i >= len(all)
    Stop(d)
    return
  endif
  if mode() !=# 'i'
    Goto(doc.Section(Lines(S.buf), all[i])[1])
    ShowChild(all[i])
    return
  endif
  if getline('.') =~ '^\s*-\s*$'
    deletebufline(S.buf, row)
  endif
  WriteBullet(all[i])
enddef
# 書く画面を終えて、書き始めたファイルへ戻る
export def Finish()
  if !Valid()
    return
  endif
  if mode() ==# 'i'
    stopinsert
  endif
  const from = S.from
  var section = S.kind == 'up' ? SectionAt(S.buf, line('.', S.right)) : ''
  CloseScreen()
  if NameOf() !=# from.name
    OpenName(from.name)
    Plain()
    section = from.section
  endif
  if section != ''
    GotoSection(section)
  endif
enddef
def GotoSection(name: string)
  const s = name == '' ? [] : doc.Section(Lines(), name)
  Goto(empty(s) ? 1 : s[0])
enddef

# ---------------------------------------------------------------- 開く・移動
def Edit(p: string)
  if Full(bufname()) !=# p
    execute 'silent hide noswapfile keepalt edit' fnameescape(p)
  endif
  Attach(bufnr())
enddef
# 週・月・年・index のファイルに、下にあるものへのリンクを揃える
def Fill(name: string, lines0: list<string>): list<string>
  var lines = lines0
  var seen: dict<bool> = {}
  for n0 in Names_()
    var n = n0
    while n != ''
      const p = doc.Parent(n)
      if p ==# name
        seen[n] = true
      endif
      n = p
    endwhile
  endfor
  for n in sort(keys(seen))
    lines = doc.AddSection(lines, n)
  endfor
  return lines
enddef
# 置き場所にある、日付の名前（と index）
def Names_(): list<string>
  return filter(mapnew(globpath(dir, '*.md', true, true), (_, f) => fnamemodify(f, ':t:r')), (_, n) => doc.Kind(n) != '')
enddef
def OpenName(name: string): number
  Edit(Path(name))
  var lines = Lines()
  if doc.Kind(name) != 'day' && doc.Kind(name) != 'note'
    lines = Fill(name, lines)
  endif
  if doc.Kind(name) != 'note' && (doc.Kind(name) != 'day' || filereadable(Path(name)))
    lines = doc.EnsureHead(lines, name, doc.Created(Path(name), name))
  endif
  Put(bufnr(), lines)
  Render(bufnr())
  return bufnr()
enddef
def WriteAtEnd()
  WriteAt(line('$'))
enddef
export def Today()
  Leave()
  if Valid()
    CloseScreen()
  endif
  S = {}
  SaveAll()
  mkdir(dir, 'p')
  writing = doc.Today()
  const new = !filereadable(Path(writing))
  Edit(Path(writing))
  if new && line('$') == 1 && getline(1) == ''
    const lines = doc.NewDay(writing)
    Put(bufnr(), lines + [''])
    setlocal nomodified # 何も書かなければ、ファイルは作らない
    st[bufnr()].base = lines
    Remember(bufnr())
  elseif !new
    Put(bufnr(), doc.EnsureHead(Lines(), writing, writing))
  endif
  Render(bufnr())
  Plain()
  WriteAtEnd()
enddef
# 移動する前の場所を積んでおいて、Backspace で一つずつ戻る
def Leave()
  if NameOf() != ''
    add(trail, {screen: Valid() ? S.left : 0, win: win_getid(), name: NameOf(), pos: Cur()})
    if len(trail) > 100
      remove(trail, 0)
    endif
  endif
enddef
export def GoBack()
  if empty(trail)
    Say(T('これより前はありません'))
    return
  endif
  const t = remove(trail, -1)
  if Valid() && S.left != t.screen
    CloseScreen(win_getid())
  endif
  if Valid()
    win_gotoid(t.win)
  endif
  if NameOf() !=# t.name
    Save(bufnr())
    OpenName(t.name)
    if Valid() && t.win == S.left
      S.child = t.name
    endif
    Plain()
  endif
  Goto(t.pos[0], t.pos[1])
enddef
def Single(): string
  if Valid()
    CloseScreen(win_getid())
  endif
  S = {}
  Save(bufnr())
  return NameOf()
enddef
export def Up()
  Leave()
  const name = Single()
  if name == ''
    Say(T('almanote のファイルで使います'))
    return
  endif
  const p = doc.Parent(name)
  if p == ''
    Say(T('ここが一番上です'))
    return
  endif
  OpenName(p)
  Plain()
  GotoSection(name)
enddef
# gi / gI: 暦の一覧。一覧（flat）と、index からのリンク（tree）を Tab で切り替える。gI は左に出す
var calview = 'flat' # 最後に使った方
var gicord: dict<any> = {} # 出している物 {win, buf, side, from: 元のバッファ, pos, name: 元のファイル, rows, files}

def CalClose()
  const c = gicord
  gicord = {}
  if empty(c) || win_id2win(c.win) == 0
    return
  endif
  if c.side
    execute $':{win_id2win(c.win)}close'
  elseif bufexists(c.from)
    win_gotoid(c.win)
    Save(bufnr())
    execute 'keepalt buffer' c.from
    Goto(c.pos[0], c.pos[1])
  endif
enddef

def CalSwitch()
  calview = calview == 'flat' ? 'tree' : 'flat'
  CalShow()
enddef

# Tab は、ほかの画面と同じで次のリンクへ。一覧の形では、行がそのままリンク
def CalStep(d: number)
  if calview == 'tree'
    NextLink(d)
    return
  endif
  var k = line('.') + d
  while !empty(gicord) && k >= 1 && k <= len(gicord.rows)
    if !empty(gicord.rows[k - 1])
      cursor(k, 1)
      return
    endif
    k += d
  endwhile
enddef
def CalKeys()
  nnoremap <buffer><nowait> <Space> <ScriptCmd>CalSwitch()<CR>
  nnoremap <buffer><nowait> <Tab> <ScriptCmd>CalStep(1)<CR>
  nnoremap <buffer><nowait> <S-Tab> <ScriptCmd>CalStep(-1)<CR>
  nnoremap <buffer> gi <ScriptCmd>CalClose()<CR>
  nnoremap <buffer> gI <ScriptCmd>CalClose()<CR>
enddef

def CalJump()
  if empty(gicord)
    return
  endif
  const c = gicord
  const r = get(c.rows, line('.') - 1, {})
  if empty(r)
    return
  endif
  if c.side
    wincmd p
    if win_getid() == c.win
      rightbelow vsplit
    endif
  else
    gicord = {}
    execute 'keepalt buffer' c.from
  endif
  Leave()
  Save(bufnr())
  OpenName(r.name)
  Plain()
  # 開いた時に頭が足されると行がずれるので、同じ中身の行を、元の場所の近くから探す
  const lines = Lines()
  const want = c.files[r.name][r.lnum - 1]
  const title = get(r, 'title', '')
  var row = 0
  for i in range(len(lines))
    const l = lines[i]
    const same = title == '' ? l ==# want : !empty(doc.Item(l)) && strpart(l, len(l) - len(title)) ==# title
    if same && (row == 0 || abs(i + 1 - r.lnum) < abs(row - r.lnum))
      row = i + 1
    endif
  endfor
  if row == 0
    row = min([r.lnum, len(lines)])
  endif
  if title != '' && !empty(doc.Item(lines[row - 1]))
    const place = doc.TocPlace(lines, doc.Item(lines[row - 1])[0], title, row)
    row = place > 0 ? place : row
  endif
  Goto(row, 0)
enddef

def CalShow()
  win_gotoid(gicord.win)
  Save(bufnr())
  if calview == 'tree'
    OpenName('index')
    Plain()
    CalKeys()
    return
  endif
  gicord.files = {}
  var files: list<dict<any>> = []
  for n in Names_()
    if doc.Kind(n) != '' && doc.Kind(n) != 'note'
      gicord.files[n] = doc.Texts(doc.Entries(doc.Raw(Path(n))))
      add(files, {name: n, lines: gicord.files[n]})
    endif
  endfor
  gicord.rows = doc.Calendar(files)
  keepalt enew
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
  setline(1, mapnew(gicord.rows, (_, r) => r.text))
  setlocal nomodifiable filetype=markdown
  gicord.buf = bufnr()
  CalKeys()
  nnoremap <buffer><nowait> <CR> <ScriptCmd>CalJump()<CR>
  nnoremap <buffer><nowait> q <ScriptCmd>CalClose()<CR>
  nnoremap <buffer><nowait> <Esc> <ScriptCmd>CalClose()<CR>
  cursor(doc.CalendarAt(gicord.rows, gicord.name), 1)
  normal! zz
enddef

# gi: 画面いっぱい。gI（side）: 左に出す
export def Top(side = false)
  if !empty(gicord) && win_id2win(gicord.win) > 0 && (bufnr() == get(gicord, 'buf', -1) || NameOf() == 'index')
    CalClose()
    return
  endif
  CalClose()
  var name = Single()
  name = name == '' ? doc.Today() : name
  SaveAll()
  var c: dict<any> = {side: side, from: bufnr(), pos: Cur(), name: name}
  if side
    execute $'topleft :{max([30, &columns * 35 / 100])}vsplit'
  endif
  c.win = win_getid()
  gicord = c
  CalShow()
enddef
# 同じ段の、次（前）の名前。書いていない日は飛ばす。無ければ空
def Neighbor(name: string, d: number): string
  var seen = {[name]: true}
  for n0 in Names_()
    var n = n0
    while n != ''
      if doc.Kind(n) == doc.Kind(name) && doc.Kind(n) != 'note'
        seen[n] = true
      endif
      n = doc.Parent(n)
    endwhile
  endfor
  const all = sort(keys(seen))
  const i = index(all, name) + d
  return i >= 0 && i < len(all) ? all[i] : ''
enddef
# 同じ段の、次（前）へ。書いていない日は飛ばす
export def Sibling(d: number)
  const again = Valid() && S.kind == 'up'
  const name = again ? NameOf(S.buf) : NameOf()
  if name == ''
    Say(T('almanote のファイルで使います'))
    return
  endif
  if Valid()
    CloseScreen(again ? S.right : 0)
  endif
  Save(bufnr())
  const to = Neighbor(name, d)
  if to != ''
    Leave()
    OpenName(to)
    Plain()
    Goto(1)
  else
    Say(d > 0 ? T('ここが最後です') : T('ここが最初です'))
  endif
  if again
    Write(true)
  endif
enddef

# Ctrl＋矢印で動く前にいた所。下の階層へ戻った時に、続きから見られるように
var spots: dict<dict<any>> = {}
export def KeepView()
  kept = winsaveview()
enddef
var kept: dict<any> = {}
def ViewOf(w: number): dict<any>
  win_execute(w, 'call almanote#KeepView()')
  return kept
enddef
def Spot(): dict<any>
  const on = Valid()
  var s = {view: ViewOf(on ? S.right : win_getid()), id: 0, page: 1, child: '', left: {}}
  return on ? extend(s, {id: S.id, page: S.page, child: S.child, left: ViewOf(S.left)}) : s
enddef
export def SetView(v: dict<any>)
  winrestview(v)
enddef
def Restore(name: string)
  if !has_key(spots, name)
    return
  endif
  const s = spots[name]
  if !Valid()
    if s.id == 0 # 書く画面で見ていた所は、1画面では使わない
      winrestview(s.view)
    endif
  elseif S.kind == 'toc'
    if s.id > 0 && !empty(doc.Chunk(doc.Parse(Lines(S.buf)), s.id))
      Look(s.id, 0, s.page)
    endif
  elseif s.child != ''
    Goto(s.view.lnum, s.view.col)
    const n = SectionAt(S.buf, line('.'))
    if n != ''
      ShowChild(n)
    endif
    if S.child ==# s.child
      win_execute(S.left, 'call almanote#SetView(' .. string(s.left) .. ')')
    endif
  endif
enddef
# 日に、読むもの（ジャーナル）があるか
def HasJournal(name: string): bool
  if doc.Kind(name) != 'day'
    return true
  endif
  if !filereadable(Path(name))
    return false
  endif
  const l = doc.Texts(doc.Entries(doc.Raw(Path(name))))
  const j = index(l, doc.JOURNAL)
  return j >= 0 && !empty(filter(l[j + 1 :], (_, x) => doc.Text(x) && !doc.IsMark(x)))
enddef
# Ctrl＋矢印: 上（up）・下（down）の階層、同じ階層の前（prev）・次（next）へ。
# 書く画面では、画面を開いたまま、左右の中身だけを入れ替える
export def Go(to0: string)
  const on = Valid()
  const name = on ? NameOf(S.buf) : NameOf()
  if name == ''
    Say(T('almanote のファイルで使います'))
    return
  endif
  SaveAll()
  var to = ''
  if to0 == 'up'
    to = doc.Parent(name)
    if to == ''
      Say(T('ここが一番上です'))
      return
    endif
  elseif to0 == 'down'
    if doc.Kind(name) == 'day'
      Say(T('ここが一番下です'))
      return
    endif
    to = SectionAt(on ? S.buf : bufnr(), on ? line('.', S.right) : line('.'))
    if to == '' || (doc.Kind(to) == 'day' && !filereadable(Path(to))) || (on && !HasJournal(to))
      Say(T('下にまだ何もありません'))
      return
    endif
  else
    const d = to0 == 'next' ? 1 : -1
    to = Neighbor(name, d)
    while on && to != '' && !HasJournal(to)
      to = Neighbor(to, d)
    endwhile
    if to == ''
      Say(d > 0 ? T('ここが最後です') : T('ここが最初です'))
      return
    endif
  endif
  if mode() ==# 'i'
    stopinsert
  endif
  Leave()
  spots[name] = Spot()
  const wide = on ? winwidth(S.left) : 0
  const reading = on && win_getid() == S.left
  if on
    CloseScreen(S.right)
  endif
  Save(bufnr())
  OpenName(to)
  Plain()
  GotoSection(to0 == 'up' ? name : '')
  if on
    Write(true)
    if !Valid()
      return
    endif
    win_execute(S.left, 'vertical resize ' .. wide)
  endif
  if to0 == 'down'
    Restore(to)
  endif
  if reading
    win_gotoid(S.left)
  endif
enddef

# ---------------------------------------------------------------- 書く
# ジャーナルに区切り（---）を入れて、その下へ
export def Rule()
  const row = line('.')
  const d = doc.Parse(Lines())
  if InToc() || d.journal == 0 || row < d.journal
    Say(T('区切りは、ジャーナルの中で使います'))
    return
  endif
  # 書いているうちに日付が変わっていたら、区切りの代わりに新しい日のページへ
  if NameOf() ==# writing && writing !=# doc.Today() && !doc.Text(join(d.lines[row :], ''))
    Today()
    return
  endif
  if !doc.Text(join(d.lines[d.journal :], ''))
    return # まだ何も書いていない
  endif
  var first = row
  while first > d.journal && !doc.Text(d.lines[first - 1])
    first -= 1
  endwhile
  if doc.HeadingDay(d.lines)
    if doc.IsHead(d.lines[first - 1])
      return # もう区切ってある
    endif
    Splice(bufnr(), first + 1, row - first, ['', '##', '', ''])
    Goto(first + 4)
    return
  endif
  if doc.IsRule(d.lines[first - 1])
    return # もう区切ってある
  endif
  Splice(bufnr(), first + 1, row - first, ['', '---', '', ''])
  Goto(first + 4)
enddef
# [ と ]: 区切り（---）の間を移動する
export def Topic(d: number)
  if InToc()
    return
  endif
  var all = doc.Topics(Lines())
  var row = line('.')
  var to = 0
  for _ in range(v:count1)
    const next = filter(copy(all), (_, l) => d > 0 ? l > row : l < row)
    if empty(next)
      break
    endif
    to = d > 0 ? next[0] : next[-1]
    row = to
  endfor
  if to > 0
    normal! m'
    Goto(to)
  endif
enddef
# gm を開かずに、gm と同じ区切り（画面に入る分ずつ）でブロックの目印を付けて、F で中身を変える。使わなかった目印は消す
def InBlocks(buf: number, F: func(list<string>): list<string>)
  if Valid() && S.kind == 'toc' && S.buf == buf
    Tile()
    Put(buf, F(Lines(buf)))
    S.had = doc.Shape(Lines(buf)) # ここで入れた分は、閉じる時に画面全部のまとめとはみなさない
    return
  endif
  const was = S
  const bare = empty(doc.Parse(Lines(buf)).marks)
  const marked = doc.EnsureMarks(Lines(buf), 1 << 30)
  if empty(marked)
    return
  endif
  busy = true
  Put(buf, marked)
  const high = winlayout()[0] == 'leaf' ? winheight(0) : &lines - &cmdheight - 1 - (tabpagenr('$') > 1 ? 1 : 0)
  S = {kind: 'toc', left: win_getid(), right: win_getid(), buf: buf, fresh: {}, room: [&columns * min([90, max([10, float2nr(conf.conf.left * 100 + 0.5)])]) / 100, high]}
  try
    if bare
      S.fresh[doc.Parse(Lines(buf)).marks[0].id] = true
    endif
    Tile()
    Put(buf, F(Lines(buf)))
    Put(buf, Untile(S, Lines(buf)))
  finally
    S = was
    busy = false
  endtry
enddef
# ga の窓。1行に1つの名前。Enter（ノーマルなら Esc・q も）や、ほかの窓へ移ると、閉じて目次に入れる
var NamesDone: func
var names_buf = 0

def NamesClose()
  if names_buf == 0
    return
  endif
  const b = names_buf
  names_buf = 0
  var got = getbufline(b, 1, '$')->mapnew((_, l) => trim(substitute(l, '\r', ' ', 'g')))
  filter(got, (_, l) => l != '')
  if mode() ==# 'i'
    stopinsert
  endif
  ImeOff()
  if bufwinnr(b) > 0
    execute $':{bufwinnr(b)}close!'
  endif
  call(NamesDone, [got])
enddef

# 名前の欄に貼る文。名前は1行なので、改行は空白にする
def NamesClip(): string
  const got = $WAYLAND_DISPLAY != '' && executable('wl-paste') ? system('wl-paste -n -t text 2>/dev/null') : getreg('+')
  return trim(substitute(got, '\s*[\r\n]\+\s*', ' ', 'g'))
enddef
def NamesWindow(names: list<string>, Then: func)
  execute $'keepalt botright :{len(names) + 1}new'
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
  &l:statusline = ' ' .. T('目次の名前')
  setline(1, names + [''])
  names_buf = bufnr()
  NamesDone = Then
  inoremap <buffer><nowait> <CR> <ScriptCmd>NamesClose()<CR>
  nnoremap <buffer><nowait> <CR> <ScriptCmd>NamesClose()<CR>
  nnoremap <buffer><nowait> <Esc> <ScriptCmd>NamesClose()<CR>
  nnoremap <buffer><nowait> q <ScriptCmd>NamesClose()<CR>
  autocmd WinLeave <buffer> ++once timer_start(0, (_) => NamesClose())
  inoremap <buffer><nowait> <C-v> <C-r><C-o>=<SID>NamesClip()<CR>
  # 長い名前は折り返すので、高さは見た目の行数で決める（足りないと、前の名前が隠れる）
  setlocal wrap
  const w = winwidth(0)
  const rows = reduce(mapnew(names + [''], (_, l) => max([1, (strdisplaywidth(l) + w - 1) / w])), (a, v) => a + v, 0)
  execute $'resize {min([rows, &lines - 4])}'
  normal! gg
  cursor(line('$'), 1)
  startinsert
enddef

# カーソルのある話（区切りから区切りまで）を、目次に入れる。gA は初めの40文字、ga は自分で書く。
# もう入れてある話で ga を押すと、その目次を直す
# Ctrl+U（見出しの行）: ## は残して、文だけ消す。書いている時は、カーソルより前の文
export def CutKey(): string
  return getline('.') =~# '^##\+[ \t]\+[^ \t]' ? "\<Cmd>call almanote#CutHead()\<CR>" : "\<C-u>"
enddef
export def CutHead()
  const line = getline('.')
  const head = matchstr(line, '^##\+[ \t]\+')
  if head == ''
    return
  endif
  if mode() ==# 'i'
    if col('.') - 1 <= len(head)
      return
    endif
    setline('.', head .. strpart(line, col('.') - 1))
  else
    setline('.', head)
  endif
  cursor(line('.'), len(head) + 1)
enddef
# ga で書いている時の Enter: 下に次の ## を足す。空の ## で押せば、終わる
export def HeadKey(): string
  if getline('.') !~# '^##'
    return "\<CR>"
  endif
  return doc.HeadName(getline('.')) == '' ? "\<Esc>" : "\<Cmd>call almanote#HeadEnter()\<CR>"
enddef
export def HeadEnter()
  const head = matchstr(getline('.'), '^#\+') .. ' '
  const at = line('.')
  append(at, head)
  if head_row > at
    head_row += 1
  endif
  cursor(at + 1, len(head) + 1)
enddef
# 話の見出しの並びから、空の ## を消す（名前が1つも無ければ、区切りとして1つ残す）
def DropEmpty(buf: number, at: number)
  const lines = getbufline(buf, 1, '$')
  const Part = (k: number): bool => k >= 1 && k <= len(lines) && (doc.IsHead(lines[k - 1]) || lines[k - 1] !~ '[^ \t]')
  var a = at
  var b = at
  while Part(a - 1)
    a -= 1
  endwhile
  while Part(b + 1)
    b += 1
  endwhile
  var empties: list<number> = []
  var named = false
  for k in range(a, b)
    if doc.IsHead(lines[k - 1])
      if doc.HeadName(lines[k - 1]) == ''
        add(empties, k)
      else
        named = true
      endif
    endif
  endfor
  if !named && !empty(empties)
    remove(empties, 0)
  endif
  for k in reverse(empties)
    deletebufline(buf, k)
    if head_row > k
      head_row -= 1
    endif
  endfor
enddef
var HeadThen: func
var head_row = 0
def HeadDone()
  HeadThen(true)
enddef
# 「##」の日の ga / gA: この話の見出しに名前を書く。ga は見出しの右端へ行き、Enter で次の見出し。抜ければ元の所へ戻る
def HeadNames(buf: number, lines: list<string>, i: number, auto: bool)
  const s = doc.Sections(lines)[i]
  var empty_at = 0
  var last = 0
  var named = 0
  for k in range(max([s.rule, 1]), s.first - 1)
    if doc.IsHead(lines[k - 1])
      last = k
      if doc.HeadName(lines[k - 1]) == ''
        empty_at = empty_at > 0 ? empty_at : k
      else
        named += 1
      endif
    endif
  endfor
  var title = ''
  if auto
    if named > 0
      Say(T('もう名前があります。直すなら ga'))
      return
    endif
    title = doc.FirstWords(lines, s, 40)
    if title == ''
      Say(T('文字がありません。ga で書いてください'))
      return
    endif
  endif
  head_row = line('.')
  const col = col('.')
  var at = auto ? empty_at : last
  if at > 0
    var l = lines[at - 1]
    if auto
      l = matchstr(l, '^#\+') .. ' ' .. title
    elseif doc.HeadName(l) == ''
      l = matchstr(l, '^#\+') .. ' '
    endif
    setbufline(buf, at, l)
  else
    const l = '## ' .. title
    var add_lines = [l]
    var after = last
    if last == 0 && s.rule > 0
      after = s.rule
      add_lines = ['', l]
      at = s.rule + 2
    elseif last == 0
      after = s.first - 1
      add_lines = [l, '']
      at = s.first
    else
      at = last + 1
    endif
    appendbufline(buf, after, add_lines)
    if head_row > after
      head_row += len(add_lines)
    endif
  endif
  const group = at
  var enter: dict<any> = {}
  const EndNames = (typed: bool) => {
    if typed
      if get(enter, 'buffer', 0) != 0
        mapset(enter)
      else
        silent! iunmap <buffer> <CR>
      endif
      DropEmpty(buf, group)
      if bufnr() == buf
        cursor(head_row, col)
      endif
    endif
    Tidy(buf)
    Remember(buf)
    Track(buf)
    Repaint(buf)
    SaveSoon()
  }
  if auto
    EndNames(false)
    return
  endif
  cursor(at, 1)
  enter = maparg('<CR>', 'i', false, true)
  inoremap <buffer> <expr> <CR> almanote#HeadKey()
  HeadThen = EndNames
  autocmd InsertLeave <buffer> ++once timer_start(0, (_) => HeadDone())
  startinsert!
enddef
export def TocEntry(auto: bool)
  const buf = bufnr()
  const note = doc.Kind(NameOf()) == 'note'
  # 名前をつけたファイルでは、見出し（目次・本文）を足した後の形で考えて、入れる時に足す
  const View = (): list<any> => {
    const l = Lines()
    if note
      const [new, first] = doc.EnsureBody(l)
      if first > 0
        return [new, line('.') >= first ? line('.') + len(new) - len(l) : 0]
      endif
    endif
    return [l, line('.')]
  }
  var [lines, row] = View()
  const journal = doc.Parse(lines).journal
  if InToc() || journal == 0 || row <= journal
    Say(T(note ? '本文の中で使います' : 'ジャーナルの中で使います'))
    return
  endif
  var i = doc.SectionOf(lines, row)
  if i < 0
    Say(T('ここにはまだ何も書いてありません'))
    return
  endif
  if !note && doc.HeadingDay(lines)
    HeadNames(buf, lines, i, auto)
    return
  endif
  const AfterNames = () => {
    Remember(buf)
    Track(buf)
    Repaint(buf)
    SaveSoon()
  }
  if auto
    if doc.Done(lines, Growing(buf))[i]
      Say(T('もう目次に入っています。直すなら ga'))
      return
    endif
    const title = doc.FirstWords(lines, doc.Sections(lines)[i], 40)
    if title == ''
      Say(T('文字がありません。ga で書いてください'))
      return
    endif
    if note
      Put(buf, lines)
    endif
    InBlocks(buf, (l: list<string>): list<string> => doc.AddEntry(l, i, title, Growing(buf)))
    AfterNames()
    return
  endif
  const names = doc.Entries2(lines, i)->mapnew((_, at) => strpart(lines[at - 1], doc.Item(lines[at - 1])[1]))
  const head = lines[doc.Sections(lines)[i].first - 1]
  NamesWindow(names, (got: list<string>) => {
    if got == names || bufnr() != buf
      redraw
      return
    endif
    # 書いている間に、外から中身が変わっていたら、場所を探し直す
    const [now, at] = View()
    const j = doc.SectionOf(now, at)
    if j < 0 || now[doc.Sections(now)[j].first - 1] !=# head
      Say(T('中身が変わりました。もう一度押してください'))
      return
    endif
    if note
      Put(buf, now)
    endif
    InBlocks(buf, (l: list<string>): list<string> => doc.SetNames(l, j, got, Growing(buf)))
    AfterNames()
    redraw
  })
enddef
# 普段は、まだ目次に入れていない次（前）の話の頭へ。
# 選んでいる時（ビジュアルモード）は、} で区切り（---）の中の一番最後の字へ、{ で一番最初の字へ。そこにいれば次（前）の区切り
export def Para(d: number)
  if InToc()
    return
  endif
  if mode() ==# 'n'
    if doc.Parse(Lines()).journal == 0
      return
    endif
    const done = doc.Done(Lines(), Growing(bufnr()))
    var heads = filter(mapnew(doc.Sections(Lines()), (_, s) => s.first), (k, _) => !done[k])
    var next = filter(copy(heads), (_, l) => d > 0 ? l > line('.') : l < line('.'))
    if empty(next)
      Say(T(empty(heads) ? '全部入っています' : d > 0 ? 'この先は全部入っています' : 'この前は全部入っています'))
      return
    endif
    if d < 0
      reverse(next)
    endif
    const to = next[min([v:count1, len(next)]) - 1]
    normal! m'
    Goto(to)
    return
  endif
  var [row, col] = [line('.'), col('.') - 1]
  const all = d > 0 ? doc.Ends(Lines()) : doc.Topics(Lines())
  var moved = false
  for _ in range(v:count1)
    var at: list<number> = []
    for r in all
      if d > 0
        const c = max([0, len(getline(r)) - len(matchstr(getline(r), '.$'))])
        if r > row || (r == row && c > col)
          at = [r, c]
          break
        endif
      elseif r < row || (r == row && col > 0)
        at = [r, 0]
      endif
    endfor
    if empty(at)
      break
    endif
    [row, col] = at
    moved = true
  endfor
  if moved
    normal! m'
    cursor(row, col + 1)
  endif
enddef
# Ctrl+J: どこにいても、今日の一番下で書く。もう一番下で書いていれば、区切りを入れる
export def Bottom()
  const day = NameOf() ==# (writing ==# '' ? doc.Today() : writing) # 0時を過ぎても、区切るまでは書いている日
  if day && !InToc() && mode() ==# 'i'
    const [row, col] = Cur()
    if !doc.Text(strpart(getline(row), col) .. join(getline(row + 1, '$'), ''))
      Rule()
      return
    endif
  endif
  if !day
    Today()
    return
  endif
  Leave()
  if Valid()
    CloseScreen(InToc() ? S.left : win_getid())
  endif
  if doc.Parse(Lines()).journal == 0
    Say(printf(T('「%s」がありません'), conf.Head(doc.JOURNAL)))
    return
  endif
  WriteAtEnd()
enddef

# ---------------------------------------------------------------- 貼る
def CanAttach(): bool
  const d = doc.Parse(Lines())
  return !InToc() && line('.') > (d.journal > 0 ? d.journal : doc.Head(d.lines)[1])
enddef
def PutLines(new0: list<string>)
  const row = line('.')
  const blank = !doc.Text(getline('.'))
  var new = mode() ==# 'i' ? new0 + [''] : copy(new0)
  const at = blank ? row : row + 1
  # かたまりの間は、空行を1つ（下の文とはくっつける）。添付を続けて入れる時は、その間も
  var i = len(new) - 1
  while i >= 1
    if stridx(new[i], 'attachments/') >= 0 && stridx(new[i - 1], 'attachments/') >= 0
      insert(new, '', i)
    endif
    i -= 1
  endwhile
  const above = at >= 2 ? getline(at - 1) : ''
  if above =~ '\S' && above !~ '^# ' && above !~ '^\s*[-*+] ' && !doc.IsMark(above)
    insert(new, '', 0)
  endif
  Splice(bufnr(), at, blank ? 1 : 0, new)
  Goto(at - 1 + len(new))
enddef
var wait_id = 900000
def Wait(lnum: number, col: number, length: number, text: string): number
  wait_id += 1
  prop_add(lnum, col, {type: 'alma_mark', id: wait_id, length: length})
  prop_add(lnum, 0, {type: 'alma_wait', text: text, text_align: 'after'})
  return wait_id
enddef
# 待っていた所の [行, 桁, 文字]。無くなっていれば []
def Found(buf: number, id: number): list<any>
  if !bufloaded(buf)
    return []
  endif
  const p = prop_list(1, {bufnr: buf, end_lnum: -1, ids: [id], types: ['alma_mark']})
  prop_remove({id: id, type: 'alma_mark', both: true, bufnr: buf, all: true})
  if empty(p)
    return []
  endif
  prop_remove({type: 'alma_wait', bufnr: buf}, p[0].lnum)
  return [p[0].lnum, p[0].col - 1, strpart(getbufline(buf, p[0].lnum)[0], p[0].col - 1, p[0].length)]
enddef
def Done(buf: number)
  After(buf)
  SaveSoon()
enddef
# 画像の URL: まず URL の行を入れて、取ってこられたら画像に差し替える
def PutUrl(url: string)
  const buf = bufnr()
  const at = line('.')
  PutLines([url])
  const l = getline(at) ==# url ? at : at + 1
  const id = Wait(l, 1, len(url), T(' 画像を取ってきています…'))
  web.Image(dir, url, (img) => {
    const f = Found(buf, id)
    if img == ''
      Warn(T('画像を取ってこられませんでした') .. T('。URL のまま残しました'))
    elseif !empty(f) && getbufline(buf, f[0])[0] ==# url
      setbufline(buf, f[0], img)
      Done(buf)
    endif
  })
enddef
# ページの URL: まず URL を入れて、取ってこられたらタイトルのリンクに変える。空の行なら、サムネイルも付ける
def PutPage(url: string)
  const buf = bufnr()
  var [row, col] = Cur()
  const line = getline('.')
  const alone = !doc.Text(line)
  const insert = mode() ==# 'i'
  if !insert && line != ''
    col += len(matchstr(strpart(line, col), '^.'))
  endif
  setline(row, strpart(line, 0, col) .. url .. strpart(line, col))
  Goto(row, col + len(url) - (insert ? 0 : 1))
  const id = Wait(row, col + 1, len(url), T(' タイトルを取ってきています…'))
  web.Get(url, (p) => {
    const f = Found(buf, id)
    # 待つ間に消したり直したりしていたら、触らない
    if empty(f) || f[2] !=# url
      return
    endif
    if has_key(p, 'picture') && alone
      web.Image(dir, url, (img) => {
        const at = bufloaded(buf) ? index(Lines(buf), url) : -1
        if img != '' && at >= 0
          setbufline(buf, at + 1, img)
          Done(buf)
        endif
      })
      return
    endif
    if get(p, 'title', '') == ''
      Say(T('タイトルを取ってこられませんでした。URL のまま残しました'))
      return
    endif
    const link = web.Link(p.title, url)
    const [r, c, _] = f
    const now = getbufline(buf, r)[0]
    var cursors: list<list<number>> = []
    for w in win_findbuf(buf)
      const q = getcurpos(w)
      if q[1] == r && q[2] - 1 > c
        add(cursors, [w, q[2] - 1 >= c + len(url) ? q[2] + len(link) - len(url) : c + 1])
      endif
    endfor
    setbufline(buf, r, strpart(now, 0, c) .. link .. strpart(now, c + len(url)))
    for [w, k] in cursors # 書いている所を、リンクの長さの分ずらす
      win_execute(w, printf('call cursor(%d, %d)', r, k))
    endfor
    Done(buf)
    if alone && p.image != ''
      web.Image(dir, p.image, (img) => {
        const at = bufloaded(buf) ? index(Lines(buf), link) : -1
        if img != '' && at >= 0
          appendbufline(buf, at, substitute(img, '^!\[\]', '![サムネイル]', ''))
          Done(buf)
        endif
      })
    endif
  })
enddef
def PasteUrl(text: string): bool
  if !CanAttach()
    return false
  endif
  if web.ImageUrl(text) != ''
    PutUrl(web.ImageUrl(text))
    return true
  elseif conf.conf.links && web.Url(text) != ''
    PutPage(web.Url(text))
    return true
  endif
  return false
enddef
# 文字をカーソルの所に、そのまま入れる（句読点や改行は足さない）
def PutText(text0: string)
  const text = substitute(text0, "\r\n\\?", "\n", 'g')
  var [row, col] = Cur()
  const insert = mode() ==# 'i'
  const line = getline('.')
  if !insert && line != ''
    col += len(matchstr(strpart(line, col), '^.'))
  endif
  const before = strpart(line, 0, col)
  const after = strpart(line, col)
  const Insert = (count: number, new: list<string>) => {
    var l = copy(new)
    const tail = len(l[-1]) + (len(l) == 1 ? col : 0)
    l[0] = before .. l[0]
    l[-1] ..= after
    Splice(bufnr(), row, count, l)
    Goto(row + len(l) - 1, max([0, tail - (insert ? 0 : 1)]))
  }
  const old = split(text, "\n", 1)
  Insert(1, old)
enddef
# Ctrl+V: 画像・ファイル・URL は添付、文字はそのまま貼る
export def Paste()
  if CanAttach()
    try
      const new = web.Clipboard(dir)
      if !empty(new)
        PutLines(new)
        return
      endif
    catch
      Warn(v:exception)
      return
    endtry
  endif
  const text = web.Text()
  if text == ''
    Say(T('貼れるもの（画像・ファイル・文字）がありません'))
  elseif !PasteUrl(text)
    PutText(text)
  endif
enddef
# 端末に貼られた文字（ファイルを落とした時も、その場所が文字で来る）
export def Pasted()
  var text = ''
  while true
    const c = getcharstr()
    if c ==# "\<PasteEnd>"
      break
    endif
    text ..= c ==# "\r" ? "\n" : c
  endwhile
  if CanAttach()
    const files = web.Paths(text)
    if !empty(files)
      PutLines(web.AddFiles(dir, files))
      return
    endif
  endif
  if text != '' && !PasteUrl(text)
    PutText(text)
  endif
enddef

# ---------------------------------------------------------------- 日の行をコピーして、週・月・年・index に貼るとリンクになる
var yanked: dict<any> = {}
def OnYank()
  const e = v:event
  yanked = {}
  const buf = bufnr()
  if e.operator !=# 'y' || e.regtype !=# 'V' || doc.Kind(NameOf()) != 'day'
    return
  endif
  var i = 0
  for l in e.regcontents
    if doc.Text(l) && !doc.IsMark(l)
      wait_id += 1
      prop_add(line("'[") + i, 1, {type: 'alma_mark', id: wait_id, length: len(l)})
      yanked = {buf: buf, name: NameOf(), id: wait_id, line: l, text: join(e.regcontents, "\n")}
      return
    endif
    i += 1
  endfor
enddef
def CanLink(): bool
  return !empty(yanked) && bufloaded(yanked.buf) && trim(getreg(v:register) ?? getreg('0')) ==# trim(yanked.text)
enddef
export def PasteLink(above: bool)
  const y = yanked
  const p = prop_list(1, {bufnr: y.buf, end_lnum: -1, ids: [y.id], types: ['alma_mark']})
  if empty(p) || getbufline(y.buf, p[0].lnum)[0] !=# y.line
    Say(T('コピー元の行が変わっています。もう一度コピーしてください'))
    return
  endif
  const it = doc.Item(y.line)
  var title = y.line
  var id = ''
  if !empty(it)
    id = string(it[0])
    title = strpart(title, it[1])
  else
    const [new, a] = doc.Anchor(Lines(y.buf), p[0].lnum)
    id = a
    Put(y.buf, new)
    Render(y.buf)
    Save(y.buf)
  endif
  title = substitute(title, '^\s*#\+\s\+', '', '')
  title = substitute(title, '^\s*[-*]\s\+', '', '')
  title = trim(substitute(substitute(title, '\[\([^\]]*\)\]([^)]*)', '\1', 'g'), '[\[\]]', '', 'g'))
  if strchars(title) > 60
    title = strcharpart(title, 0, 60) .. '…'
  endif
  const at = above ? line('.') - 1 : line('.')
  append(at, printf('- [%s](%s.md#%s)', title, y.name, id))
  Goto(at + 1, 3)
enddef

# ---------------------------------------------------------------- 探す
export def Search()
  SaveAll()
  if empty(Names_())
    Say(T('まだ何も書いてありません'))
    return
  endif
  const Jump = (it: dict<any>, words: list<string>) => {
    Leave()
    Single()
    OpenName(it.name)
    Plain()
    # 開いた時に一番上の行が揃えられて、ずれることがある
    var at = 0
    var i = 0
    for l in Lines()
      i += 1
      if l ==# it.raw && (at == 0 || abs(i - it.lnum) < abs(at - it.lnum))
        at = i
      endif
    endfor
    at = at > 0 ? at : min([it.lnum, line('$')])
    # 当たった言葉の上へ
    const x = doc.Item(getline(at))
    const from = empty(x) ? 0 : x[1]
    const hit = empty(words) ? -1 : stridx(tolower(getline(at)), words[0], from)
    Goto(at, hit < 0 ? from : hit)
    normal! zz
  }
  pick.Open({title: T('検索'), enter: T('そこへ飛ぶ'), tab: T('目次'), items: pick.Lines(dir, Names_()), again: true, keep: 'gs', Render: Decorate, Choose: Jump,
    Other: () => ({title: T('目次を検索'), enter: T('本文へ飛ぶ'), tab: T('本文'), items: pick.Toc(dir, Names_()), Render: Decorate, Choose: Jump})})
enddef
# 日のファイルの、その行に飛び先の目印を付ける。返すのは目印の名前（r1 など）。行が無くなっていれば ''
def AnchorLine(name: string, lnum: number, raw: string): string
  const p = Path(name)
  const buf = bufnr('^' .. escape(p, '.*[]^$~\') .. '$')
  const open = buf > 0 && has_key(st, buf) && bufloaded(buf)
  const e = open ? [] : doc.Entries(doc.Raw(p))
  const lines = open ? Lines(buf) : doc.Texts(e)
  var at = 0
  for i in doc.Span(1, len(lines))
    if lines[i - 1] ==# raw && (at == 0 || abs(i - lnum) < abs(at - lnum))
      at = i
    endif
  endfor
  if at == 0
    return ''
  endif
  # 飛び先は、選んだ行のある話（---）の一番上
  const top = doc.SectionTop(lines, at)
  const [new, id] = doc.Anchor(lines, top > 0 ? top : at)
  if open
    Put(buf, new)
    After(buf)
    Save(buf)
  else
    doc.Write(p, doc.Join(doc.Update(e, new, doc.Now(), {})))
  endif
  return id
enddef
# カーソルの下（空の行ならそこ）に、リンクの行を入れる
def PutLink(buf: number, link0: string)
  var row = line('.')
  var link = link0
  const d = doc.Parse(Lines())
  const line = getline('.')
  const here = row
  if doc.Kind(NameOf()) == 'day'
    const x = doc.Item(line)
    if !empty(x)
      link = doc.Prefix(x[0], x[2]) .. link
    elseif d.journal > 0 && row < d.journal
      row = d.journal
    endif
  else
    row = max([row, doc.Head(d.lines)[1]])
    const b = doc.Bullet(line)
    link = (empty(b) ? '' : b[1]) .. '- ' .. link
  endif
  # 空の行（空の箇条書き）にいたら、その行に入れる
  const b = doc.Bullet(line)
  const empty_ = row == here && !doc.Text(strpart(line, empty(b) ? 0 : b[0]))
  const at = empty_ ? row : row + 1
  # 上に文か区切りがあれば、空行を入れる。見出し・目印・箇条書きの後と、箇条書きのリンクには足さない
  const above = at >= 2 ? getline(at - 1) : ''
  const gap = at - 1 > doc.Head(d.lines)[1] && doc.Text(above) && above !~ '^# \|^\s*[-*+] \|^<a id="r\?\d\+"></a>$' && link !~ '^\s*[-*+] '
  Splice(buf, at, empty_ ? 1 : 0, gap ? ['', link] : [link])
  After(buf)
  Goto(at + (gap ? 1 : 0), match(link, '\[[^\[]*$') + 1)
  SaveSoon()
enddef
# gr: ジャーナルの行（Tab で目次）を探して、カーソルの下にリンクを入れる
export def LinkBlock()
  const buf = bufnr()
  if NameOf() == ''
    Say(T('almanote のファイルで使います'))
    return
  endif
  SaveAll()
  const list = pick.Journal(dir, Names_())
  if empty(list)
    Say(T('ジャーナルにまだ何も書いてありません'))
    return
  endif
  const Put_ = (it: dict<any>, _: list<string>) => {
    var id = string(get(it, 'block', 0))
    var label = get(it, 'title', it.label)
    if has_key(it, 'slug')
      PutLink(buf, printf('[%s](%s.md#%s)', label, it.name, it.slug))
      return
    endif
    if has_key(it, 'line')
      id = AnchorLine(it.name, it.line, it.raw)
      if id == ''
        Say(T('中身が変わりました。もう一度押してください'))
        return
      endif
      label = printf('%s(%s)', it.name, id[1 :])
    endif
    var link = printf('[%s](%s.md#%s)', label, it.name, id)
    PutLink(buf, link)
  }
  pick.Open({title: T('リンク'), enter: T('下に入れる'), tab: T('目次'), items: list, keep: 'gr', Render: Decorate, Choose: Put_,
    Other: () => ({title: T('目次を引用'), enter: T('下に入れる'), tab: T('行'), items: pick.Toc(dir, Names_()), Render: Decorate, Choose: Put_})})
enddef

# ---------------------------------------------------------------- リンク
# gn で作るファイルの一番上に書く、作った所へのリンク。日ならカーソルのブロックへ（目印が無ければ付ける）
def BackLink(buf: number, link: string): string
  const name = NameOf(buf)
  if doc.Kind(name) == 'day'
    const lines = Lines(buf)
    const start = index(lines, doc.JOURNAL)
    for i in doc.Span(start + 2, len(lines))
      if start >= 0 && stridx(lines[i - 1], link) >= 0
        const top = doc.SectionTop(lines, i)
        const [new, id] = doc.Anchor(lines, top > 0 ? top : i)
        const row = line('.')
        const col = col('.')
        Put(buf, new)
        cursor(row + (len(new) > len(lines) && (top > 0 ? top : i) <= row ? 1 : 0), col)
        return printf('[%s(%s)](%s.md#%s)', name, id[1 :], name, id)
      endif
    endfor
    return printf('[%s](%s.md)', name, name)
  endif
  return printf('[%s](%s.md)', doc.Kind(name) == 'note' ? doc.NoteTitle(name, Lines(buf)) : doc.Label(name), name)
enddef
# gn: 名前を聞かずにファイルを作って、カーソルの下にリンクを入れる
export def NewNote()
  const buf = bufnr()
  if NameOf() == ''
    Say(T('almanote のファイルで使います'))
    return
  endif
  const stem = strftime('%Y%m%d%H%M%S')
  var name = stem
  var n = 1
  while getftype(Path(name)) != ''
    n += 1
    name = stem .. '-' .. n
  endwhile
  const link = printf('[%s](%s.md)', name, name)
  PutLink(buf, link)
  doc.Write(Path(name), ['# ' .. name, '', BackLink(buf, link), ''])
  Save(buf)
enddef
# 名前を聞く。やめたら ''
def Ask(prompt: string, now: string): string
  var got = ''
  try
    got = input(prompt, doc.Untitled(now) ? '' : now)
  catch /^Vim:Interrupt$/
  endtry
  if conf.conf.ime
    ImeOff()
  endif
  redraw
  return doc.PlainTitle(substitute(got, '[\r\n]\+', ' ', 'g'))
enddef
# gn で作ったファイル file の名前を変える。「# 名前」と、前の名前のままのリンク。ファイル名は変えない
def Retitle(file: string, new: string)
  SaveAll()
  if !filereadable(Path(file))
    Say(printf(T('%s がありません'), file .. '.md'))
    return
  endif
  const old = doc.NoteTitle(file, doc.RawFile(Path(file)))
  if new ==# old
    return
  endif
  for n in Names_()
    const p = Path(n)
    const lines = doc.RawFile(p)
    const out = doc.Retitled(lines, file, old, new, n ==# file)
    if out != lines
      doc.Write(p, out)
    endif
  endfor
  for b in keys(st)
    if bufloaded(str2nr(b))
      Sync(str2nr(b))
    endif
  endfor
enddef
# 引用の元（file の見出し slug か、番号の目次の行）の名前を new にする
def RenameSource(file: string, anchor: string, label: string, new: string)
  const p = Path(file)
  const b = bufnr('^' .. escape(p, '.*[]^$~\') .. '$')
  const open = b > 0 && has_key(st, b) && bufloaded(b)
  const e = open ? [] : doc.Entries(doc.Raw(p))
  const lines = open ? Lines(b) : doc.Texts(e)
  var out = copy(lines)
  var row = 0
  if anchor =~ '^\d\+$'
    for it in doc.Parse(lines).items
      const l = lines[it.lnum - 1]
      const len = doc.Item(l)[1]
      if it.id == str2nr(anchor) && (row == 0 || doc.PlainTitle(strpart(l, len)) ==# label)
        row = it.lnum
        out = copy(lines)
        out[row - 1] = strpart(l, 0, len) .. new
      endif
    endfor
  else
    for a in doc.Anchors(lines)
      if a.slug ==# anchor
        row = a.row
        out[row - 1] = matchstr(lines[row - 1], '^#\+') .. ' ' .. new
      endif
    endfor
  endif
  if row == 0
    return
  endif
  if doc.Headed(out)
    out = doc.HeadingToc(out)
  endif
  if open
    Put(b, out)
    st[b].heads = Titles(out)
    After(b)
    Save(b)
  else
    doc.Write(p, doc.Join(doc.Update(e, out, doc.Now(), {})))
    FollowHeads(file, doc.Anchors(lines), doc.Anchors(out))
    FollowTexts(file, TocTexts(lines), TocTexts(out))
  endif
enddef

# カーソルのリンクか目次の文。to は、名前をつけたファイルへのリンクならその名前
def Renaming(): dict<any>
  const line = getline('.')
  const col = col('.') - 1
  const it = doc.Item(line)
  var all: list<list<any>> = []
  var hit: list<any> = []
  var at = 0
  while true
    const [s, a, e] = matchstrpos(line, '\[[^\]]*\]([^)]*)', at)
    if a < 0
      break
    endif
    at = e
    if (!empty(it) && a < it[1]) || (a > 0 && line[a - 1] == '!')
      continue
    endif
    add(all, [s, a, e])
    if col >= a && col < e
      hit = [s, a, e]
    endif
  endwhile
  if empty(hit) && empty(it) && len(all) == 1
    hit = all[0]
  endif
  if !empty(hit)
    const [s, a, e] = hit
    const m = matchlist(s, '^\[\([^\]]*\)\]\(([^)]*)\)$')
    const to = empty(it) || a >= it[1] ? matchstr(m[2], '\C^(\zs[^#)]*\ze\.md[#r0-9]*)$') : ''
    return {row: line('.'), line: line, name: m[1], to: empty(it) ? to : '', url: m[2][1 : -2], head: strpart(line, 0, a) .. '[', tail: ']' .. m[2] .. strpart(line, e)}
  elseif !empty(it) && doc.Text(strpart(line, it[1]))
    return {row: line('.'), line: line, name: strpart(line, it[1]), to: '', head: strpart(line, 0, it[1]), tail: ''}
  endif
  return {}
enddef
def OnLink(): bool
  const line = getline('.')
  var at = 0
  while true
    const [_, a, e] = matchstrpos(line, '\[[^\]]*\]([^)]*)', at)
    if a < 0
      return !empty(doc.Item(line))
    elseif col('.') - 1 >= a && col('.') - 1 < e
      return true
    endif
    at = e
  endwhile
  return false
enddef
# gy: そこの表示名だけを直す。gY（source）: 元の名前も直す。目次の行は、どちらも見出しを直す。
# gn で作ったファイルの「# 名前」の上では、そのファイルの名前
export def Rename(source = false)
  const buf = bufnr()
  const here = NameOf()
  # gn で作ったファイルの、リンクでも目次の行でもない所では、そのファイルの名前
  if doc.Kind(here) == 'note' && !OnLink()
    const got = Ask(T('名前: '), doc.NoteTitle(here, Lines()))
    if got != ''
      Retitle(here, got)
    endif
    return
  endif
  const x = Renaming()
  if empty(x)
    Say(T('リンクの上で使います'))
    return
  endif
  const name = Ask(source ? T('名前（元も変える）: ') : T('表示名: '), x.name)
  if name == ''
    return
  endif
  if getbufline(buf, x.row)[0] !=# x.line
    Say(T('中身が変わりました。もう一度押してください'))
    return
  endif
  # 目次の行で直す時は、見出しの方を直す（目次は写し直される）
  if x.line =~# '^\s*- \[.*\](#[^)]*)\s*$' && doc.Headed(Lines(buf))
    const url = matchstr(doc.WithUrl(Lines(buf), x.row), '(#\zs[^)]*\ze)\s*$')
    for a in doc.Anchors(Lines(buf))
      if a.slug ==# url
        setbufline(buf, a.row, matchstr(getbufline(buf, a.row)[0], '^#\+') .. ' ' .. name)
        Tidy(buf)
        After(buf)
        SaveSoon()
        return
      endif
    endfor
  endif
  setbufline(buf, x.row, x.head .. name .. x.tail)
  After(buf)
  Save(buf)
  const url = get(x, 'url', '')
  if !source || url == ''
    return
  endif
  const m = matchlist(url, '^\([^#:]*\)\.md#\(.\+\)$')
  const file = empty(m) ? matchstr(url, '^[^#:]*\ze\.md$') : m[1]
  const anchor = empty(m) ? '' : m[2]
  if file == ''
    return
  endif
  if doc.Kind(file) == 'note' && anchor == ''
    Retitle(file, name)
  elseif anchor != '' && anchor[0] != 'r' && filereadable(Path(file))
    RenameSource(file, anchor, x.name, name)
  endif
enddef
# { lnum, col（カーソルを置く所）, to, s, e }
def Links(): list<dict<any>>
  var out: list<dict<any>> = []
  const lines = Lines()
  var i = 0
  for l in lines
    i += 1
    if InToc() && l ==# doc.JOURNAL
      break
    endif
    if stridx(l, '](') < 0
      continue
    endif
    const it = doc.Item(l)
    var at = 0
    while true
      const [s, a, e] = matchstrpos(l, '\[[^\]]*\]([^)]*)', at)
      if a < 0
        break
      endif
      const to = matchstr(s, '](\zs[^)]*\ze)$')
      if !empty(it) && a < it[1]
        add(out, {lnum: i, col: min([it[1], len(l) - 1]), to: to, s: 0, e: len(l) + 1})
      else
        add(out, {lnum: i, col: a + 1, to: to, s: a, e: e})
      endif
      at = e
    endwhile
  endfor
  return out
enddef
export def NextLink(d: number)
  if Valid() && (S.kind == 'toc' || win_getid() == S.right)
    Step(d)
    return
  endif
  const [row, col] = Cur()
  const all = Links()
  if empty(all)
    return
  endif
  var hit = d > 0 ? filter(copy(all), (_, l) => l.lnum > row || (l.lnum == row && l.col > col)) : reverse(filter(copy(all), (_, l) => l.lnum < row || (l.lnum == row && l.col < col)))
  # 目次の行では、行の途中にいても一つ前の行へ
  if d < 0 && !empty(hit) && hit[0].lnum == row && hit[0].s == 0
    hit = filter(hit, (_, l) => l.lnum < row) ?? hit
  endif
  if empty(hit) # 端では止まる（反対の端へ回らない）
    return
  endif
  const to = hit[0]
  normal! m'
  Goto(to.lnum, to.col)
enddef
def Outside(target: string)
  const cmd = has('mac') ? ['open'] : has('win32') ? ['rundll32', 'url.dll,FileProtocolHandler'] : ['xdg-open']
  if !executable(cmd[0])
    Say(cmd[0] .. ': ' .. target)
    return
  endif
  job_start(cmd + [target], {stoponexit: '', in_io: 'null', out_io: 'null', err_io: 'null'})
enddef
def Hit(): dict<any>
  const [row, col] = Cur()
  var hit: dict<any> = {}
  for l in Links()
    # リンクの上にいなくても、その行にリンクがあれば開く
    if l.lnum == row && (empty(hit) || (col >= l.s && col < l.e))
      hit = l
    endif
  endfor
  return hit
enddef
# Enter: リンクを開く
export def Follow()
  const row = line('.')
  var hit = Hit()
  if empty(hit)
    # 一番上の行（YAML・名前）では、親へのリンクを開く
    const top = doc.Head(Lines())[1]
    for l in Links()
      if row <= top && l.lnum == top
        hit = l
      endif
    endfor
  endif
  if empty(hit)
    # 左で本文を見ていたら、目次に戻る。そこから来たのでなければ、右へ戻る
    const d = doc.Parse(Lines())
    if Valid() && S.kind == 'up' && win_getid() == S.left && d.journal > 0 && row >= d.journal && S.back > 0
      Goto(S.back)
      S.back = 0
    elseif Valid() && win_getid() == S.left
      win_gotoid(S.right)
    else
      normal! +
    endif
    return
  endif
  const to = hit.to == '#' ? '#' .. matchstr(doc.WithUrl(Lines(), row), '(#\zs[^)]*\ze)$') : hit.to
  normal! m'
  if (to !~ '^\a\+://' && to =~ '\.md\%($\|#\)') || to =~ '#r\?\d\+$'
    Leave()
  endif
  if Valid() && S.kind == 'up' && win_getid() == S.right && to ==# S.child .. '.md'
    win_gotoid(S.left) # もう左に出ている
    return
  endif
  const m = matchlist(to, '^\(.\{-}\)#\(r\?\d\+\)$')
  const label = matchstr(strpart(getline('.'), max([get(hit, 's', 1) - 1, 0])), '\[\zs[^\]]*\ze\]')
  const h = matchlist(to, '^\([^#:]*\)#\(.\+\)$')
  if empty(m) && !empty(h) && (h[1] == '' || h[1] =~ '\.md$') # 見出しへのリンク（「##」の日の目次）
    if h[1] != ''
      const n = matchstr(h[1], '^.*\ze\.md$')
      if !filereadable(Path(n))
        Say(printf(T('%s がありません'), h[1]))
        return
      endif
      Save(bufnr())
      OpenName(n)
      Plain()
    endif
    for a in doc.Anchors(Lines())
      if a.slug ==# h[2]
        Goto(a.row)
        normal! zt
        return
      endif
    endfor
    Say(T('本文のその場所が見つかりません'))
    return
  endif
  if !empty(m)
    if Valid() && win_getid() == S.right
      win_gotoid(S.left)
    endif
    if m[1] != ''
      const n = matchstr(m[1], '^.*\ze\.md$')
      if n == '' || !filereadable(Path(n))
        Say(printf(T('%s がありません'), m[1]))
        return
      endif
      Save(bufnr())
      OpenName(n)
      Plain()
      if Valid()
        S.child = n
      endif
    endif
    # 目次の番号は、その話の一番上へ
    var at = m[2] =~ '^\d' ? doc.TocPlace(Lines(), str2nr(m[2]), label, m[1] == '' ? row : 0) : 0
    if at == 0
      at = doc.Target(Lines(), m[2])
    endif
    if at == 0
      Say(T('本文のその場所が見つかりません'))
      return
    endif
    if Valid()
      S.back = m[1] == '' ? row : 0
    endif
    Goto(at)
    normal! zt
  elseif to =~ '^\a\+://'
    Outside(to)
  elseif to !~ '\.md$'
    if filereadable(dir .. '/' .. to)
      Outside(dir .. '/' .. to)
    else
      Say(printf(T('%s がありません'), to))
    endif
  else
    Save(bufnr())
    const n = matchstr(to, '^.*\ze\.md$')
    if doc.Kind(n) != ''
      const from = NameOf()
      if Valid()
        if S.kind == 'up' && n ==# NameOf(S.buf)
          win_gotoid(S.right) # もう右に出ている
          return
        endif
        if S.kind == 'toc' || win_getid() == S.right
          CloseScreen(win_getid())
        endif
      endif
      OpenName(n)
      GotoSection(from)
    else
      execute 'silent hide noswapfile edit' fnameescape(simplify(dir .. '/' .. to))
    endif
    if !Valid()
      Plain()
    endif
  endif
enddef
# gM: いつものアプリで開く。カーソルの行にリンクがあればそれを、無ければ今の md を
export def Media()
  const hit = Hit()
  SaveAll() # 外のアプリで、今の中身が見えるように
  var to = empty(hit) || hit.to =~ '^#' ? NameOf() .. '.md' : hit.to
  if to !~ '^\a\+://'
    to = substitute(to, '#r\?\d\+$', '', '')
    if !filereadable(dir .. '/' .. to)
      Say(printf(T('%s がまだありません'), to))
      return
    endif
    to = dir .. '/' .. to
  endif
  Outside(to)
enddef

# ---------------------------------------------------------------- 設定
def RepaintAll()
  for w in getwininfo()
    if has_key(st, w.bufnr)
      Render(w.bufnr)
    endif
  endfor
  if Valid() && S.kind == 'toc' && S.id > 0
    FoldJournal()
    ShowChunk(S.id)
  endif
enddef
def Changed_(key: string)
  if key == 'colors'
    conf.Colors()
  elseif key == 'left'
    SetWidth()
  elseif key == 'lang'
    g:almanote_lang = conf.conf.lang
    for b in keys(st)
      setbufvar(str2nr(b), '&syntax', 'almanote')
    endfor
    redrawstatus!
  endif
  RepaintAll()
enddef
export def Settings()
  SaveAll()
  pick.Settings(dir, Changed_, () => {
    if Valid()
      CloseScreen()
    endif
    if ChooseDir()
      Say(T('vault を変えました。almanote を開き直すと、そこに書くようになります'))
    endif
  })
enddef

# ---------------------------------------------------------------- カーソル
# 一番下で書いている時、その行が画面の下に張り付かないように、少し持ち上げる
def Lift()
  if mode() !=# 'i' || line('w$') < line('$')
    return
  endif
  const target = max([1, float2nr(ceil(winheight(0) * conf.conf.write_at))])
  const pos = getcurpos()
  for _ in range(200)
    const at = winline()
    if at <= target || line('w0') >= line('.')
      break
    endif
    execute "normal! \<C-E>"
    if winline() >= at
      break
    endif
  endfor
  if getcurpos() != pos
    setpos('.', pos)
  endif
enddef
export def Moved()
  const buf = bufnr()
  if has_key(st, buf) && mode() =~# '^i'
    ShowUrl(buf)
  endif
  if busy || !has_key(st, buf)
    return
  endif
  const win = win_getid()
  var [row, col] = Cur()
  if doc.IsMark(getline('.'))
    # 隠れている目印の行には止まらない
    var d = row < get(last_row, win, 0) && row > 1 ? -1 : 1
    if d > 0 && row == line('$')
      d = -1
    endif
    while row + d >= 1 && row + d <= line('$') && doc.IsMark(getline(row))
      row += d
    endwhile
    Goto(row, col)
  elseif InToc()
    const d = doc.Parse(Lines())
    if d.journal > 0 && row >= d.journal
      row = empty(d.items) ? d.toc : d.items[-1].lnum
      Goto(row, col)
    endif
    const it = doc.Item(getline(row))
    if !empty(it)
      if col < it[1]
        Goto(row, it[1])
      endif
      if it[0] != S.id && row != get(last_row, win, 0)
        ShowChunk(it[0])
      endif
    endif
  endif
  if Valid() && S.kind == 'toc' && win == S.left
    # 左で読み進めたら、右の目次もそのブロックへ
    row = line('.')
    var id = 0
    for m in doc.Parse(Lines()).marks
      if m.lnum <= row
        id = m.id
      endif
    endfor
    if id > 0
      Look(id, 0, 0, row)
    endif
  endif
  if Valid() && S.kind == 'up' && win == S.right
    const n = SectionAt(buf, row)
    if n != ''
      ShowChild(n)
    endif
  endif
  last_row[win] = row
  Lift()
enddef

# ---------------------------------------------------------------- 用意
# 場合によって働きの変わるキー。何もしない時は、元のキーのまま
const BOX = '^\s*- \[[ xX]\]'
# チェックの付け外し（- [ ] ↔ - [x]）
export def Check()
  const line = getline('.')
  const head = matchstr(line, BOX)
  if head != ''
    setline('.', strpart(head, 0, len(head) - 2) .. (head[-2] == ' ' ? 'x' : ' ') .. ']' .. strpart(line, len(head)))
  endif
enddef
# gc: 行をチェックボックスにする。選んだ行が全部そうなら、ふつうの箇条書きに戻す。見出し・区切り・目次の行は変えない
export def Box(visual = false)
  var [a, b] = [line('.'), visual ? line('v') : line('.')]
  if visual
    execute "normal! \<Esc>"
  endif
  if a > b
    [a, b] = [b, a]
  endif
  const old = getline(a, b)
  const Skip = (l: string): bool => l =~# '^#\|^---\|^<a id' || !empty(doc.Item(l)) || (a != b && trim(l) == '')
  const add = indexof(old, (_, l) => !Skip(l) && l !~# BOX) >= 0
  const [row, col] = Cur()
  const before = len(getline(row))
  var new = copy(old)
  for i in range(len(new))
    const l = new[i]
    if Skip(l)
      continue
    elseif !add
      new[i] = substitute(l, '^\(\s*\)- \[[ xX]\] \?', '\1- ', '')
    elseif l !~# BOX
      const ind = matchstr(l, '^\s*')
      new[i] = ind .. '- [ ] ' .. substitute(strpart(l, len(ind)), '^- \|^-$', '', '')
    endif
  endfor
  if new == old
    return
  endif
  setline(a, new)
  cursor(row, max([0, col + len(getline(row)) - before]) + 1)
  if a == b && getline(row) =~# BOX .. ' $'
    startinsert!
  endif
enddef
# gb: カーソルのあるブロック（区切りから区切りまで。見出しでも切れる）をコピーする。区切りと隠れた目印は除く
export def CopyBlock()
  const lines = getline(1, '$')
  const row = line('.') - 1
  const Edge = (i: number): bool => lines[i] =~# '^---\+\s*$\|^# ' || doc.IsHead(lines[i])
  var at = row # 区切りの上なら、下のブロック
  while at < len(lines) - 1 && (Edge(at) || lines[at] == '' && Edge(at + 1))
    at += 1
  endwhile
  var [a, b] = [at, at]
  while a > 0 && !Edge(a - 1)
    a -= 1
  endwhile
  while b < len(lines) - 1 && !Edge(b + 1)
    b += 1
  endwhile
  const text = a > b ? '' : trim(join(filter(lines[a : b], (_, l) => l !~# '^<a id="r\?\d\+"></a>\s*$'), "\n"))
  if text == ''
    echomsg 'almanote: ' .. T('コピーする文がありません')
    return
  endif
  setreg('"', text)
  if $WAYLAND_DISPLAY != '' && executable('wl-copy')
    system('wl-copy >/dev/null 2>&1', text)
  elseif has('clipboard')
    setreg('+', text)
  endif
  echomsg 'almanote: ' .. T('ブロックをコピーしました')
enddef
# 「##」の行の終わりで Enter: 1行空けた所で書く
export def AfterHead()
  const row = line('.')
  if row + 1 > line('$') || doc.Text(getline(row + 1))
    append(row, '')
  endif
  if row + 2 > line('$') || doc.Text(getline(row + 2))
    append(row + 1, '')
  endif
  cursor(row + 2, 1)
enddef
export def Key(k: string): string
  const line = getline('.')
  const [row, col] = Cur()
  const day = doc.Kind(NameOf()) == 'day'
  const b = !day || !empty(doc.Item(line)) ? doc.Bullet(line) : []
  const Do = (f: string): string => "\<Cmd>call almanote#" .. f .. "\<CR>"
  const pane = Valid() && win_getid() == S.right
  if k == 'check'
    return line =~# '^\s*- \[[ xX]\]' ? Do('Check()') : ''
  elseif k == 'space'
    return !empty(b) && col <= b[0] ? Do('Indent(1)') : ''
  elseif k == '>>' || k == '<<'
    return empty(b) ? '' : Do(k == '>>' ? 'Indent(1)' : 'Indent(-1)')
  elseif k == 'tab' || k == 'stab'
    return pane ? Do(k == 'tab' ? 'Step(1)' : 'Step(-1)') : ''
  elseif k == 'cr'
    return InToc() ? Do('Enter()') : day && line =~# '^##' && col >= len(line) ? Do('AfterHead()') : ''
  elseif k == 'bs'
    if doc.Kind(NameOf()) == 'note' && col == 0 && row > 1
      if doc.IsMark(getline(row - 1))
        return Do('BackMark()')
      elseif getline(row - 1) ==# doc.BODY
        return 'none'
      endif
    endif
    if day && !InToc()
      if col == 0 && row > 1 && doc.IsMark(getline(row - 1))
        return Do('BackMark()')
      endif
      return col == 0 && row > 1 && getline(row - 1) ==# doc.JOURNAL ? 'none' : ''
    endif
    if empty(b) || col > b[0]
      return ''
    endif
    return day || b[1] != '' || (row > 1 && !empty(doc.Bullet(getline(row - 1)))) ? Do('Back()') : ''
  elseif k == 'o' || k == 'O'
    if InToc()
      return Do(k ==# 'O' ? 'Open(v:true)' : 'Open(v:false)')
    endif
    return !day && k ==# 'o' && line =~ '^# ' ? 'o- ' : ''
  elseif k == 'cc'
    return InToc() && !empty(doc.Item(line)) ? Do('Change()') : ''
  elseif k ==# 'p' || k ==# 'P'
    return !day && CanLink() ? Do(k ==# 'P' ? 'PasteLink(v:true)' : 'PasteLink(v:false)') : ''
  endif
  return ''
enddef
export def Or(k: string, orig: string): string
  const r = Key(k)
  return r == 'none' ? '' : r ?? orig
enddef
export def Changed()
  const buf = bufnr()
  if !has_key(st, buf)
    return
  endif
  if Marked(buf)
    Tidy(buf)
  endif
  Track(buf)
  Repaint(buf)
  SaveSoon()
enddef
def ImeOff()
  if !conf.conf.ime || $ALMANOTE_NO_IME != ''
    return
  endif
  for c in [['fcitx5-remote', '-c'], ['fcitx-remote', '-c'], ['ibus', 'engine', 'xkb:us::eng'], ['macism', 'com.apple.keylayout.ABC'], ['im-select', 'com.apple.keylayout.ABC']]
    if executable(c[0])
      job_start(c, {in_io: 'null', out_io: 'null', err_io: 'null'})
      return
    endif
  endfor
enddef
export def Command(p: string)
  const buf = bufnr()
  const full = Full(p)
  try
    if full ==# FileOf(buf)
      Sync(buf) # 外で書かれた分を、上書きして消さない
    endif
    WriteFile(buf, full)
  catch
    Warn(T('保存できませんでした: ') .. v:exception)
  endtry
enddef
export def Event(name: string)
  if name == 'BufLeave' || name == 'InsertLeave'
    if !busy
      Save(bufnr())
    endif
    if name == 'InsertLeave'
      ImeOff()
      const buf = bufnr()
      if !busy && Marked(buf)
        timer_start(0, (_) => {
          if has_key(st, buf) && buf == bufnr() && mode() ==# 'n'
            Changed()
          endif
        })
      endif
    endif
  elseif name == 'InsertEnter'
    timer_start(0, (_) => Moved())
  elseif name == 'BufWinEnter'
    if !Valid()
      Plain()
      Render(bufnr())
    endif
  elseif name == 'Yank'
    OnYank()
  endif
enddef

def Attach(buf: number)
  const name = NameOf(buf)
  if name == ''
    return
  endif
  if !has_key(st, buf)
    Read(buf)
  endif
  if &l:filetype !=# 'almanote'
    b:almanote_title = doc.Title(name)
    setlocal filetype=almanote
  endif
  if &l:syntax !=# 'almanote'
    setlocal syntax=almanote
  endif
  Plain()
  if get(b:, 'almanote', false)
    Render(buf)
    return
  endif
  b:almanote = true
  const day = doc.Kind(name) == 'day'
  const name_kind = doc.Kind(name)
  if day || name_kind == 'note'
    Remember(buf)
  endif
  for [modes, key, call] in [
    ['n', 'gj', 'Today()'], ['n', 'gi', 'Top()'], ['n', 'gI', 'Top(v:true)'], ['n', 'gs', 'Search()'], ['n', 'gT', 'Settings()'],
    ['n', 'gm', 'Write()'], ['ni', '<C-q>', 'Finish()'], ['n', 'gu', 'Up()'], ['n', 'gh', 'Sibling(-1)'], ['n', 'gl', 'Sibling(1)'],
    ['n', '<Tab>', 'NextLink(1)'], ['n', '<S-Tab>', 'NextLink(-1)'], ['ni', '<C-v>', 'Paste()'], ['ni', '<PasteStart>', 'Pasted()'], ['n', 'gr', 'LinkBlock()'], ['n', 'gn', 'NewNote()'], ['n', 'gy', 'Rename()'], ['n', 'gY', 'Rename(v:true)'], ['nx', '{', 'Para(-1)'], ['nx', '}', 'Para(1)'],
    ['ni', '<C-j>', 'Bottom()'], ['n', 'gM', 'Media()'], ['n', 'gt', 'Quick()'], ['n', '<BS>', 'GoBack()'], ['n', '<CR>', 'Follow()'], ['n', 'gc', 'Box()'], ['x', 'gc', 'Box(v:true)'], ['n', 'gb', 'CopyBlock()'],
  ] + (day || name_kind == 'note' ? [['nx', '[', 'Topic(-1)'], ['nx', ']', 'Topic(1)'], ['ni', '<C-l>', 'Rule()'], ['n', 'ga', 'TocEntry(v:false)'], ['n', 'gA', 'TocEntry(v:true)']] : [])
    for m in split(modes, '\zs')
      execute printf('%snoremap <buffer> <silent> <nowait> %s <Cmd>call almanote#%s<CR>', m, key, call)
    endfor
  endfor
  for [m, key, k] in [['i', '<Space>', 'space'], ['i', '　', 'space'], ['n', '>>', '>>'], ['n', '<lt><lt>', '<<'], ['i', '<Tab>', 'tab'], ['i', '<S-Tab>', 'stab'], ['i', '<BS>', 'bs'], ['n', 'o', 'o'], ['n', '<Space>', 'check']]
      + (day ? [['i', '<CR>', 'cr'], ['n', 'O', 'O'], ['n', 'cc', 'cc'], ['n', 'S', 'cc']] : [['n', 'p', 'p'], ['n', 'P', 'P']])
    execute printf('%snoremap <buffer> <silent> <expr> %s almanote#Or(''%s'', "%s")', m, key, k, key =~ '^<' ? substitute(key, '<\ze\a', '\\<', 'g') : key)
  endfor
  nnoremap <buffer> <expr> <C-u> almanote#CutKey()
  inoremap <buffer> <expr> <C-u> almanote#CutKey()
  for [key, to] in items({Up: 'up', Down: 'down', Left: 'prev', Right: 'next'})
    for m in ['n', 'i']
      execute printf('%snoremap <buffer> <silent> <expr> <C-%s> almanote#Arrow("%s", "\<C-%s>")', m, key, to, key)
    endfor
  endfor
  # gj は「今日」に使うので、折り返した行の中の上下は j / k で
  for key in ['j', 'k']
    execute printf('nnoremap <buffer> <expr> %s v:count == 0 ? "g%s" : "%s"', key, key, key)
    execute printf('xnoremap <buffer> <expr> %s v:count == 0 ? "g%s" : "%s"', key, key, key)
  endfor
  # 矢印も同じ（書いている途中でも）。候補の一覧が出ている時は、そちらを選ぶ
  for [key, to] in [['Up', 'gk'], ['Down', 'gj']]
    execute printf('nnoremap <buffer> <%s> %s', key, to)
    execute printf('xnoremap <buffer> <%s> %s', key, to)
    execute printf('inoremap <buffer> <expr> <%s> pumvisible() ? "\<%s>" : "\<C-o>%s"', key, key, to)
  endfor
  if day
    setlocal comments= formatoptions=
  else
    setlocal comments=b:- formatoptions=roqj # 箇条書きの続きを Enter で
  endif
  setlocal noautoindent nosmartindent indentexpr= nocindent
  augroup almanote_buf
    execute printf('autocmd! * <buffer=%d>', buf)
    execute printf('autocmd BufWriteCmd <buffer=%d> call almanote#Command(expand("<amatch>:p"))', buf)
    execute printf('autocmd TextChanged,TextChangedI,TextChangedP <buffer=%d> call almanote#Changed()', buf)
    execute printf('autocmd CursorMoved,CursorMovedI <buffer=%d> call almanote#Moved()', buf)
    for e in ['InsertEnter', 'InsertLeave', 'BufLeave', 'BufWinEnter']
      execute printf('autocmd %s <buffer=%d> call almanote#Event("%s")', e, buf, e)
    endfor
    execute printf('autocmd TextYankPost <buffer=%d> call almanote#Event("Yank")', buf)
    # 外で変わった時の Vim の確認は出さず、こちらで合わせる
    execute printf('autocmd FileChangedShell <buffer=%d> v:fcs_choice = "" | call almanote#SyncLater()', buf)
    execute printf('autocmd BufUnload <buffer=%d> call almanote#Gone(%d)', buf, buf)
  augroup END
  Render(buf)
enddef
# Ctrl＋矢印。gt でオフなら、いつもの Vim の動き
export def Arrow(to: string, key: string): string
  return conf.conf.arrows ? "\<Cmd>call almanote#Go('" .. to .. "')\<CR>" : key
enddef
export def Quick()
  pick.Quick(Changed_)
enddef
export def SyncLater()
  timer_start(0, (_) => Watch(0))
enddef
export def Gone(buf: number)
  if has_key(st, buf)
    remove(st, buf)
  endif
  setbufvar(buf, 'almanote', false)
enddef
export def Quit()
  if Valid()
    for w in [S.left, S.right]
      const b = winbufnr(w)
      const clean = doc.Clean(Lines(b))
      Put(b, S.kind == 'toc' && b == S.buf ? Untile(S, w == S.left ? doc.Seal(clean, S.had) : clean) : clean)
    endfor
  endif
  SaveAll()
enddef
export def SaveNow()
  SaveAll()
enddef
export def Resized()
  SetWidth()
  RepaintAll()
enddef
export def Closed(win: number)
  if busy || empty(S) || (win != S.left && win != S.right)
    return
  endif
  const keep = win == S.left ? S.right : S.left
  timer_start(0, (_) => {
    if !empty(S)
      CloseScreen(keep)
    endif
  })
enddef

var ready = false
def Setup()
  if ready
    return
  endif
  ready = true
  conf.Load()
  if !exists('g:syntax_on')
    syntax enable
  endif
  if &backspace == ''
    set backspace=indent,eol,start
  endif
  conf.Colors()
  for [name, hl] in items(PROPS)
    if empty(prop_type_get(name))
      prop_type_add(name, {highlight: hl, priority: name == 'alma_out' ? 200 : 10, combine: name != 'alma_out' && name != 'alma_done'})
    endif
  endfor
  if empty(prop_type_get('alma_mark'))
    prop_type_add('alma_mark', {}) # 場所を覚えるだけの、見えない印
  endif
  augroup almanote
    autocmd!
    autocmd ColorScheme * call almanote#Recolor()
    autocmd OptionSet background call almanote#Recolor()
    autocmd FocusLost,QuitPre * call almanote#SaveNow()
    autocmd ExitPre * call almanote#Quit()
    autocmd VimResized * call almanote#Resized()
    autocmd WinClosed * call almanote#Closed(str2nr(expand('<amatch>')))
    autocmd CursorMoved,CursorMovedI,TextChanged,TextChangedI * call almanote#TellNow()
    if exists('##WinScrolled')
      autocmd WinScrolled * call almanote#TellNow()
    endif
  augroup END
  timer_start(1000, Watch, {repeat: -1})
enddef
export def Recolor()
  conf.Colors()
enddef

# ---------------------------------------------------------------- 置き場所。Neovim 版と同じものを使う（~/.config/almanote/vault）
def FindDir(): string
  if $ALMANOTE_DIR != ''
    return Full(expand($ALMANOTE_DIR))
  endif
  const f = conf.ConfigDir() .. '/vault'
  const l = filereadable(f) ? readfile(f) : []
  return !empty(l) && doc.Text(l[0]) ? l[0] : ''
enddef
def ChooseDir(): bool
  const now = FindDir()
  while true
    redraw
    var a = ''
    try
      a = input(T('vault（書いたものを置くフォルダ）を決めてください。') .. "\nvault: ", now == '' ? '~/almanote' : fnamemodify(now, ':~'), 'dir')
    catch /^Vim:Interrupt$/
    endtry
    if trim(a) == ''
      return false
    endif
    const to = Full(expand(trim(a)))
    if getftype(to) != '' && !isdirectory(to)
      Warn(T('フォルダではありません') .. ': ' .. to)
      continue
    endif
    try
      mkdir(to, 'p')
      doc.Write(conf.ConfigDir() .. '/vault', [to, 'keep'])
    catch
      Warn(T('vault を決められませんでした: ') .. v:exception)
      continue
    endtry
    return to !=# now
  endwhile
  return false
enddef
# :Almanote
# 画面版でスマホとつないであれば、Vim を開いている間も合わせる。受け口は画面版のもの（窓は出ない）。
# つないでいなければ、向こうがすぐ終わる。Vim が終わると、標準入力が閉じて終わる
var phone: job
def Phone()
  if has('win32') || job_status(phone) == 'run'
    return
  endif
  var cmd = exepath('almanote-app')
  if cmd == ''
    cmd = expand('~/.local/bin/almanote-app')
  endif
  # 前の版の画面版は --sync を知らず、窓が開いてしまう
  if filereadable(cmd) && join(readfile(cmd, '', 40), ' ') =~ '--sync'
    phone = job_start([cmd, '--sync'], {out_io: 'null', err_io: 'null'})
  endif
enddef
export def Start()
  if &encoding !=# 'utf-8'
    Warn('set encoding=utf-8')
    return
  endif
  Setup()
  Phone()
  if dir == ''
    dir = FindDir()
    if dir != '' && !isdirectory(dir) && $ALMANOTE_DIR == ''
      Warn(T('決めてあった vault が見つかりません: ') .. dir)
      dir = ''
    endif
    if dir == ''
      if !conf.Chosen('lang')
        const l = ($LC_ALL ?? $LC_MESSAGES ?? $LANG)
        conf.Save('lang', l =~ '^ja' ? 'ja' : l =~ '^ru' ? 'ru' : 'en')
        g:almanote_lang = conf.conf.lang
      endif
      if !ChooseDir()
        return
      endif
      dir = FindDir()
    endif
  endif
  &laststatus = max([2, &laststatus])
  var moved = ''
  try
    moved = doc.Migrate(dir, (getenv('XDG_DATA_HOME') ?? expand('~') .. '/.local/share') .. '/almanote/backup')
  catch
    Warn(T('目次を新しい形にできませんでした（') .. v:exception .. T('）: '))
  endtry
  Today()
  if moved != ''
    Say(T('目次を新しい形にしました（') .. T('控え: ') .. fnamemodify(moved, ':~') .. T('）'))
  endif
enddef
# 置き場所の中の md を、じかに開いた時
export def Opened()
  if &encoding !=# 'utf-8'
    return
  endif
  if dir == ''
    const d = FindDir()
    if d == '' || fnamemodify(FileOf(bufnr()), ':h') !=# d
      return
    endif
    dir = d
  endif
  if NameOf() == ''
    return
  endif
  Setup()
  if !has_key(st, bufnr())
    Attach(bufnr())
  endif
enddef
