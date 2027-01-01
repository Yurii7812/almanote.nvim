vim9script
# vim -Nu NONE -es -S test/parity.vim   （$CASES に test/vimcases.lua が書いたもの）
import autoload '../autoload/almanote/doc.vim'
import autoload '../autoload/almanote/wrap.vim'
exe 'set encoding=utf-8 rtp^=' .. fnameescape(getcwd())

def Run(f: string, a: any): any
  if f == 'dates'
    const p = doc.Parent(a)
    return mapnew([a, p, doc.Parent(p), a[0 : 3], 'index'], (_, n) => [n, doc.Kind(n), doc.Parent(n), doc.Label(n), doc.Title(n)])
  elseif f == 'headed'
    return [doc.Headed(a), doc.HeadingDay(a), doc.Anchors(a), doc.HeadingToc(a)]
  elseif f == 'head'
    return doc.Head(a)
  elseif f == 'ensure_head'
    return doc.EnsureHead(a[0], a[1], 'C')
  elseif f == 'clean'
    const l = doc.Clean(a)
    return empty(l) ? [''] : l
  elseif f == 'ensure_body'
    return doc.EnsureBody(a)
  elseif f == 'block_at'
    return doc.BlockAt(a[0], a[1], a[2])
  elseif f == 'made_here'
    return doc.MadeHere(a[0], a[1], a[2], a[3], a[4])
  elseif f == 'renamed'
    return doc.Renamed(a[0], a[1], a[2], a[3])
  elseif f == 'topics'
    return doc.Topics(a)
  elseif f == 'add_section'
    return doc.AddSection(a[0], a[1])
  elseif f == 'section'
    return doc.Section(a[0], a[1])
  elseif f == 'ensure_marks'
    return doc.EnsureMarks(a[0], a[1])
  elseif f == 'parse'
    const d = doc.Parse(a)
    return [d.toc, d.journal, mapnew(d.items, (_, x) => [x.lnum, x.id, x.empty]), mapnew(d.marks, (_, x) => [x.lnum, x.id]), mapnew(d.marks, (_, x) => doc.Chunk(d, x.id))]
  elseif f == 'sections'
    return mapnew(doc.Sections(a), (_, x) => [x.first, x.last, x.rule, x.done, x.id, doc.FirstWords(a, x, 12)])
  elseif f == 'done'
    return [doc.Done(a, false), doc.Done(a, true)]
  elseif f == 'section_of'
    return doc.SectionOf(a[0], a[1])
  elseif f == 'add_entry'
    return doc.AddEntry(a[0], a[1], '題', a[2])
  elseif f == 'set_names'
    return doc.SetNames(a[0], a[1], a[2], a[3])
  elseif f == 'entry'
    return doc.Entry(a[0], a[1])
  elseif f == 'revert'
    return doc.Revert(a[0], doc.Shape(a[1]))
  elseif f == 'seal'
    return doc.Seal(a[0], doc.Shape(a[1]))
  elseif f == 'top_rule'
    return doc.TopRule(a, '---')
  elseif f == 'add_item'
    return doc.AddItem(a[0], a[1], a[2])
  elseif f == 'anchor'
    return doc.Anchor(a[0], a[1])
  elseif f == 'target'
    return doc.Target(a[0], a[1])
  elseif f == 'split'
    return mapnew(doc.Entries(a), (_, x) => [x.t, x.c])
  elseif f == 'to_disk'
    return doc.ToDisk(a)
  elseif f == 'from_disk'
    return doc.FromDisk(a)
  elseif f == 'join'
    return doc.Join(doc.Entries(a))
  elseif f == 'latest'
    return doc.Latest(doc.Entries(a))
  elseif f == 'update'
    var gone: dict<string> = {}
    const e2 = doc.Update(doc.Entries(a[0]), a[1], '2027-01-01T00:00:00', gone)
    return [doc.Join(e2), doc.Join(doc.Update(e2, a[2], '2028-01-01T00:00:00', gone))]
  elseif f == 'merge'
    # diff() の無い Vim 用の差分も、当てはめれば元の通りになるか
    for [x, y] in [[a[0], a[1]], [a[1], a[2]]]
      var z = copy(x)
      for h in reverse(doc.PlainHunks(x, y))
        const at = h[1] == 0 ? h[0] : h[0] - 1
        if h[1] > 0
          remove(z, at, at + h[1] - 1)
        endif
        if h[3] > 0
          extend(z, y[h[2] - 1 : h[2] + h[3] - 2], at)
        endif
      endfor
      if z != y
        return 'PlainHunks'
      endif
    endfor
    const m = doc.Merge(a[0], a[1], a[2])
    return [m.ok, m.lines]
  else # wrap
    return wrap.Wrap(a)
  endif
enddef

# diff() の無い古い Vim では、同じ文が続く時に、どちらを新しい行と見るかが変わることがある。
# その時も、文は変わらず、どちらかで新しく書いた行は必ず残ること
def Same(f: string, a: any, got: any, want: any): bool
  if exists('*diff') || type(got) != v:t_list
    return false
  endif
  if f == 'update'
    const Text = (l: list<string>): list<string> => mapnew(l, (_, x) => substitute(x, '<time datetime="\d[^"]*"></time>', '', 'g'))
    return Text(got[0]) == Text(want[0]) && Text(got[1]) == Text(want[1])
  elseif f == 'merge'
    const [base, mine, theirs] = a
    if !got[0]
      return got[1] == mine # 合わせられない時は、書いている方のまま（外の版は別に残す）
    endif
    const lines: list<string> = got[1]
    return empty(filter(mine + theirs, (_, x) => index(base, x) < 0 && index(lines, x) < 0))
  endif
  return false
enddef

defcompile
var bad = 0
var n = 0
var log: list<string> = []
var kinds: dict<number> = {}
for line in readfile($CASES)
  const [f, a, want] = json_decode(line)
  n += 1
  var got: any = 0
  try
    got = Run(f, a)
  catch
    got = v:exception .. ' ' .. v:throwpoint
  endtry
  if (type(got) != type(want) || got != want) && !Same(f, a, got, want)
    bad += 1
    kinds[f] = get(kinds, f, 0) + 1
    if kinds[f] <= 2
      log += [f, '  渡した ' .. json_encode(a), '  欲しい ' .. json_encode(want), '  出た   ' .. (type(got) == v:t_string ? got : json_encode(got))]
    endif
  endif
endfor
add(log, printf('Neovim 版との突き合わせ: %d 件中 %d 件違う %s', n, bad, string(kinds)))
writefile(log, $OUT)
exe bad == 0 && n > 100 ? 'qa!' : 'cquit!'
