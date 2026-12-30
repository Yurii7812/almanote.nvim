vim9script
# 探す画面（gs・gr）と、設定（gT）
import autoload './doc.vim'
import autoload './conf.vim'
import autoload './usb.vim'

const T = conf.T
const MAX = 500

# 見えない目印とリンクの飛び先を除いた、読める文字
def Readable(l0: string): string
  if l0 !~ '[<\]]'
    return l0
  elseif doc.IsThumb(l0)
    return ''
  endif
  var l = substitute(l0, '<a id="r\?\d\+"></a>', '', 'g')
  const it = doc.Item(l)
  if !empty(it)
    l = it[2] .. '- ' .. strpart(l, it[1])
  endif
  return substitute(substitute(l, '!\[[^\]]*\](\([^)]*\))', '\1', 'g'), '\[\([^\]]*\)\]([^)]*)', '\1', 'g')
enddef
def Files(dir: string, names: list<string>): list<dict<any>>
  # 新しい順。日付の後に名前をつけたファイル、index は最後
  const Down = (a: string, b: string): number => a ># b ? -1 : 1
  const all = sort(filter(copy(names), (_, n) => n != 'index' && doc.Kind(n) != 'note'), Down)
    + sort(filter(copy(names), (_, n) => doc.Kind(n) == 'note'), Down)
    + (index(names, 'index') >= 0 ? ['index'] : [])
  return mapnew(all, (_, n) => ({name: n, lines: doc.Texts(doc.Entries(doc.Raw(dir .. '/' .. n .. '.md')))}))
enddef
# 全部のファイルの、1行ずつ
export def Lines(dir: string, names: list<string>): list<dict<any>>
  var out: list<dict<any>> = []
  for f in Files(dir, names)
    var i = 0
    const yaml = doc.Head(f.lines)[0]
    for l in f.lines
      i += 1
      const text = i > yaml ? Readable(l) : ''
      if doc.Text(text)
        add(out, {name: f.name, label: f.name, file: f.lines, lnum: i, raw: l, rows: [[i, text]], low: tolower(text), id: 0, first: i, last: i})
      endif
    endfor
  endfor
  return out
enddef
# gr: 日のジャーナルの行。1行ずつ選ぶ
export def Journal(dir: string, names: list<string>): list<dict<any>>
  var out: list<dict<any>> = []
  for f in Files(dir, filter(copy(names), (_, n) => doc.Kind(n) == 'day'))
    const start = index(f.lines, doc.JOURNAL)
    if start < 0
      continue
    endif
    for i in reverse(doc.Span(start + 2, len(f.lines)))
      const l = f.lines[i - 1]
      const text = Readable(l)
      if doc.Text(text) && !doc.IsMark(l) && l !~ '^\s*---\+\s*$'
        add(out, {name: f.name, label: f.name, file: f.lines, lnum: i, line: i, raw: l, rows: [[i, text]], low: tolower(text), id: 0, first: i, last: i})
      endif
    endfor
  endfor
  return out
enddef
# 全部の日の、ジャーナルの区切りずつ
export def Blocks(dir: string, names: list<string>, size: number): list<dict<any>>
  var out: list<dict<any>> = []
  for f in Files(dir, filter(copy(names), (_, n) => doc.Kind(n) == 'day'))
    const lines = index(f.lines, doc.JOURNAL) < 0 ? [] : doc.EnsureMarks(f.lines, size)
    if empty(lines)
      continue
    endif
    var d = doc.Parse(lines)
    for m in reverse(d.marks)
      const [first, last, _] = doc.Chunk(d, m.id)
      var rows: list<list<any>> = []
      var sum = '' # 自分で書いたまとめ（目次の行）があれば、一覧ではそれを見せる
      for it in d.items
        if it.id == m.id && sum == ''
          sum = trim(substitute(Readable(d.lines[it.lnum - 1]), '^\s*- ', '', ''))
        endif
      endfor
      for r in doc.Span(first, last)
        const text = Readable(lines[r - 1])
        if doc.Text(text)
          add(rows, [r, text])
        endif
      endfor
      if !empty(rows)
        add(out, {name: f.name, id: m.id, label: printf('%s(%d)', f.name, m.id), file: lines, lnum: first, first: first, last: last, raw: '', rows: rows, low: tolower(join(mapnew(rows, (_, r) => r[1]), "\n")), sum: sum})
      endif
    endfor
  endfor
  return out
enddef
# 全部の日の、目次の行。行き先は本文（その話、分からなければブロックの頭）
export def Toc(dir: string, names: list<string>): list<dict<any>>
  var out: list<dict<any>> = []
  for f in Files(dir, filter(copy(names), (_, n) => doc.Kind(n) == 'day' || doc.Kind(n) == 'note'))
    var d = doc.Parse(f.lines)
    var to: dict<number> = {}
    var i = 0
    for s in doc.Sections(f.lines)
      const line = doc.Entry(f.lines, i)
      if line > 0
        to[line] = s.first
      endif
      i += 1
    endfor
    for it in reverse(copy(d.items))
      const l = f.lines[it.lnum - 1]
      const title = doc.PlainTitle(strpart(l, doc.Item(l)[1]))
      if title != ''
        var body: number = get(to, it.lnum, 0)
        if body == 0
          const c = doc.Chunk(d, it.id)
          body = empty(c) || c[0] == 0 ? it.lnum : c[0]
        endif
        add(out, {name: f.name, id: 0, block: it.id, title: title, label: f.name, file: f.lines, lnum: body, first: body, last: body, raw: f.lines[body - 1], rows: [[body, title]], low: tolower(title)})
      endif
    endfor
  endfor
  return out
enddef
def Count(low: string, words: list<string>): number
  var n = 0
  for w in words
    if stridx(low, w) >= 0
      n += 1
    endif
  endfor
  return n
enddef

# ---- 探す画面。左に一覧（下から上へ）、右に中身、一番下に入力
var P: dict<any> = {}
var again = {q: '', at: 0} # 前の gs の言葉と、選んでいた所。飛んだ後にもう一度開くと、続きから見られる
var tabbed: dict<bool> = {} # gs・gr ごとに、最後に Tab で選んだ方（閉じ方によらず覚える）

# 探した言葉の履歴（新しい順）。vault の外、設定の隣に置く
const KEEP = 50
def History(): list<string>
  try
    return json_decode(join(readfile(conf.ConfigDir() .. '/searches.json'), "\n"))
  catch
    return []
  endtry
enddef
def Remember(q0: string)
  const q = trim(q0)
  if q == ''
    return
  endif
  mkdir(conf.ConfigDir(), 'p')
  writefile([json_encode(([q] + filter(History(), (_, x) => x !=# q))[0 : KEEP - 1])], conf.ConfigDir() .. '/searches.json')
enddef
def Set(buf: number, lines: list<string>)
  const old = len(getbufline(buf, 1, '$'))
  setbufline(buf, 1, lines ?? [''])
  if old > max([1, len(lines)])
    deletebufline(buf, max([1, len(lines)]) + 1, '$')
  endif
enddef
def Mark(win: number, words: list<string>)
  win_execute(win, 'call clearmatches()')
  for w in words
    matchadd('AlmanoteHit', '\c\V' .. escape(w, '\'), 20, -1, {window: win})
  endfor
enddef
def Scratch(opts: string): list<number>
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nonumber norelativenumber nolist nospell signcolumn=no nowrap foldcolumn=0 scrolloff=0 noundofile fillchars=eob:\ 
  execute 'setlocal' opts
  return [win_getid(), bufnr()]
enddef
export def Status(which: string): string
  if empty(P)
    return ''
  endif
  const s = which == 'list' ? P.info : which == 'view' ? P.shown : printf(T(' ↑↓ 選ぶ  Enter %s  Tab %s  Ctrl+↑↓ 履歴  Ctrl+D/U 右を送る  Esc 閉じる '), P.o.enter, P.o.tab)
  return '%#AlmanoteBar# ' .. substitute(s, '%', '%%', 'g')
enddef
# o = { tab（Tab で切り替わる先の名前）, Other（切り替え先の o を返す）, title, enter, items, again（前の続きから）, keep（Tab の選び方を覚える名前）, Render（右の見た目）, Choose }
export def Open(o: dict<any>)
  P = {o: o, first: o, second: {}, switched: false, origin: win_getid(), hits: [], words: [], at: 0, info: '', shown: '', file: [], tabline: &showtabline, before: get(o, 'again', false) ? again.q : '', closing: false, past: History(), back: 0, draft: ''}
  &showtabline = 0
  tabnew
  [P.list, P.lbuf] = Scratch('statusline=%!almanote#pick#Status("list")')
  if &columns >= 84
    rightbelow vnew
  else
    leftabove new
  endif
  [P.view, P.vbuf] = Scratch('wrap nolinebreak breakindent conceallevel=2 concealcursor=nvic statusline=%!almanote#pick#Status("view")')
  setlocal filetype=almanote syntax=almanote
  botright :1new
  [P.input, P.ibuf] = Scratch('winfixheight statusline=%!almanote#pick#Status("input")')
  for [keys, call] in [[['<CR>'], 'Choose()'], [['<Esc>', '<C-x>', '<C-c>', '<C-q>'], 'Close()'], [['<Tab>'], 'Swap()'], [['<Up>', '<C-p>', '<C-k>'], 'Move(1)'], [['<Down>', '<C-n>', '<C-j>'], 'Move(-1)'], [['<C-Up>'], 'Recall(1)'], [['<C-Down>'], 'Recall(-1)'], [['<C-d>'], 'Scroll(1)'], [['<C-u>'], 'Scroll(-1)']]
    for k in keys
      for m in ['n', 'i']
        execute printf('%snoremap <buffer> <silent> <nowait> %s <Cmd>call almanote#pick#%s<CR>', m, k, call)
      endfor
    endfor
  endfor
  for [k, call] in [['k', 'Move(1)'], ['j', 'Move(-1)'], ['q', 'Close()']]
    execute printf('nnoremap <buffer> <silent> <nowait> %s <Cmd>call almanote#pick#%s<CR>', k, call)
  endfor
  augroup almanote_pick
    autocmd!
    autocmd TextChanged,TextChangedI,TextChangedP <buffer> call almanote#pick#Update()
    autocmd WinLeave <buffer> call timer_start(0, function('almanote#pick#Left'))
    autocmd VimResized * call almanote#pick#Update()
  augroup END
  setbufline(P.ibuf, 1, P.before)
  if get(tabbed, get(o, 'keep', ''), false)
    Flip()
  endif
  Update()
  startinsert!
enddef
def Flip()
  if empty(P.second)
    const F = P.first.Other
    P.second = F()
  endif
  P.switched = !P.switched
  P.o = P.switched ? P.second : P.first
enddef
export def Swap()
  Flip()
  tabbed[get(P.first, 'keep', '')] = P.switched
  P.before = ''
  P.file = []
  Update()
enddef
export def Left(_: number)
  if !empty(P) && !P.closing && win_getid() != P.input
    Close()
  endif
enddef
export def Update()
  if empty(P)
    return
  endif
  var q = getbufline(P.ibuf, 1)[0]
  if P.before != '' && q !=# P.before
    # 前の言葉に続けて打ったら、新しい言葉にする。空白からなら、絞り込む
    const new = stridx(q, P.before) == 0 ? strpart(q, len(P.before)) : ''
    P.before = ''
    if new != '' && new !~ '^[ 　]'
      q = new
      setbufline(P.ibuf, 1, q)
      win_execute(P.input, 'call cursor(1, ' .. (len(q) + 1) .. ')')
    endif
  endif
  if P.back > 0 && q !=# P.past[P.back - 1]
    P.back = 0
  endif
  const words = split(tolower(substitute(q, '　', ' ', 'g')))
  P.words = words
  P.hits = []
  for it in P.o.items
    if Count(it.low, words) == len(words)
      # 見せるのは、一番多く当たった行
      var best = it.rows[0]
      var most = 0
      if len(it.rows) > 1 && !empty(words)
        for r in it.rows
          const n = Count(tolower(r[1]), words)
          if n > most
            best = r
            most = n
          endif
        endfor
      endif
      add(P.hits, {item: it, row: best})
    endif
  endfor
  P.at = P.before == '' ? 0 : max([0, min([len(P.hits) - 1, again.at])])
  const width = winwidth(P.list)
  var rows: list<string> = []
  var label = ''
  for h in P.hits[0 : MAX - 1]
    var text = empty(words) && get(h.item, 'sum', '') != '' ? h.item.sum : trim(h.row[1])
    # 当たった所が右に隠れないように、長い行は途中から見せる
    const from = min(filter(mapnew(words, (_, w) => stridx(tolower(text), w)), (_, x) => x >= 0))
    if strdisplaywidth(strpart(text, 0, from)) > width - len(h.item.label) - 24
      text = '…' .. strcharpart(text, max([0, strchars(strpart(text, 0, from)) - 6]))
    endif
    # 同じファイルが続く所では、名前は1回だけ
    add(rows, '  ' .. (h.item.label ==# label ? repeat(' ', len(label)) : h.item.label) .. '  ' .. text)
    label = h.item.label
  endfor
  const n = max([len(rows), winheight(P.list)])
  Set(P.lbuf, repeat([''], n - len(rows)) + reverse(rows))
  Mark(P.list, words)
  matchadd('AlmanoteLabel', '^  \S\+', 10, -1, {window: P.list})
  P.info = P.o.title .. printf('  %d/%d', len(P.hits), len(P.o.items))
  if len(P.hits) > MAX
    P.info ..= '  ' .. printf(T('新しい%d件まで '), MAX)
  endif
  Point()
enddef
def Point()
  if empty(P.hits)
    P.shown = ''
    P.file = []
    Set(P.vbuf, [])
    win_execute(P.list, 'setlocal nocursorline')
    redrawstatus!
    return
  endif
  const h = P.hits[P.at]
  const it = h.item
  win_execute(P.list, printf('setlocal cursorline | call cursor(%d, 1)', line('$', P.list) - P.at))
  hlset([{name: 'CursorLine', linksto: 'AlmanotePick', force: true}])
  if P.file isnot it.file
    P.file = it.file
    Set(P.vbuf, it.file)
    P.shown = it.name
    setbufvar(P.vbuf, 'almanote_title', doc.Title(it.name))
    setbufvar(P.vbuf, '&syntax', 'almanote')
    P.o.Render(P.vbuf, it.name)
  endif
  Mark(P.view, P.words)
  if it.id > 0
    # ブロックの外は薄く
    matchadd('AlmanoteDim', printf('\%%<%dl.*\|\%%>%dl.*', it.first, it.last), 30, -1, {window: P.view})
  endif
  if it.id == 0 || !empty(P.words)
    matchadd('AlmanotePick', printf('\%%%dl.*', h.row[0]), 5, -1, {window: P.view})
  endif
  win_execute(P.view, it.id > 0 ? printf('call winrestview({"topline": %d, "lnum": %d, "col": 0})', it.first, it.first) : '')
  redraw
  if it.id == 0 || h.row[0] > line('w$', P.view)
    win_execute(P.view, printf('call cursor(%d, 1) | normal! zz', h.row[0]))
  endif
  redrawstatus!
enddef
export def Move(d: number)
  if !empty(P.hits)
    P.at = max([0, min([len(P.hits) - 1, MAX - 1, P.at + d])])
    Point()
  endif
enddef
export def Scroll(d: number)
  win_execute(P.view, "normal! " .. (d > 0 ? "\<C-D>" : "\<C-U>"))
enddef
export def Close()
  if empty(P)
    return
  endif
  const p = P
  P.closing = true
  autocmd! almanote_pick
  stopinsert
  const tab = tabpagenr()
  win_gotoid(p.origin)
  if tabpagenr() != tab
    execute 'tabclose!' tab
  endif
  &showtabline = p.tabline
  P = {}
  conf.Colors()
enddef
# 履歴の言葉を、入力の欄へ。step が 1 なら古い方、-1 なら新しい方
export def Recall(step: number)
  const q = getbufline(P.ibuf, 1)[0]
  var n = P.back + step
  while n >= 1 && n <= len(P.past) && P.past[n - 1] ==# q # 今と同じ言葉は飛ばす
    n += step
  endwhile
  if n < 0 || n > len(P.past)
    return
  endif
  if P.back == 0
    P.draft = q
  endif
  P.back = n
  P.before = ''
  const text = n == 0 ? P.draft : P.past[n - 1]
  setbufline(P.ibuf, 1, text)
  win_execute(P.input, 'call cursor(1, ' .. (len(text) + 1) .. ')')
  Update()
enddef
export def Choose()
  if empty(P.hits)
    return
  endif
  Remember(getbufline(P.ibuf, 1)[0])
  const F = P.o.Choose
  const it = P.hits[P.at].item
  const words = P.words
  if get(P.first, 'again', false)
    again = {q: getbufline(P.ibuf, 1)[0], at: P.at}
  endif
  Close()
  # 閉じて、書くモードが終わってから
  timer_start(0, (_) => F(it, words))
enddef

# ---- 設定
var at = 0
def Shown(it: dict<any>, dir: string): string
  if it.key == 'vault'
    return fnamemodify(dir, ':~')
  endif
  if it.key == 'usb'
    return T('開く')
  endif
  const v = conf.conf[it.key]
  if it.key == 'wrap'
    return T(!v ? 'オフ' : conf.conf.breaks ? '句読点・改行' : '句読点')
  elseif type(v) == v:t_bool
    return v ? T('オン') : T('オフ')
  elseif it.key == 'lang'
    return conf.LANGS[v]
  elseif it.key == 'lines'
    return printf(T('%d行'), v)
  elseif has_key(it, 'range')
    return printf('%d%%', float2nr(v * 100 + 0.5))
  endif
  return v
enddef
def Next(it: dict<any>, d: number): any
  const v = conf.conf[it.key]
  if has_key(it, 'range')
    # min と max は小数を受け取れないので、100倍した整数で
    const Int = (x: any): number => float2nr(x * 100 + 0.5)
    const n = min([Int(it.range[1]), max([Int(it.range[0]), Int(v + d * it.range[2])])])
    return it.key == 'lines' ? n / 100 : n / 100.0
  elseif type(v) == v:t_bool
    return !v
  endif
  const all = has_key(it, 'choices') ? it.choices : conf.ColorNames()
  return all[(index(all, v) + d) % len(all)]
enddef
# 「句読点と改行」の行で変える物。side は ←→（オンなら種類、オフならまずオン）。無ければオン・オフ
def Punct(side: bool): list<any>
  return side && conf.conf.wrap ? ['breaks', !conf.conf.breaks] : ['wrap', !conf.conf.wrap]
enddef
def Box(title: string): dict<any>
  return {title: ' ' .. title .. ' ', border: [], borderchars: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'], highlight: 'Normal', borderhighlight: ['AlmanoteBorder'], padding: [0, 1, 0, 1], cursorline: true, mapping: false, drag: false, zindex: 200, maxheight: &lines - 4}
enddef
export def Settings(dir: string, Changed: func(string), Vault: func())
  # スマホ（USB）は、道具（almanote-usb）がある時だけ出す
  const items = filter(copy(conf.ITEMS), (_, it) => it.key != 'usb' || usb.Command() != '')
  const Draw = (): list<string> => {
    const w = max(mapnew(items, (_, it) => strdisplaywidth(T(it.label)))) + 3
    return mapnew(items, (_, it) => T(it.label) .. repeat(' ', w - strdisplaywidth(T(it.label))) .. Shown(it, dir)) + ['', T('↑↓ 選ぶ  ←→ 変える  Enter 開く・変える  Esc 閉じる')]
  }
  const Set_ = (it: dict<any>, v: any) => {
    try
      conf.Save(it.key, v)
    catch
      echohl WarningMsg
      echomsg 'almanote: ' .. T('設定を保存できませんでした: ') .. v:exception
      echohl None
    endtry
    Changed(it.key)
  }
  const Filter = (id: number, key: string): bool => {
    const it = items[at]
    if index(["\<Esc>", 'q', "\<BS>", "\<C-q>", "\<C-c>"], key) >= 0
      popup_close(id)
      return true
    elseif index(['j', "\<Down>", "\<Tab>"], key) >= 0
      at = min([len(items) - 1, at + 1])
    elseif index(['k', "\<Up>", "\<S-Tab>"], key) >= 0
      at = max([0, at - 1])
    elseif index(["\<CR>", ' '], key) >= 0 && it.key == 'vault'
      popup_close(id)
      timer_start(0, (_) => Vault())
      return true
    elseif it.key == 'usb'
      if index(["\<CR>", ' '], key) >= 0
        popup_close(id)
        timer_start(0, (_) => usb.Open(dir))
        return true
      endif
    elseif index(["\<CR>", ' '], key) >= 0 && it.key == 'colors'
      popup_close(id)
      ColorList(dir, Changed, Vault)
      return true
    elseif it.key == 'wrap' && index(["\<CR>", ' ', 'h', 'l', "\<Left>", "\<Right>"], key) >= 0
      const [k, v] = Punct(key != "\<CR>" && key != ' ')
      Set_({key: k}, v)
    elseif it.key != 'vault' && index(["\<CR>", ' ', 'l', "\<Right>"], key) >= 0
      Set_(it, Next(it, 1))
    elseif it.key != 'vault' && index(['h', "\<Left>"], key) >= 0
      Set_(it, Next(it, -1))
    endif
    popup_settext(id, Draw())
    popup_setoptions(id, {title: ' ' .. T('設定') .. ' '})
    win_execute(id, 'call cursor(' .. (at + 1) .. ', 1)')
    return true
  }
  const id = popup_create(Draw(), extend(Box(T('設定')), {filter: Filter, filtermode: 'a', minwidth: 50, callback: (_, _) => 0}))
  win_execute(id, 'call cursor(' .. (at + 1) .. ', 1)')
enddef
# gt: よく切り替えるものだけの、小さい窓
export def Quick(Changed: func(string))
  var k = 0
  const items = conf.QUICK
  const Draw = (): list<string> => {
    const w = max(mapnew(items, (_, it) => strdisplaywidth(T(it.label)))) + 3
    return mapnew(items, (_, it) => T(it.label) .. repeat(' ', w - strdisplaywidth(T(it.label))) .. Shown(it, '')) + ['', T('Space オン・オフ  ←→ 種類  Esc 閉じる')]
  }
  const Filter = (id: number, key: string): bool => {
    if index(["\<Esc>", 'q', "\<BS>", "\<C-q>", "\<C-c>"], key) >= 0
      popup_close(id)
      return true
    elseif index(['j', "\<Down>", "\<Tab>"], key) >= 0
      k = min([len(items) - 1, k + 1])
    elseif index(['k', "\<Up>", "\<S-Tab>"], key) >= 0
      k = max([0, k - 1])
    elseif index(["\<CR>", ' ', 'h', 'l', "\<Left>", "\<Right>"], key) >= 0
      try
        var [name, v] = [items[k].key, !conf.conf[items[k].key]]
        if name == 'wrap'
          [name, v] = Punct(key != "\<CR>" && key != ' ')
        endif
        conf.Save(name, v)
        Changed(name)
      catch
        echomsg 'almanote: ' .. T('設定を保存できませんでした: ') .. v:exception
      endtry
    endif
    popup_settext(id, Draw())
    win_execute(id, 'call cursor(' .. (k + 1) .. ', 1)')
    return true
  }
  popup_create(Draw(), extend(Box('gt'), {filter: Filter, filtermode: 'a'}))
enddef
# 色の一覧。動かすと、その場で試せる
def ColorList(dir: string, Changed: func(string), Vault: func())
  const names = conf.ColorNames()
  const was = conf.conf.colors
  var i = index(names, was)
  const Try = (v: string) => {
    conf.conf.colors = v
    Changed('colors')
  }
  const Filter = (id: number, key: string): bool => {
    if index(['j', "\<Down>", "\<Tab>"], key) >= 0
      i = (i + 1) % len(names)
      Try(names[i])
    elseif index(['k', "\<Up>", "\<S-Tab>"], key) >= 0
      i = (i - 1 + len(names)) % len(names)
      Try(names[i])
    elseif index(["\<CR>", ' '], key) >= 0
      popup_close(id)
      try
        conf.Save('colors', names[i])
      catch
        echomsg 'almanote: ' .. T('設定を保存できませんでした: ') .. v:exception
      endtry
      Settings(dir, Changed, Vault)
    elseif index(["\<Esc>", 'q', "\<BS>", "\<C-q>", "\<C-c>"], key) >= 0
      popup_close(id)
      Try(was)
      Settings(dir, Changed, Vault)
    endif
    win_execute(id, 'call cursor(' .. (i + 1) .. ', 1)')
    return true
  }
  const id = popup_create(names, extend(Box(T('色')), {filter: Filter, filtermode: 'a', minwidth: 22, pos: 'topright', line: 2, col: &columns - 1}))
  win_execute(id, 'call cursor(' .. (i + 1) .. ', 1)')
enddef
