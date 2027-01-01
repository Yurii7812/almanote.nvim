vim9script
# ファイルの形。日付・目次・目印・行ごとの時刻。Neovim 版の lua/almanote/{dates,doc,stamp,merge,tree}.lua と同じ結果になる（test/vim.sh で比べる）
# 行の並びを受け取り、新しい並びを返す。行番号は 1 から、無い時は 0

export const TOC = '# 目次'
export const JOURNAL = '# ジャーナル'
export const BODY = '# 本文' # 名前をつけたファイルで、目次の下の本文の見出し（日の「# ジャーナル」と同じ働き）
export def IsBody(l: string): bool
  return l ==# JOURNAL || l ==# BODY
enddef
export const INDENT = '  '
export const DEPTH = 4
const NB = '\C[^ \t\r]' # 空白でない字
const ITEM = '\C^\s*- \[\d\+\](#\d\+) \?'
const SECTION = '\C^# \[.\{-}\](\([^)]\+\)\.md)'

def L(lines: list<string>, i: number): string
  return i < 1 || i > len(lines) ? '' : lines[i - 1]
enddef
# a から b まで。b の方が小さければ空
export def Span(a: number, b: number): list<number>
  return a > b ? [] : range(a, b)
enddef
export def Text(s: string): bool
  return match(s, NB) >= 0
enddef

# ---- 日付
def Days(y: number, m: number): number
  if m == 2
    return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
  endif
  return m == 4 || m == 6 || m == 9 || m == 11 ? 30 : 31
enddef
# 0 = 日曜
def Wday(y0: number, m: number, d: number): number
  const y = m < 3 ? y0 - 1 : y0
  return (y + y / 4 - y / 100 + y / 400 + [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4][m - 1] + d) % 7
enddef
# その月の週の始まりの日。週は日曜から土曜まで、月はまたがない。3日以下の端切れは隣の週に
def Weeks(y: number, m: number): list<number>
  const days = Days(y, m)
  var at = [1]
  for d in Span(2, days)
    if Wday(y, m, d) == 0
      add(at, d)
    endif
  endfor
  if at[1] - at[0] <= 3
    remove(at, 1)
  endif
  if days - at[-1] + 1 <= 3
    remove(at, -1)
  endif
  return at
enddef
# 週の名前の「第n週」。カレンダーの段で数えて、端切れをくっつけた週は「第1〜2週」
def Rows(y: number, m: number, n: number): string
  const at = Weeks(y, m)
  const head = (7 - Wday(y, m, 1)) % 7
  const tail = (Wday(y, m, Days(y, m)) + 1) % 7
  const h = head >= 1 && head <= 3 ? 1 : 0
  const a = n == 1 ? 1 : n + h
  const b = n + h + (n == len(at) && tail >= 1 && tail <= 3 ? 1 : 0)
  return a == b ? string(a) : a .. '〜' .. b
enddef
# [年, 月, 始まり, 終わり]。無い週なら []
def Week(name: string): list<number>
  const p = matchlist(name, '\C^\(\d\{4}\)-\(\d\d\)-w\(\d\)$')
  if empty(p)
    return []
  endif
  const [y, m, n] = [str2nr(p[1]), str2nr(p[2]), str2nr(p[3])]
  if m < 1 || m > 12
    return []
  endif
  const at = Weeks(y, m)
  if n < 1 || n > len(at)
    return []
  endif
  return [y, m, at[n - 1], n < len(at) ? at[n] - 1 : Days(y, m)]
enddef

export def Kind(name: string): string
  if match(name, '\C^\d\{4}-\d\d-\d\d$') >= 0
    return 'day'
  elseif !empty(Week(name))
    return 'week'
  elseif match(name, '\C^\d\{4}-\d\d$') >= 0
    return 'month'
  elseif match(name, '\C^\d\{4}$') >= 0
    return 'year'
  endif
  if name ==# 'index'
    return 'index'
  endif
  return NoteName(name) ? 'note' : ''
enddef

# 名前をつけたファイル（gn）に使える名前か。数字4つで始まる名前は、日付のためにあける
export def NoteName(name: string): bool
  return name != '' && name !~ '[/\\()\[\]#<>:"|?*[:cntrl:]]' && name !~ '^[. ]' && name !~ ' $' && (name !~ '^\d\{4}' || name =~ '^\d\{14}\%(-\d\+\)\=$') # 数字4つは日付用。14桁は作った日時
enddef

export def Parent(name: string): string
  const kind = Kind(name)
  if kind == 'day'
    const [y, m, d] = [str2nr(name[0 : 3]), str2nr(name[5 : 6]), str2nr(name[8 : 9])]
    if m < 1 || m > 12
      return ''
    endif
    var n = 0
    for at in Weeks(y, m)
      if at <= d
        n += 1
      endif
    endfor
    return printf('%s-w%d', name[0 : 6], n)
  elseif kind == 'week'
    return name[0 : 6]
  elseif kind == 'month'
    return name[0 : 3]
  endif
  return kind == 'year' ? 'index' : ''
enddef

export def Label(name: string): string
  const kind = Kind(name)
  if kind == 'day'
    return name[5 :]
  elseif kind == 'month'
    return str2nr(name[5 :]) .. '月'
  elseif kind == 'week'
    const w = Week(name)
    return printf('第%s週（%d/%d〜%d）', Rows(w[0], w[1], str2nr(name[-1 :])), w[1], w[2], w[3])
  elseif kind == 'year'
    return name .. '年'
  endif
  return name
enddef

# 週の最後の日（2026-12-26）
export def LastDay(name: string): string
  const w = Week(name)
  return printf('%04d-%02d-%02d', w[0], w[1], w[3])
enddef

export def Title(name: string): string
  const kind = Kind(name)
  if kind == 'day'
    return printf('%s（%s）', name, ['日', '月', '火', '水', '木', '金', '土'][Wday(str2nr(name[0 : 3]), str2nr(name[5 : 6]), str2nr(name[8 : 9]))])
  elseif kind == 'week'
    return name[0 : 3] .. '年' .. str2nr(name[5 : 6]) .. '月 ' .. Label(name)
  elseif kind == 'month'
    return name[0 : 3] .. '年' .. Label(name)
  elseif kind == 'index' || kind == 'note'
    return name
  endif
  return name .. '年'
enddef

export def Today(): string
  return strftime('%Y-%m-%d')
enddef
export def Now(): string
  return strftime('%Y-%m-%dT%H:%M:%S')
enddef
def NowZone(): string
  return substitute(strftime('%Y-%m-%dT%H:%M:%S%z'), '\C\(\d\d\)\(\d\d\)$', '\1:\2', '')
enddef

# ---- 行の形
# 目次の行なら [番号, 隠すリンクの終わり, 字下げ]
export def Item(line: string): list<any>
  const e = matchend(line, ITEM)
  if e < 0
    return []
  endif
  return [str2nr(matchstr(line, '\C\[\zs\d\+')), e, matchstr(line, '^\s*')]
enddef
# 箇条書きなら [文字が始まるまでの長さ, 字下げ]
export def Bullet(line: string): list<any>
  const it = Item(line)
  if !empty(it)
    return [it[1], it[2]]
  endif
  const e = matchend(line, '^\s*- ')
  return e < 0 ? [] : [e, matchstr(line, '^\s*')]
enddef
export def Prefix(id: number, ind = ''): string
  return printf('%s- [%d](#%d) ', ind, id, id)
enddef
def MarkId(line: string): number
  const s = matchstr(line, '\C<a id="\zs\d\+\ze"></a>')
  return s == '' ? -1 : str2nr(s)
enddef
export def IsMark(line: string): bool
  return match(line, '\C^<a id="r\?\d\+"></a>$') >= 0
enddef
export def IsThumb(line: string): bool
  return match(line, '\C^\s*!\[サムネイル\]([^)]\+)\s*$') >= 0
enddef
export def ImageLine(line: string): string
  return matchstr(line, '\C^\s*!\[[^\]]*\](\zs[^)]\+\ze)\s*$')
enddef
export def SectionName(line: string): string
  return get(matchlist(line, SECTION), 1, '')
enddef

# 目印 id（'3' や 'r3'）の指す行
export def Target(lines: list<string>, id: string): number
  for i in Span(1, len(lines))
    if stridx(lines[i - 1], '<a id="' .. id .. '"></a>') >= 0
      var at = i
      while at < len(lines) && IsMark(lines[at - 1])
        at += 1
      endwhile
      return at
    endif
  endfor
  return 0
enddef

# lnum 行に飛び先の目印を付ける。[新しい行の並び, 目印の名前]
export def Anchor(lines: list<string>, lnum: number): list<any>
  var above = lnum - 1
  while above > 0 && IsMark(lines[above - 1])
    const id = matchstr(lines[above - 1], '\C"\zsr\d\+\ze"')
    if id != ''
      return [lines, id]
    endif
    above -= 1
  endwhile
  var most = 0
  for l in lines
    most = max([most, str2nr(matchstr(l, '\C<a id="r\zs\d\+\ze"></a>'))])
  endfor
  const id = 'r' .. (most + 1)
  const mark = printf('<a id="%s"></a>', id)
  # 目印の行は画面では空行に見える。すぐ上が空行なら、そこに入れて空行を2つにしない
  if lnum >= 3 && lines[lnum - 2] == '' && lines[lnum - 3] =~ '[^ \t\r]' && !IsMark(lines[lnum - 3])
    var out = copy(lines)
    out[lnum - 2] = mark
    return [out, id]
  endif
  return [insert(copy(lines), mark, lnum - 1), id]
enddef

export def Parse(lines: list<string>): dict<any>
  var toc = 0
  var journal = 0
  const n = len(lines)
  for i in Span(1, n)
    if IsBody(lines[i - 1])
      journal = i
      break
    elseif toc == 0 && lines[i - 1] ==# TOC
      toc = i
    endif
  endfor
  var items: list<dict<any>> = []
  var marks: list<dict<any>> = []
  for i in Span((toc > 0 ? toc : n) + 1, (journal > 0 ? journal : n + 1) - 1)
    const it = Item(lines[i - 1])
    if !empty(it)
      add(items, {lnum: i, id: it[0], empty: !Text(strpart(lines[i - 1], it[1]))})
    endif
  endfor
  for i in Span((journal > 0 ? journal : n) + 1, n)
    const id = MarkId(lines[i - 1])
    if id >= 0
      add(marks, {lnum: i, id: id})
    endif
  endfor
  return {lines: lines, toc: toc, journal: journal, items: items, marks: marks}
enddef

# 区切り（---）で分けた話ごとの、最初の文の行
export def Topics(lines: list<string>): list<number>
  var out: list<number> = []
  var on = false
  var fresh = true
  const headed = Headed(lines)
  for i in Span(1, len(lines))
    const l = lines[i - 1]
    if IsBody(l)
      on = true
    elseif on && (match(l, '^\s*---\+\s*$') >= 0 || headed && IsHead(l))
      fresh = true
    elseif on && fresh && Text(l) && !IsMark(l)
      add(out, i)
      fresh = false
    endif
  endfor
  return out
enddef

# 区切り（---）で分けた話ごとの、最後の文の行（} の行き先）
export def Ends(lines: list<string>): list<number>
  var out: list<number> = []
  var on = false
  var last = 0
  const headed = Headed(lines)
  for i in Span(1, len(lines))
    const l = lines[i - 1]
    if IsBody(l)
      on = true
    elseif on && (match(l, '^\s*---\+\s*$') >= 0 || headed && IsHead(l))
      if last > 0
        add(out, last)
      endif
      last = 0
    elseif on && Text(l) && !IsMark(l)
      last = i
    endif
  endfor
  if last > 0
    add(out, last)
  endif
  return out
enddef

# 目印 id の区切りの [最初の行, 最後の行, 何番目]
export def Chunk(d: dict<any>, id: number): list<number>
  for i in range(len(d.marks))
    if d.marks[i].id == id
      const m = d.marks[i].lnum
      const first = IsMark(d.lines[m - 1]) ? m + 1 : m
      var last = i + 1 < len(d.marks) ? d.marks[i + 1].lnum - 1 : len(d.lines)
      while last > first && !Text(L(d.lines, last))
        last -= 1
      endwhile
      return [first, last, i]
    endif
  endfor
  return []
enddef

def IsParent(line: string): bool
  const n = matchstr(line, '\C^\[.\{-}\](\zs[A-Za-z0-9-]\+\ze\.md)$')
  return n != '' && Kind(n) != ''
enddef

# 名前をつけたファイルに「# 目次」と「# 本文」が無ければ、名前と、作った所へのリンクの下に作る。
# 返すのは [新しい行, 下へずれた最初の行（元の番号。何も変えなければ 0）]
export def EnsureBody(lines: list<string>): list<any>
  const d = Parse(lines)
  if d.journal > 0
    return [lines, 0]
  endif
  const n = len(lines)
  const IsGap = (i: number): bool => i <= n && !Text(lines[i - 1])
  if d.toc > 0
    var at = d.toc + 1
    while IsGap(at) || (at <= n && !empty(Item(lines[at - 1])))
      at += 1
    endwhile
    var new = slice(lines, 0, at - 1)
    if Text(new[-1])
      add(new, '')
    endif
    return [new + [BODY, ''] + slice(lines, at - 1), at]
  endif
  var head = L(lines, 1) =~# '^# ' ? 1 : 0
  var at = head + 1
  while IsGap(at)
    at += 1
  endwhile
  if head == 1 && L(lines, at) =~# '^\[[^\]]*\]([^)]*\.md[#r0-9]*)$'
    head = at
    at += 1
    while IsGap(at)
      at += 1
    endwhile
  endif
  return [slice(lines, 0, head) + (head > 0 ? [''] : []) + [TOC, '', BODY, ''] + slice(lines, at - 1), at]
enddef
# 日のファイルで、row 行のあるブロックの番号（目印がまだ無ければ、付けた時の番号）。本文より上なら 0
export def BlockAt(lines: list<string>, row: number, size: number): number
  const d = Parse(lines)
  if d.journal == 0 || row < d.journal
    return 0
  endif
  const marked = EnsureMarks(lines, size)
  const full = empty(marked) ? lines : marked
  var at: dict<number> = {}
  for m in Parse(full).marks
    at[m.lnum] = m.id
  endfor
  var k = 1
  var hit = 0
  var i = 0
  for l in full
    i += 1
    if k <= len(lines) && lines[k - 1] ==# l
      k += 1
    endif
    if has_key(at, i)
      const from = IsMark(l) ? k : k - 1
      if hit == 0 || from <= row
        hit = at[i]
      endif
    endif
  endfor
  return hit
enddef
# ファイル name の名前（「# 名前」）を変えた時に、表示名が前の名前のままのリンクを直す。own なら「# 名前」も
export def Retitled(lines: list<string>, name: string, old: string, new: string, own: bool): list<string>
  const Sub = (l: string, a: string, b: string): string => join(split(l, '\C\V' .. escape(a, '\'), true), b)
  var out: list<string> = []
  var head = !own
  for l0 in lines
    var l = l0
    for tail in [')', '#']
      l = Sub(l, '[' .. old .. '](' .. name .. '.md' .. tail, '[' .. new .. '](' .. name .. '.md' .. tail)
    endfor
    if !head && l ==# '# ' .. old
      l = '# ' .. new
      head = true
    endif
    add(out, l)
  endfor
  return out
enddef
# gn で作ったファイルの名前（「# 名前」）。ほかのファイルは、そのままファイル名
export def NoteTitle(name: string, lines: list<string>): string
  if Kind(name) != 'note'
    return name
  endif
  for l in lines
    if l =~# '^# .'
      return strpart(l, 2)
    endif
  endfor
  return name
enddef
# gn で作る、まだ名前をつけていないファイルの名前か
export def Untitled(name: string): bool
  return name =~# '^\%(\d\{14}\|無題-\d\{8}-\d\{6}\)\%(-\d\+\)\=$'
enddef

# 一番上の決まった行の [YAML の終わり, 全体の終わり]
export def Head(lines: list<string>): list<number>
  var yaml = 0
  if L(lines, 1) ==# '---'
    for i in Span(2, min([len(lines), 30]))
      if lines[i - 1] ==# '---'
        yaml = i
        break
      endif
    endfor
  endif
  var last = yaml
  if match(L(lines, last + 1), '\C^# \%(\d\{4}\|index[A-Za-z0-9]\@!\)') >= 0
    last += 1
  endif
  if IsParent(L(lines, last + 1))
    last += 1
  endif
  return [yaml, last]
enddef

def HeadLines(name: string, title = ''): list<string>
  const p = Parent(name)
  var out = [title != '' ? title : '# ' .. Title(name)]
  if p != ''
    add(out, printf('[%s](%s.md)', Label(p), p))
  endif
  return out
enddef

export def NewDay(name: string): list<string>
  return ['---', 'created: ' .. NowZone(), '---'] + HeadLines(name) + ['', JOURNAL, '']
enddef

export def Created(path: string, name: string): string
  if getftime(path) < 0
    return NowZone()
  endif
  return Kind(name) == 'day' ? name : strftime('%Y-%m-%d', getftime(path))
enddef

export def EnsureHead(lines: list<string>, name: string, created: string): list<string>
  const [yaml, last] = Head(lines)
  var new = yaml > 0 ? lines[0 : yaml - 1] : ['---', 'created: ' .. created, '---']
  if yaml > 0 && match(lines[1 : yaml - 2], '\C^created:') < 0
    insert(new, 'created: ' .. created, 1)
  endif
  const title = '# ' .. Title(name)
  const old = L(lines, yaml + 1)
  var keep = stridx(old, title) == 0 ? old : ''
  if keep == '' && Kind(name) == 'week' # 週の数え方が変わっても、後ろに書き足した言葉は残す
    const rest = matchlist(old, '^# \d\{4}年\d\+月 第.\{-}週（.\{-}）\(.*\)$')
    keep = empty(rest) ? '' : title .. rest[1]
  endif
  new += HeadLines(name, keep)
  if last > 0 && new == lines[0 : last - 1]
    return lines
  endif
  if last == 0 && Text(L(lines, 1))
    add(new, '')
  endif
  return new + lines[last :]
enddef

# ジャーナルに size 行ごとの目印を入れる。前からある目印は動かさない。まだ何も書いていなければ []
# upto があれば、その番号までしか付けない
export def EnsureMarks(lines0: list<string>, size: number, upto = 0): list<string>
  var lines = copy(lines0)
  var d = Parse(lines)
  if d.journal == 0
    const top = Head(lines)[1]
    extend(lines, top > 0 ? ['', JOURNAL, ''] : [JOURNAL, ''], top)
    d = Parse(lines)
  endif
  var most = 0
  for x in d.items + d.marks
    most = max([most, x.id])
  endfor
  var last = 0
  for i in reverse(Span(d.journal + 1, len(lines)))
    if Text(lines[i - 1]) && !IsMark(lines[i - 1])
      last = i
      break
    endif
  endfor
  if last == 0
    return []
  endif
  var pos = d.journal + 1
  if !empty(d.marks)
    const l = d.marks[-1].lnum
    pos = (IsMark(lines[l - 1]) ? l + 1 : l) + size
  else
    # 一番上の区切りは飛ばして、最初の文の上に
    while pos <= last && (!Text(lines[pos - 1]) || IsRule(lines[pos - 1]))
      pos += 1
    endwhile
  endif
  var at: list<number> = []
  while pos <= last
    # 「---」のすぐ上と、サムネイルとタイトルの間には置かない
    while pos <= last && pos > d.journal + 1 && (match(lines[pos - 1], '^\s*[-=]\+\s*$') >= 0 || IsThumb(lines[pos - 2]))
      pos += 1
    endwhile
    if pos > last
      break
    endif
    add(at, pos)
    pos += size
  endwhile
  for i in range(len(at) - 1, 0, -1)
    if upto == 0 || most + i + 1 <= upto
      insert(lines, printf('<a id="%d"></a>', most + i + 1), at[i] - 1)
    endif
  endfor
  return lines
enddef

# row から始まる画面に目印を付けるなら、どの行の上か（無ければ 0）。空行は飛ばす。
# 「---」のすぐ上と、サムネイルとタイトルの間には置けないので、少し上（無理なら下）にする
export def Place(lines: list<string>, row0: number, from: number): number
  const n = len(lines)
  var row = row0
  while row <= n && !Text(lines[row - 1])
    row += 1
  endwhile
  const Bad = (r: number): bool => match(lines[r - 1], '^\s*[-=]\+\s*$') >= 0 || (r > 1 && IsThumb(lines[r - 2]))
  if row > n || !Bad(row)
    return row > n ? 0 : row
  endif
  var up = row
  while up > from && Bad(up)
    up -= 1
  endwhile
  if up > from
    return up
  endif
  while row <= n && Bad(row)
    row += 1
  endwhile
  return row > n ? 0 : row
enddef
# lnum 行の上に、次の番号の目印を付ける。[新しい並び, 番号]
export def AddMark(lines: list<string>, lnum: number): list<any>
  const d = Parse(lines)
  var id = 1
  for x in d.items + d.marks
    id = max([id, x.id + 1])
  endfor
  return [insert(copy(lines), printf('<a id="%d"></a>', id), lnum - 1), id]
enddef
# 目印 id の行を消す（まだどこからも指されていないものだけに使う）
export def DropMark(lines: list<string>, id: number): list<string>
  const i = index(lines, printf('<a id="%d"></a>', id))
  return i < 0 ? lines : filter(copy(lines), (k, _) => k != i)
enddef
# 目次や本文から指されている、一番大きい番号。name はこの日の名前。own = 0 ならほかのファイルの中身
export def Used(lines: list<string>, name: string, own = true): number
  var most = 0
  for l in lines
    const it = own ? Item(l) : []
    if !empty(it) && Text(strpart(l, it[1]))
      most = max([most, it[0]])
    endif
    var at = 0
    while true
      const m = matchlist(l, '\](' .. name .. '\.md#\(\d\+\))', at)
      if empty(m)
        break
      endif
      most = max([most, str2nr(m[1])])
      at = matchend(l, '\](' .. name .. '\.md#\(\d\+\))', at)
    endwhile
  endfor
  return most
enddef

export def EnsureToc(lines: list<string>): list<string>
  const d = Parse(lines)
  return d.toc > 0 || d.journal == 0 ? lines : extend(copy(lines), [TOC, ''], d.journal - 1)
enddef

# 目次の id の所に空の行を足す。[新しい並び, 足した行]
export def AddItem(lines: list<string>, id: number, ind = ''): list<any>
  const d = Parse(lines)
  var after = d.toc
  for it in d.items
    if it.id <= id
      after = it.lnum
    endif
  endfor
  const above = Item(L(lines, after))
  const deep = empty(above) ? 0 : len(above[2]) + len(INDENT)
  return [insert(copy(lines), Prefix(id, strpart(ind, 0, deep)), after), after + 1]
enddef

# 書かなかった行を片付ける。目次が空なら見出しごと消す
export def Clean(lines0: list<string>): list<string>
  var lines = copy(lines0)
  var d = Parse(lines)
  if d.journal == 0
    return filter(lines, (_, l) => match(l, '^\s*-\s*$') < 0)
  endif
  for it in reverse(copy(d.items))
    if it.empty
      remove(lines, it.lnum - 1)
    endif
  endfor
  d = Parse(lines)
  if d.toc > 0 && (d.toc + 1 > d.journal - 1 || match(lines[d.toc : d.journal - 2], NB) < 0)
    remove(lines, d.toc - 1, d.journal - 2)
  endif
  return lines
enddef

# 上のファイルに、下のファイルへのリンクの見出しを足す
export def AddSection(lines0: list<string>, name: string): list<string>
  var lines = copy(lines0)
  const head = printf('# [%s](%s.md)', Label(name), name)
  var before = 0
  for i in Span(1, len(lines))
    const t = SectionName(lines[i - 1])
    if t ==# name
      lines[i - 1] = head .. strpart(lines[i - 1], matchend(lines[i - 1], SECTION))
      return lines
    elseif t != '' && t ># name && before == 0
      before = i
    endif
  endfor
  if before > 0
    return extend(lines, [head, ''], before - 1)
  endif
  while !empty(lines) && !Text(lines[-1])
    remove(lines, -1)
  endwhile
  return lines + (empty(lines) ? [head] : ['', head])
enddef

# 見出しの行と、その中で最後に書いてある行
export def Section(lines: list<string>, name: string): list<number>
  var head = 0
  var last = 0
  for i in Span(1, len(lines))
    const l = lines[i - 1]
    if head > 0 && l =~# '^# '
      break
    endif
    if SectionName(l) ==# name
      head = i
      last = i
    endif
    if head > 0 && Text(l)
      last = i
    endif
  endfor
  return head > 0 ? [head, last] : []
enddef

# ---- 差分。[前の始まり, 前の行数, 後の始まり, 後の行数]。行数が 0 の時の始まりは、そのすぐ前の行
def Hunks(a: list<string>, b: list<string>): list<list<number>>
  if exists('*diff')
    return mapnew(call('diff', [a, b, {output: 'indices'}]), (_, h) => [h.from_idx + (h.from_count > 0 ? 1 : 0), h.from_count, h.to_idx + (h.to_count > 0 ? 1 : 0), h.to_count])
  endif
  return PlainHunks(a, b)
enddef
# diff() の無い Vim 用。前後の同じ所を除いて、残りの一番長い共通の並びを探す
export def PlainHunks(a: list<string>, b: list<string>): list<list<number>>
  const [n, m] = [len(a), len(b)]
  var p = 0
  while p < n && p < m && a[p] ==# b[p]
    p += 1
  endwhile
  var s = 0
  while s < n - p && s < m - p && a[n - 1 - s] ==# b[m - 1 - s]
    s += 1
  endwhile
  const [x, y] = [n - p - s, m - p - s]
  if x == 0 && y == 0
    return []
  endif
  const One = (sa: number, ca: number, sb: number, cb: number): list<number> => [sa + (ca > 0 ? 1 : 0), ca, sb + (cb > 0 ? 1 : 0), cb]
  if x == 0 || y == 0 || x * y > 4000000
    return [One(p, x, p, y)]
  endif
  var t: list<list<number>> = [repeat([0], y + 1)]
  for i in range(x - 1, 0, -1)
    var row = repeat([0], y + 1)
    const below = t[0]
    const l = a[p + i]
    for j in range(y - 1, 0, -1)
      row[j] = l ==# b[p + j] ? below[j + 1] + 1 : below[j] >= row[j + 1] ? below[j] : row[j + 1]
    endfor
    insert(t, row)
  endfor
  var out: list<list<number>> = []
  var [i, j] = [0, 0]
  while i < x || j < y
    if i < x && j < y && a[p + i] ==# b[p + j]
      i += 1
      j += 1
      continue
    endif
    const [si, sj] = [i, j]
    while (i < x || j < y) && !(i < x && j < y && a[p + i] ==# b[p + j])
      if i < x && (j >= y || t[i + 1][j] >= t[i][j + 1])
        i += 1
      else
        j += 1
      endif
    endwhile
    add(out, One(p + si, i - si, p + sj, j - sj))
  endwhile
  return out
enddef

# base から theirs への変更を、mine に入れる。同じ所を両方が書き換えていたら、空でない ok = false
export def Merge(base: list<string>, mine: list<string>, theirs: list<string>): dict<any>
  const own = Hunks(base, mine)
  var out = copy(mine)
  for t in reverse(Hunks(base, theirs))
    const [s, c] = [t[0], t[1]]
    const at = c == 0 ? s : s - 1
    var shift = 0
    for m in own
      const [ms, mc] = [m[0], m[1]]
      const last = mc == 0 ? ms : ms + mc - 1
      const before = mc == 0 ? ms : ms - 1
      if last <= at
        shift += m[3] - mc
      elseif before < at + c
        return {ok: false, lines: mine}
      endif
    endfor
    const first = at + shift
    if c > 0
      remove(out, first, first + c - 1)
    endif
    if t[3] > 0
      extend(out, theirs[t[2] - 1 : t[2] + t[3] - 2], first)
    endif
  endfor
  return {ok: true, lines: out}
enddef

# ---- 行ごとの時刻 [{t: 文字, c: 時刻}]。日のジャーナルの行の、記号の後ろに入る
const TAG = '\C^<time datetime="\(\d\{4}-\d\d-\d\dT\d\d:\d\d:\d\d\)"></time>'
def Lead(l: string): number
  for p in ['^\s*[-*+] \+', '^\s*\d\+[.)] \+', '^#\+ \+', '^\s*>[> ]*', '^ \+']
    const e = matchend(l, p)
    if e >= 0
      return e
    endif
  endfor
  return 0
enddef
def Split(l: string): dict<string>
  if stridx(l, '<time ') < 0
    return {t: l, c: ''}
  endif
  const n = Lead(l)
  const m = matchlist(strpart(l, n), TAG)
  return empty(m) ? {t: l, c: ''} : {t: strpart(l, 0, n) .. strpart(l, n + len(m[0])), c: m[1]}
enddef
def Allowed(lines: list<string>): list<bool>
  var out: list<bool> = []
  var on = false
  var fence = ''
  for l in lines
    var ok = false
    const f = matchstr(l, '^ \{,3}\zs\%(```\+\|\~\~\~\+\)')
    if l ==# JOURNAL && fence == ''
      on = true
    elseif on && f != ''
      if fence == ''
        fence = f
      elseif f[0] ==# fence[0] && len(f) >= len(fence)
        fence = ''
      endif
    elseif on && fence == ''
      ok = Text(l) && !IsMark(l) && match(l, '^\s*[-*_=][-*_= ]\+$') < 0 && match(l, '^    ') < 0 && match(l, '^ *\t') < 0 && match(l, '^\s*[|<]') < 0
    endif
    add(out, ok)
  endfor
  return out
enddef
export def Texts(e: list<dict<string>>): list<string>
  return mapnew(e, (_, x) => x.t)
enddef
export def Entries(raw: list<string>): list<dict<string>>
  return mapnew(raw, (_, l) => Split(l))
enddef
export def Join(e: list<dict<string>>): list<string>
  const ok = Allowed(Texts(e))
  const out = mapnew(e, (i, x) => {
    if x.c == '' || !ok[i]
      return x.t
    endif
    const n = Lead(x.t)
    return strpart(x.t, 0, n) .. '<time datetime="' .. x.c .. '"></time>' .. strpart(x.t, n)
  })
  return ToDisk(out, mapnew(e, (_, x) => x.t))
enddef
# 行ごとに、出す時刻。時刻を付けない行は '-'
export def Shown(e: list<dict<string>>): list<string>
  const ok = Allowed(Texts(e))
  return mapnew(e, (i, x) => ok[i] ? x.c : '-')
enddef
# 一番新しく書いた行。無ければ 0
export def Latest(e: list<dict<string>>): number
  var at = 0
  var best = ''
  var i = 0
  for t in Shown(e)
    i += 1
    if t != '' && t != '-' && t >=# best
      best = t
      at = i
    endif
  endfor
  return at
enddef
# 中身が lines になった時の、行ごとの時刻。gone は消えた行の時刻の控え（書き換わる）
export def Update(prev: list<dict<string>>, lines: list<string>, now: string, gone: dict<string>): list<dict<string>>
  const hunks = Hunks(Texts(prev), lines)
  for h in hunks
    for k in Span(h[0], h[0] + h[1] - 1)
      if Text(prev[k - 1].t)
        gone[prev[k - 1].t] = prev[k - 1].c
      endif
    endfor
  endfor
  var out: list<dict<string>> = []
  var a = 1
  for h in hunks
    const [sa, ca, sb, cb] = h
    while a <= (ca == 0 ? sa : sa - 1)
      add(out, prev[a - 1])
      a += 1
    endwhile
    var n = 0
    for k in range(cb)
      const l = lines[sb + k - 1]
      var p: dict<string> = {}
      if ca == cb
        p = prev[sa + k - 1]
      else
        const c1 = strcharpart(l, 0, 1)
        for j in Span(n, ca - 1)
          if c1 != '' && stridx(prev[sa + j - 1].t, c1) == 0
            p = prev[sa + j - 1]
            n = j + 1
            break
          endif
        endfor
      endif
      add(out, {t: l, c: !Text(l) ? '' : has_key(gone, l) ? gone[l] : !empty(p) && Text(p.t) ? p.c : now})
    endfor
    a += ca
  endfor
  while a <= len(prev)
    add(out, prev[a - 1])
    a += 1
  endwhile
  return out
enddef

# ---- 目次の行は、ファイルでは文そのものがリンク「- [文](#1)」。開いている間の中身は「- [1](#1) 文」で持つ
export def PlainTitle(s: string): string
  return trim(substitute(substitute(s, '!\?\[\([^\]]*\)\]([^)]*)', '\1', 'g'), '[\[\]]', '', 'g'))
enddef
def Linkable(t: string): bool
  if t == '' || t =~ '^\s' || t =~ '\s$' || t =~ '\\$' || stridx(t, '](') >= 0
    return false
  endif
  var depth = 0
  for c in split(substitute(t, '[^\[\]]', '', 'g'), '\zs')
    depth += c == '[' ? 1 : -1
    if depth < 0
      return false
    endif
  endfor
  return depth == 0
enddef
def TocMap(lines: list<string>, F: func(string): string): list<string>
  var out: list<string> = []
  var on = false
  for l in lines
    if IsBody(l)
      on = false
    endif
    add(out, on ? F(l) : l)
    if l ==# TOC
      on = true
    endif
  endfor
  return out
enddef
# 「##」の見出しへの目次の行。F(頭, リンク先, 今の見出しの slug) が '' でなければ、その行にする
def HeadingLinks(lines: list<string>, plain: list<string>, F: func(string, string, string): string): list<string>
  const clean = mapnew(plain, (_, l) => substitute(l, '<time datetime="[^"]*"></time>', '', 'g'))
  const all = Anchors(clean)
  var by: dict<list<string>> = {}
  for a in all
    const k = 'k' .. a.title
    by[k] = add(get(by, k, []), a.slug)
  endfor
  var seen: dict<number> = {}
  var n = 0
  return TocMap(lines, (l: string): string => {
    const m = matchlist(l, '^\(\s*- \[\(.*\)\](#\)\([^)]*\))$')
    if empty(m) || m[3] =~ '^\d\+$'
      return l
    endif
    const k = 'k' .. m[2]
    seen[k] = get(seen, k, 0) + 1
    n += 1
    var slug = get(get(by, k, []), seen[k] - 1, '')
    if slug == ''
      slug = n <= len(all) ? all[n - 1].slug : ''
    endif
    return F(m[1], m[3], slug) ?? l
  })
enddef
def Fill(head: string, url: string, slug: string): string
  return url == '' && slug != '' ? head .. slug .. ')' : ''
enddef
# 画面の中の形の行 row を、リンク先を付けた形にする
export def WithUrl(lines: list<string>, row: number): string
  return HeadingLinks(lines, lines, Fill)[row - 1]
enddef
export def ToDisk(lines: list<string>, plain: list<string> = []): list<string>
  return TocMap(HeadingLinks(lines, empty(plain) ? lines : plain, Fill), (l: string): string => {
    const it = Item(l)
    if empty(it)
      return l
    endif
    const t = strpart(l, it[1])
    return !Linkable(t) || t ==# string(it[0]) ? l : printf('%s- [%s](#%d)', it[2], t, it[0])
  })
enddef
export def FromDisk(lines: list<string>): list<string>
  const short = HeadingLinks(lines, lines, (head: string, url: string, slug: string): string => url ==# slug && slug != '' ? head .. ')' : '')
  return TocMap(short, (l: string): string => {
    const old = matchlist(l, '^\s*- \[\(\d\+\)\](#\(\d\+\))')
    if !empty(old) && old[1] ==# old[2]
      return l
    endif
    const m = matchlist(l, '^\(\s*\)- \[\(.*\)\](#\(\d\+\))$')
    return !empty(m) && Linkable(m[2]) ? Prefix(str2nr(m[3]), m[1]) .. m[2] : l
  })
enddef
# 前の形の目次が残っている日を、控えを取ってからまとめて直す。返すのは伝える言葉の元（'' = 何もしない）
export def Migrate(dir: string, backup: string): string
  var todo: dict<list<string>> = {}
  for p in glob(dir .. '/*.md', true, true)
    const f = fnamemodify(p, ':t')
    if Kind(fnamemodify(p, ':t:r')) == 'day'
      const raw = RawFile(p)
      const new = ToDisk(raw)
      if new != raw
        todo[f] = new
      endif
    endif
  endfor
  if empty(todo)
    return ''
  endif
  const keep = backup .. '/toc-' .. strftime('%Y%m%d-%H%M%S')
  mkdir(keep, 'p')
  for f in keys(todo)
    if writefile(readfile(dir .. '/' .. f, 'b'), keep .. '/' .. f, 'b') != 0
      throw 'almanote: ' .. keep
    endif
  endfor
  for [f, new] in items(todo)
    Write(dir .. '/' .. f, new)
  endfor
  return keep
enddef

# ---- ファイル
export def Raw(path: string): list<string>
  return FromDisk(RawFile(path))
enddef
# ファイルそのままの行
export def RawFile(path: string): list<string>
  var l = readfile(path, 'b')
  if len(l) > 1 && l[-1] == ''
    remove(l, -1)
  endif
  return empty(l) ? [''] : l
enddef
# 途中で切れたファイルが残らないように、別名で書いてから置き換える
export def Write(path: string, lines: list<string>)
  mkdir(fnamemodify(path, ':h'), 'p')
  const real = resolve(path)
  const tmp = real .. '.tmp' .. getpid()
  if writefile(lines + [''], tmp, 'b') != 0
    throw 'almanote: ' .. tmp
  endif
  if filereadable(real)
    setfperm(tmp, getfperm(real))
  endif
  if rename(tmp, real) != 0
    delete(tmp)
    throw 'almanote: ' .. real
  endif
enddef
# name から上へ、親のファイルに name へのリンクがあるようにする
export def Link(dir: string, name0: string)
  var name = name0
  var p = Parent(name)
  while p != ''
    const path = dir .. '/' .. p .. '.md'
    const old = filereadable(path) ? Texts(Entries(Raw(path))) : ['']
    const new = EnsureHead(AddSection(old, name), p, Created(path, p))
    if new != old
      Write(path, new)
    endif
    name = p
    p = Parent(p)
  endwhile
enddef

# ---- 話ごとの目次（ga / gA）。目次に入れた話は、上の区切りが「----」になる。まだなら「---」
# 1つの話に名前をいくつも付けられる。線の本数で数を表す（---- は1つ、----- は2つ）
# 日のファイルの「##」の形: 見出しが区切りと名前を兼ね、目次は見出しを写して作る
export def IsHead(l: string): bool
  return l =~# '^##\+\s*$\|^##\+[ \t]'
enddef
export def HeadName(l: string): string
  return trim(substitute(l, '^##\+', '', ''))
enddef
def DayJournal(lines: list<string>): number
  var day = false
  for i in Span(1, len(lines))
    if lines[i - 1] =~# '^# \d\d\d\d-\d\d-\d\d'
      day = true
    endif
    if lines[i - 1] ==# JOURNAL
      return day ? i : 0
    endif
  endfor
  return 0
enddef
export def Headed(lines: list<string>): bool
  const at = DayJournal(lines)
  return at > 0 && indexof(lines[at :], (_, l) => IsHead(l)) >= 0
enddef
export def HeadingDay(lines: list<string>): bool
  const at = DayJournal(lines)
  if at == 0
    return false
  endif
  var rule = false
  for l in lines[at :]
    if IsHead(l)
      return true
    endif
    if l =~# '^[ \t]*---\+[ \t]*$'
      rule = true
    endif
  endfor
  return !rule
enddef
def Slug(t: string): string
  var s = substitute(tolower(t), '\C[!-,./:-@\[-\^`{-~]', '', 'g')
  s = substitute(s, '[。、！？「」『』（）・…：；，．]', '', 'g')
  s = substitute(s, '[ \t]', '-', 'g')
  return s =~# '^\d*$' ? s .. '-h' : s
enddef
export def Anchors(lines: list<string>): list<dict<any>>
  var out: list<dict<any>> = []
  var seen: dict<number> = {}
  const at = DayJournal(lines)
  if at == 0
    return out
  endif
  for i in Span(at + 1, len(lines))
    const l = lines[i - 1]
    if IsHead(l) && HeadName(l) != ''
      const title = PlainTitle(HeadName(l))
      const s = Slug(title)
      const k = 'k' .. s
      const n = get(seen, k, 0)
      seen[k] = n + 1
      add(out, {row: i, depth: min([len(matchstr(l, '^#\+')) - 2, DEPTH - 1]), title: title, slug: n > 0 ? s .. '-' .. n : s})
    endif
  endfor
  return out
enddef
# 目次の見出しへのリンクを、今の見出しに合わせる。番号の目次の行は、そのまま残す。
# 「---」と番号の目次がある前の形の日は、触らない
export def HeadingToc(lines: list<string>): list<string>
  if !Headed(lines)
    return lines
  endif
  const d = Parse(lines)
  if !empty(d.items) && indexof(lines[d.journal :], (_, l) => l =~# '^[ \t]*---\+[ \t]*$') >= 0
    return lines
  endif
  var items: list<string> = []
  for a in Anchors(lines)
    if a.title != ''
      add(items, printf('%s- [%s](#)', repeat(INDENT, a.depth), a.title))
    endif
  endfor
  if d.toc == 0 && empty(items)
    return lines
  endif
  var kept: list<string> = []
  for i in Span((d.toc > 0 ? d.toc : d.journal) + 1, d.journal - 1)
    const l = lines[i - 1]
    if l =~ '[^ \t\r]' && (!empty(Item(l)) || l !~# '^\s*- \[.*\](#[^)]*)\s*$')
      add(kept, l)
    endif
  endfor
  var out = slice(lines, 0, d.toc > 0 ? d.toc : d.journal - 1)
  if d.toc == 0
    add(out, TOC)
  endif
  add(out, '')
  for group in [items, kept]
    if !empty(group)
      extend(out, group)
      add(out, '')
    endif
  endfor
  extend(out, lines[d.journal - 1 :])
  return out ==# lines ? lines : out
enddef
export def IsRule(l: string): bool
  return match(l, '^[ \t]*---\+[ \t]*$') >= 0
enddef
# 区切りで分けた話 {first, last: 最初と最後の文の行, rule: 上の区切りの行（無ければ 0）, done:「----」か, id: 始まりのあるブロック（無ければ 0）}
export def Sections(lines: list<string>): list<dict<any>>
  const d = Parse(lines)
  var out: list<dict<any>> = []
  if d.journal == 0
    return out
  endif
  var rule = 0
  var open = false
  var m = 0
  const headed = Headed(lines)
  var names = 0
  var heads = false
  for i in Span(d.journal + 1, len(lines))
    while m < len(d.marks) && d.marks[m].lnum <= i
      m += 1
    endwhile
    const l = lines[i - 1]
    if headed && IsHead(l)
      if !heads
        rule = i
        open = false
        names = 0
        heads = true
      endif
      if HeadName(l) != ''
        names += 1
      endif
    elseif IsRule(l)
      rule = i
      open = false
      names = 0
      heads = false
    elseif Text(l) && !IsMark(l)
      heads = false
      if !open
        var n = 0
        if rule > 0
          n = IsHead(lines[rule - 1]) ? names : max([0, len(matchstr(lines[rule - 1], '-\+')) - 3])
        endif
        add(out, {first: i, last: i, rule: rule, done: n > 0, n: n, id: m > 0 ? d.marks[m - 1].id : 0})
        open = true
      endif
      out[-1].last = i
    endif
  endfor
  return out
enddef
# 目次の、一番上の段の行。番号 → [{lnum, text}]
def Tops(lines: list<string>): dict<list<dict<any>>>
  var out: dict<list<dict<any>>> = {}
  for it in Parse(lines).items
    const x = Item(lines[it.lnum - 1])
    if !it.empty && x[2] == ''
      out[it.id] = get(out, it.id, []) + [{lnum: it.lnum, text: strpart(lines[it.lnum - 1], x[1])}]
    endif
  endfor
  return out
enddef
# 番号 → 「----」の付いた話の番号（0 から。名前の数だけ繰り返す）
def Greens(secs: list<dict<any>>): dict<list<number>>
  var out: dict<list<number>> = {}
  for i in range(len(secs))
    if secs[i].done
      out[secs[i].id] = get(out, secs[i].id, []) + repeat([i], secs[i].n)
    endif
  endfor
  return out
enddef
# 話ごとに、もう目次に入っているか。「----」の無いブロックに目次だけある時（前の版・画面版で書いた分）は、そのブロックの話は全部入っているとみなす。
# growing（今日）なら、最後のブロックはまだ伸びるので、みなさない
export def Done(lines: list<string>, growing: bool): list<bool>
  const secs = Sections(lines)
  const marks = Parse(lines).marks
  const [t, g] = [Tops(lines), Greens(secs)]
  const last = empty(marks) ? -1 : marks[-1].id
  return mapnew(secs, (_, s): bool => {
    const [n, k] = [len(get(t, s.id, [])), len(get(g, s.id, []))]
    return s.done || (n > k && (s.rule == 0 || k == 0) && !(growing && last == s.id))
  })
enddef
# lnum 行のある話の番号（0 から。無ければ -1）。区切りの上にいれば、その下の話
export def SectionOf(lines: list<string>, lnum: number): number
  const secs = Sections(lines)
  const headed = Headed(lines)
  for i in range(len(secs))
    var to = len(lines)
    for k in Span(secs[i].last + 1, len(lines))
      if IsRule(lines[k - 1]) || headed && IsHead(lines[k - 1])
        to = k - 1
        break
      endif
    endfor
    if lnum >= secs[i].rule && lnum <= to
      return i
    endif
  endfor
  return -1
enddef
# 話の初めの n 文字。行の頭の記号・リンクの先・画像は除く
export def FirstWords(lines: list<string>, s: dict<any>, n: number): string
  var out = ''
  for i in Span(s.first, s.last)
    var l = substitute(lines[i - 1], '\C<a id="r\?\d\+"></a>', '', 'g')
    if match(l, '^[ \t]*!\[[^\]]*\]([^)]\+)[ \t]*$') >= 0
      continue
    endif
    for p in ['^[ \t]\+', '^[-*+][ \t]\+', '^\d\+[.)][ \t]\+', '^#\+[ \t]\+', '^>[> \t]*']
      l = substitute(l, p, '', '')
    endfor
    # 文の始まる前の、リンクと画像だけの行は飛ばす
    if out == '' && substitute(l, '!\?\[[^\]]*\]([^)]*)', '', 'g') !~ '[^ \t\r]'
      continue
    endif
    l = substitute(l, '\[\([^\]]*\)\]([^)]*)', '\1', 'g')
    l = substitute(substitute(l, '\*\*', '', 'g'), '`', '', 'g')
    l = substitute(l, '[ \t\r]\+$', '', '')
    if l != ''
      out ..= (match(out, '[!-~]$') >= 0 && match(l, '^[!-~]') >= 0 ? ' ' : '') .. l
      if strchars(out) >= n
        break
      endif
    endif
  endfor
  return substitute(strcharpart(out, 0, n), '[ \t]\+$', '', '')
enddef
# ジャーナルの一番上に、区切りを足す
export def TopRule(lines: list<string>, rule: string): list<string>
  var j = -1
  for k in range(len(lines))
    if IsBody(lines[k])
      j = k
      break
    endif
  endfor
  if j < 0
    return lines
  endif
  const n = len(lines)
  const gap = j + 1
  var at = gap
  while at < n && !Text(lines[at])
    at += 1
  endwhile
  if at >= n
    at = min([at, gap + 1]) # まだ何も無ければ、書く行は下に残す
  endif
  return extend(copy(lines), (at == gap ? [''] : []) + [rule, ''], at)
enddef
# 話 i の上の区切りを、入れた（on）・まだ、の形にする
export def SetRule(lines: list<string>, i: number, on: bool): list<string>
  const s = Sections(lines)[i]
  if s.rule == 0
    return on ? TopRule(lines, '----') : lines
  endif
  if on && s.done
    return lines # 名前の数は変えない
  endif
  if s.rule > 0 && IsHead(lines[s.rule - 1])
    return lines # 「##」の日は、見出しがそのまま区切り
  endif
  var out = copy(lines)
  out[s.rule - 1] = on ? '----' : '---'
  return out
enddef
# 話 i の上の区切りを、名前 n 個の形にする
def SetCount(lines: list<string>, i: number, n: number): list<string>
  const s = Sections(lines)[i]
  const rule = n > 0 ? repeat('-', 3 + n) : '---'
  if s.rule == 0
    return n > 0 ? TopRule(lines, rule) : lines
  endif
  if s.rule > 0 && IsHead(lines[s.rule - 1])
    return lines # 「##」の日は、見出しがそのまま区切り
  endif
  var out = copy(lines)
  out[s.rule - 1] = rule
  return out
enddef
# 話 i の、目次の行の並び。どれか決められなければ空
export def Entries2(lines: list<string>, i: number): list<number>
  const secs = Sections(lines)
  const t = get(Tops(lines), secs[i].id, [])
  const g = get(Greens(secs), secs[i].id, [])
  var out: list<number> = []
  if len(t) == len(g)
    for k in range(len(g))
      if g[k] == i
        add(out, t[k].lnum)
      endif
    endfor
  endif
  return out
enddef
# 話 i の、最初の目次の行。無ければ 0
export def Entry(lines: list<string>, i: number): number
  return get(Entries2(lines, i), 0, 0)
enddef
# 話 i の名前を names にする。前の行は順に書き換え（下の段はそのまま）、足りなければ後ろに足し、余れば消す。
# ブロックの目印は、もう付いていること
export def SetNames(lines0: list<string>, i: number, names: list<string>, growing: bool): list<string>
  var lines = lines0
  var at = Entries2(lines, i)
  if empty(at)
    if empty(names)
      return lines
    endif
    lines = AddEntry(lines, i, names[0], growing)
    at = Entries2(lines, i)
    if empty(at)
      return lines
    endif
  endif
  const id = Sections(lines)[i].id
  lines = copy(lines)
  for k in range(min([len(at), len(names)]))
    lines[at[k] - 1] = strpart(lines[at[k] - 1], 0, Item(lines[at[k] - 1])[1]) .. names[k]
  endfor
  var k = len(at) - 1
  while k >= len(names)
    remove(lines, at[k] - 1)
    k -= 1
  endwhile
  if len(names) > len(at)
    var after = at[-1]
    while after < len(lines) # 下の段の行の後ろに足す
      const x = Item(lines[after])
      if empty(x) || x[2] == ''
        break
      endif
      after += 1
    endwhile
    for j in range(len(at), len(names) - 1)
      insert(lines, Prefix(id) .. names[j], after)
      after += 1
    endfor
  endif
  return SetCount(lines, i, len(names))
enddef
# 話 i を title で目次に入れて、区切りを「----」にする。ブロックの目印は、もう付いていること
export def AddEntry(lines0: list<string>, i: number, title: string, growing: bool): list<string>
  var lines = lines0
  const secs = Sections(lines)
  const id = secs[i].id
  const was = Done(lines, growing)
  for k in range(len(secs)) # 入っているとみなしていた話は、はっきり「----」にしておく
    if k != i && secs[k].id == id && was[k] && !secs[k].done && secs[k].rule > 0
      lines = SetRule(lines, k, true)
    endif
  endfor
  lines = EnsureToc(lines)
  const d = Parse(lines)
  var at = d.toc
  for it in d.items
    if it.id <= id
      at = it.lnum
    endif
  endfor
  const t = get(Tops(lines), id, [])
  const g = get(Greens(Sections(lines)), id, [])
  var before = 0
  for x in g
    before += x < i ? 1 : 0
  endfor
  if len(t) == len(g) && before < len(t)
    at = t[before].lnum - 1
  endif
  return SetRule(insert(copy(lines), Prefix(id) .. title, at), i, true)
enddef
# ブロックごとの、目次の行と、「----」の話の数
export def Shape(lines: list<string>): dict<dict<any>>
  var out: dict<dict<any>> = {}
  for [id, t] in items(Tops(lines))
    out[id] = {items: mapnew(t, (_, x) => x.text), done: 0}
  endfor
  for [id, g] in items(Greens(Sections(lines)))
    out[id] = {items: get(get(out, id, {}), 'items', []), done: len(g)}
  endfor
  return out
enddef
# 目次の行が消えていたら、その話の区切りを「---」に戻す。was は、前の Shape
export def Revert(lines0: list<string>, was: dict<dict<any>>): list<string>
  const now = Shape(lines0)
  const g = Greens(Sections(lines0))
  var off: list<number> = []
  for [id, o] in items(was)
    const have: list<string> = get(get(now, id, {}), 'items', [])
    const done = get(g, id, [])
    if len(have) < len(o.items) && len(done) == o.done
      if empty(have)
        off += done
      elseif len(o.items) == len(done)
        var k = 0
        for j in range(len(o.items))
          if k < len(have) && have[k] ==# o.items[j]
            k += 1
          else
            add(off, done[j])
          endif
        endfor
      endif
    endif
  endfor
  var lines = lines0
  for i in off
    lines = SetCount(lines, i, Sections(lines)[i].n - 1) # 消した行の数だけ、線を減らす
  endfor
  return lines
enddef
# 書く画面で目次の増えたブロックの話を、全部「----」にする。had は、開いた時の Shape
export def Seal(lines0: list<string>, had: dict<dict<any>>): list<string>
  var lines = lines0
  for [id, x] in items(Shape(lines0))
    if len(x.items) > len(get(get(had, id, {}), 'items', []))
      const secs = Sections(lines)
      for i in range(len(secs))
        if secs[i].id == str2nr(id) && secs[i].rule > 0
          lines = SetRule(lines, i, true)
        endif
      endfor
    endif
  endfor
  return lines
enddef
# まだ何も書いていないジャーナルか
export def Blank(lines: list<string>): bool
  return empty(Sections(lines))
enddef

# row 行のある話（---）の一番上の文の行。無ければ 0
export def SectionTop(lines: list<string>, row: number): number
  var top = 0
  for s in Sections(lines)
    if s.first > row && top > 0
      break
    endif
    top = s.first
    if s.last >= row
      break
    endif
  endfor
  return top
enddef

# 目次の id へのリンクの着き先（その目次の話の一番上の行）。lnum は目次の行そのものから開く時。分からなければ 0
export def TocPlace(lines: list<string>, id: number, label: string, lnum: number): number
  const d = Parse(lines)
  var at = 0
  for it in d.items
    const x = Item(lines[it.lnum - 1])
    if it.id == id && (it.lnum == lnum || Title(strpart(lines[it.lnum - 1], x[1])) ==# label)
      at = it.lnum
      break
    endif
  endfor
  if at == 0 && label !~ '^\d\+-\d\+-\d\+(\d\+)$'
    for it in d.items
      if it.id == id
        at = it.lnum
        break
      endif
    endfor
  endif
  if at == 0
    return 0
  endif
  const secs = Sections(lines)
  for i in range(len(secs))
    if Entry(lines, i) == at
      return secs[i].first
    endif
  endfor
  return 0
enddef

# gi の一覧の行 {text, name: 飛び先のファイル, lnum: その行, title: 目次の文}。doc.lua の calendar と同じ
def CalKey(n: string): string
  const kind = Kind(n)
  if kind == 'day'
    return n
  elseif kind == 'week'
    return LastDay(n) .. '~1'
  elseif kind == 'month'
    return n .. '-99~2'
  endif
  return n .. '-99-99~3'
enddef

export def Calendar(files: list<dict<any>>): list<dict<any>>
  var list = filter(copy(files), (_, f) => index(['day', 'week', 'month', 'year'], Kind(f.name)) >= 0)
  sort(list, (a, b) => CalKey(a.name) ==# CalKey(b.name) ? 0 : CalKey(a.name) ># CalKey(b.name) ? 1 : -1)
  var out: list<dict<any>> = []
  for f in list
    const kind = Kind(f.name)
    var body: list<dict<any>> = []
    if kind == 'day'
      for a in Headed(f.lines) ? Anchors(f.lines) : []
        add(body, {text: repeat(INDENT, a.depth) .. '- ' .. a.title, name: f.name, lnum: a.row, title: a.title})
      endfor
      for it in Parse(f.lines).items
        const p = matchlist(f.lines[it.lnum - 1], '^\([ \t]*\)[-*+] \(.*\)$')
        if !empty(p) && !it.empty
          var title = p[2]
          var q = matchlist(p[2], '^\[\d\+\](#\d\+)[ \t]*\(.*\)$')
          if empty(q)
            q = matchlist(p[2], '^\[\(.*\)\](#\d\+)$')
          endif
          if !empty(q)
            title = q[1]
          endif
          add(body, {text: p[1] .. '- ' .. title, name: f.name, lnum: it.lnum, title: title})
        endif
      endfor
    else
      # 頭（YAML・名前・親へのリンク）の後。下のファイルの見出しは、何か書いてある時だけ出す
      var i = 0
      var head: dict<any> = {}
      const n = len(f.lines)
      if n > 0 && f.lines[0] == '---'
        i = 1
        while i < n && f.lines[i] != '---'
          i += 1
        endwhile
        i += 1
      endif
      if i < n && f.lines[i] =~ '^# ' && f.lines[i] !~ '^# \['
        i += 1
      endif
      if i < n && f.lines[i] =~ '^\[.*\]([^)]*\.md)$'
        i += 1
      endif
      while i < n
        const l = f.lines[i]
        const label = matchlist(l, '^# \[\(.\{-}\)\]([^)]*\.md)')
        if !empty(label)
          head = {text: '### ' .. label[1], name: f.name, lnum: i + 1}
        elseif l =~ '[^ \t]' && l != '---'
          if !empty(head)
            add(body, head)
            head = {}
          endif
          add(body, {text: l, name: f.name, lnum: i + 1})
        endif
        i += 1
      endwhile
    endif
    if !empty(body)
      if !empty(out)
        add(out, {text: '', name: f.name, lnum: 1})
      endif
      add(out, {text: '## ' .. Title(f.name) .. (kind == 'day' ? '' : ' のまとめ'), name: f.name, lnum: 1})
      extend(out, body)
    endif
  endfor
  return out
enddef
# 一覧の中で、name のある行（1 から）。無ければ、その日までの最後の行
export def CalendarAt(rows: list<dict<any>>, name: string): number
  for i in range(len(rows))
    if rows[i].name ==# name
      return i + 1
    endif
  endfor
  if Kind(name) != 'day'
    return max([1, len(rows)])
  endif
  var at = 1
  for i in range(len(rows))
    if Kind(rows[i].name) == 'day' && rows[i].name <=# name
      at = i + 1
    endif
  endfor
  return at
enddef
