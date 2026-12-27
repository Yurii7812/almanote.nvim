vim9script
# 改行の無い長い行（音声入力など）を、読みやすい所で改行し、空行を入れる。文字は1つも変えない
# Neovim 版の lua/almanote/wrap.lua・画面版の core/wrap.ts と同じ結果になる
const IDEAL = 22
const MAX = 32
const LONG = 40
const STOP = ['かも', 'かな', 'だよね', 'よね', 'ちゃうね', 'だね', 'だろう', 'っていう話', 'でいい', '感じ', 'しれない', '書かない', 'する', 'です', 'ます', 'だ', 'た']
const MID = ['けど', 'けれど', 'から', 'ので', 'なくても', 'ても', 'って', 'のは', 'たら', 'し', 'うーん']
const HEAD = ['うーん', 'でも', 'ただ', 'だから', 'そして', 'あくまで', 'どうだろう', 'つまり', 'そういえば', 'そういうのは', 'まあ', 'あと', 'それで', 'じゃあ', 'それと', 'それから', 'ところで', '次に', 'さて', 'ちなみに']
const BEFORE = ['うーん', 'どうだろう', 'でも', 'ただ', 'だから', 'そして', 'あくまで', 'つまり', 'そういえば', 'そういうのは', 'じゃあ']
const AFTER = ['けど', 'けれど', 'っていう話', 'だよね', 'ちゃうね', 'かも', 'うーん', 'だろう', '。', '？', '、']
const DEMO = ['けど', 'けれど', 'うーん', 'ね', 'よ', 'かな', 'かも', 'だ', 'た', 'い', 'る']

def Ends(s: string, list: list<string>): bool
  for w in list
    if len(s) >= len(w) && strpart(s, len(s) - len(w)) ==# w
      return true
    endif
  endfor
  return false
enddef
def Starts(s: string, list: list<string>): bool
  for w in list
    if strpart(s, 0, len(w)) ==# w
      return true
    endif
  endfor
  return false
enddef
# 符号の1つずつ（結合文字も分ける）
def Chars(s: string): list<string>
  return mapnew(str2list(s, 1), (_, n) => nr2char(n, 1))
enddef

var model: dict<dict<number>> = {}
var total = 0
def Phrases(c: list<string>, cut: dict<bool>)
  if empty(model)
    model = almanote#data#Get().budoux
    for g in values(model)
      for v in values(g)
        total += v
      endfor
    endfor
  endif
  const m = model
  const n = len(c)
  var at = 0
  for i in range(n - 1)
    at += len(c[i])
    const [a1, b1] = [c[i], c[i + 1]]
    var s = get(m.UW3, a1, 0) + get(m.UW4, b1, 0) + get(m.BW2, a1 .. b1, 0)
    if i >= 2
      s += get(m.UW1, c[i - 2], 0) + get(m.TW1, c[i - 2] .. c[i - 1] .. a1, 0)
    endif
    if i >= 1
      s += get(m.UW2, c[i - 1], 0) + get(m.BW1, c[i - 1] .. a1, 0) + get(m.TW2, c[i - 1] .. a1 .. b1, 0)
    endif
    if i + 2 < n
      s += get(m.UW5, c[i + 2], 0) + get(m.BW3, b1 .. c[i + 2], 0) + get(m.TW3, a1 .. b1 .. c[i + 2], 0)
    endif
    if i + 3 < n
      s += get(m.UW6, c[i + 3], 0) + get(m.TW4, b1 .. c[i + 2] .. c[i + 3], 0)
    endif
    if 2 * s > total
      cut[at] = true
    endif
  endfor
enddef

def Joins(ch: string, prev: string): bool
  const n = char2nr(ch, 1)
  return n == 0x200d || char2nr(prev, 1) == 0x200d || n == 0x3099 || n == 0x309a || n == 0x200c || n == 0xff9e || n == 0xff9f
    || (n >= 0x300 && n <= 0x36f) || (n >= 0xfe00 && n <= 0xfe0f) || (n >= 0x1f3fb && n <= 0x1f3ff) || (n >= 0xe0100 && n <= 0xe01ef)
enddef

def Pieces(t: string, c: list<string>): list<string>
  var cut: dict<bool> = {}
  Phrases(c, cut)
  var at: list<number> = []
  var p = 0
  for ch in c
    add(at, p)
    p += len(ch)
  endfor
  var skip = 0
  for i in range(len(c))
    if at[i] < skip
      continue
    endif
    for w in BEFORE
      if strpart(t, at[i], len(w)) !=# w
        continue
      endif
      const e = at[i] + len(w)
      const after = strcharpart(strpart(t, e, 40), 0, 1, true)
      if (w ==# 'でも' && index(['', '、', '。'], after) >= 0) || (w ==# 'ただ' && index(['', 'の', 'で', 'い'], after) >= 0)
        continue
      endif
      if w !=# 'でも' || Ends(strpart(t, 0, at[i]), DEMO)
        cut[at[i]] = true
      endif
      skip = e
      break
    endfor
  endfor
  skip = 0
  for i in range(len(c))
    if at[i] < skip
      continue
    endif
    for w in AFTER
      if strpart(t, at[i], len(w)) !=# w
        continue
      endif
      const e = at[i] + len(w)
      if w ==# 'かも' && strcharpart(strpart(t, e, 40), 0, 1, true) ==# 'し'
        continue
      endif
      cut[e] = true
      skip = e
      break
    endfor
  endfor
  var s = stridx(t, 'っていう')
  while s >= 0
    for e in [s + 3, s + 6]
      if has_key(cut, e)
        remove(cut, e)
      endif
    endfor
    s = stridx(t, 'っていう', s + 12)
  endwhile
  for i in range(1, len(c) - 1)
    if has_key(cut, at[i]) && Joins(c[i], c[i - 1])
      remove(cut, at[i])
    endif
  endfor
  var out: list<string> = []
  var from = 0
  for e in sort(mapnew(keys(cut), (_, k) => str2nr(k)), 'n') + [len(t)]
    if e > 0 && (e < len(t) || from < len(t))
      add(out, strpart(t, from, e - from))
      from = e
    endif
  endfor
  return out
enddef

def Score(a: string, b: string): number
  var s = 0
  if Ends(a, STOP)
    s += 5
  endif
  if Ends(a, MID)
    s += 4
  endif
  if Starts(b, HEAD)
    s += 6
  endif
  if Starts(b, ['っていう', 'という', '思っ'])
    s -= 8
  endif
  if Ends(a, ['も']) && Starts(b, ['いい'])
    s -= 8
  endif
  if Ends(a, ['。', '？'])
    s += 8
  elseif Ends(a, ['、'])
    s += 4
  endif
  return s
enddef

# 1行を、読みやすい長さの行に分ける
export def Line(t: string): list<string>
  const c = Chars(t)
  if len(c) <= LONG || match(t, '\Chttps\?://') >= 0 || stridx(t, '](') >= 0
    return [t]
  endif
  const head = substitute(t, '^[ \t]\+', '', '')
  if match(head, '\C^\%(\[\|!\[\|https\?:\|[|<>`]\|\d\+[.)] \|[-*+#] \)') >= 0 || match(t, '[\u3041-\u3093\u30a1-\u30f6\u4e00-\u9fa0]') < 0
    return [t]
  endif
  const p = Pieces(t, c)
  const n = len(p)
  const size = mapnew(p, (_, x) => len(Chars(x)))
  var best: list<list<float>> = [[0.0, 0.0]]
  for j in range(1, n)
    var top = [-1.0e300, j - 1.0]
    var w = 0
    const b = j < n ? join(p[j : min([n, j + 3]) - 1], '') : ''
    var i = j - 1
    while i >= 0
      w += size[i]
      if w > MAX && i < j - 1
        break
      endif
      var s = best[i][0] - pow((w - IDEAL) / 6.0, 2) - 1
      if j < n
        s += Score(join(p[i : j - 1], ''), b)
      endif
      if s > top[0]
        top = [s, i * 1.0]
      endif
      i -= 1
    endwhile
    add(best, top)
  endfor
  var out: list<string> = []
  var j = n
  while j > 0
    const i = float2nr(best[j][1])
    insert(out, join(p[i : j - 1], ''))
    j = i
  endwhile
  return out
enddef

def Space(l: list<string>): list<string>
  var out = [l[0]]
  var n = 1
  for i in range(1, len(l) - 1)
    const a = l[i - 1]
    const tail = len(Chars(join(l[i :], ''))) < 15
    if (n >= 2 && Starts(l[i], HEAD)) || (!tail && ((n >= 3 && (Ends(a, STOP) || Ends(a, ['。', '？']))) || (n >= 5 && Ends(a, MID))))
      add(out, '')
      n = 0
    endif
    add(out, l[i])
    n += 1
  endfor
  return out
enddef

export def Wrap(lines: list<string>): list<string>
  var out: list<string> = []
  for l in lines
    out += Space(Line(l))
  endfor
  return out
enddef
