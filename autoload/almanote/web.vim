vim9script
# 貼った URL のタイトルと画像、ファイルの添付
import autoload './doc.vim'
import autoload './conf.vim'

export def Url(text: string): string
  const url = trim(text)
  return url =~# '^https\?://[^ \t/]\+\S*$' && url !~ '[<>"\n]' ? url : ''
enddef
const IMAGE = '\c\.\%(png\|jpe\?g\|gif\|webp\|bmp\|avif\|heic\|svg\|tiff\?\)$'
export def ImageUrl(text: string): string
  const url = trim(text)
  return url =~# '^https\?://\S\+$' && substitute(url, '[?#].*$', '', '') =~ IMAGE ? url : ''
enddef

const NAMED = {amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', ndash: '–', mdash: '—', hellip: '…', middot: '·', laquo: '«', raquo: '»', copy: '©', reg: '®', trade: '™', lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', bull: '•', times: '×'}
def Decode(s: string): string
  return substitute(s, '\C&\(#\?\)\(\w\+\);', (m) => {
    if m[1] == ''
      return get(NAMED, m[2], m[0])
    endif
    const n = m[2] =~ '^[xX]\x\+$' ? str2nr(m[2][1 :], 16) : m[2] =~ '^\d\+$' ? str2nr(m[2]) : 0
    return n > 0 && n < 0x110000 && !(n >= 0xD800 && n < 0xE000) ? nr2char(n, 1) : m[0]
  }, 'g')
enddef
def Resolve(base: string, to0: string): string
  const to = trim(to0)
  if to =~# '^https\?://'
    return to
  elseif to == '' || to =~ '^\a[0-9A-Za-z+.-]*:'
    return ''
  endif
  const m = matchlist(base, '\C^\(https\?:\)//\([^/?#]\+\)')
  if empty(m)
    return ''
  elseif to =~ '^//'
    return m[1] .. to
  elseif to[0] == '/'
    return m[1] .. '//' .. m[2] .. to
  endif
  const path = substitute(base, '[?#].*$', '', '')
  return m[1] .. '//' .. m[2] .. (matchstr(path, '^https\?://[^/]\+\zs/.*/') ?? '/') .. to
enddef
def Title(s0: string): string
  var s = substitute(Decode(s0), '[[:cntrl:][:space:]]\+', ' ', 'g')
  s = trim(s)
  for [a, b] in [['\[', '［'], ['\]', '］'], ['<', '＜'], ['>', '＞']]
    s = substitute(s, a, b, 'g')
  endfor
  return strchars(s) > 120 ? strcharpart(s, 0, 120) .. '…' : s
enddef
export def Parse(html0: string, url: string, charset0 = ''): dict<string>
  var html = html0
  var charset = tolower(charset0 ?? matchstr(strpart(html, 0, 4096), '\ccharset\s*=\s*["'']\?\zs[0-9a-z_-]\+'))
  if charset != '' && charset !~ '^utf-\?8$'
    if index(['shift_jis', 'shift-jis', 'sjis', 'x-sjis', 'windows-31j'], charset) >= 0
      charset = 'cp932'
    endif
    html = iconv(html, charset, 'utf-8') ?? html
  endif
  html = substitute(html, '<!--\_.\{-}-->', '', 'g')
  var meta: dict<string> = {}
  var at = 0
  while true
    const [tag, s, e] = matchstrpos(html, '\c<meta\_s\_[^>]*>', at)
    if s < 0
      break
    endif
    at = e
    var a: dict<string> = {}
    substitute(tag, '\c\([a-z:_-]\+\)\_s*=\_s*\%("\(\_[^"]*\)"\|''\(\_[^'']*\)''\|\([^ >"'']\+\)\)', (m) => {
      a[tolower(m[1])] = m[2] .. m[3] .. m[4]
      return ''
    }, 'g')
    const key = tolower(get(a, 'property', get(a, 'name', '')))
    if get(a, 'content', '') =~ '\S' && !has_key(meta, key)
      meta[key] = a.content
    endif
  endwhile
  const Pick = (keys: list<string>): string => {
    for k in keys
      if has_key(meta, k)
        return meta[k]
      endif
    endfor
    return ''
  }
  const title = Pick(['og:title', 'twitter:title']) ?? matchstr(html, '\c<title\_[^>]*>\zs\_.\{-}\ze</title>')
  const image = Pick(['og:image', 'og:image:url', 'og:image:secure_url', 'twitter:image', 'twitter:image:src'])
  return {title: Title(title), image: image == '' ? '' : Resolve(url, Decode(image))}
enddef
export def Link(title: string, url: string): string
  return printf('[%s](%s)', title, substitute(substitute(url, '(', '%28', 'g'), ')', '%29', 'g'))
enddef

# 終わったら Done(終わり方, 出た文字)
def Run(cmd: list<string>, Done: func(number, string))
  var out: list<string> = []
  var left = 2
  var code = -1
  const Part = () => {
    left -= 1
    if left == 0
      Done(code, join(out, "\n"))
    endif
  }
  job_start(cmd, {in_io: 'null', err_io: 'null', out_cb: (_, l) => add(out, l), close_cb: (_) => Part(), exit_cb: (_, c) => {
    code = c
    Part()
  }})
enddef

def Curl(url: string, Done: func(string, string, string))
  const tmp = tempname()
  Run(['curl', '-fsSL', '--compressed', '--proto', '=http,https', '--max-time', '20', '--max-filesize', '20000000', '-A', 'Mozilla/5.0',
    '-H', 'Accept-Language: ja,en;q=0.8', '-o', tmp, '-w', '%{url_effective}\n%{content_type}', '--', url], (code, out) => {
    var body = ''
    if (code == 0 || code == 63) && filereadable(tmp)
      body = strpart(join(readfile(tmp, 'b'), "\n"), 0, 3000000) # タイトルは初めの方にある
    endif
    delete(tmp)
    const l = split(out, "\n", 1)
    Done(body, get(l, 0, url), tolower(get(l, 1, '')))
  })
enddef
# Done({title, image}) か、画像そのものなら Done({picture: '1'})、だめなら Done({})
export def Get(url: string, Done: func(dict<string>))
  if !executable('curl')
    Done({})
    return
  endif
  const Page = () => Curl(url, (body, at, kind) => {
    if body != '' && kind =~ '^image/'
      Done({picture: '1'})
    elseif body == '' || (kind != '' && kind !~ 'html')
      Done({})
    else
      const p = Parse(body, at ?? url, matchstr(kind, 'charset=["'']\?\zs[0-9a-z_-]\+'))
      Done(p.title == '' ? {} : p)
    endif
  })
  const host = substitute(tolower(matchstr(url, '^https\?://\zs[^/?#]\+')), '^\%(www\|m\)\.', '', '')
  if index(['youtu.be', 'youtube.com', 'music.youtube.com'], host) < 0
    Page()
    return
  endif
  const enc = substitute(url, '[^0-9A-Za-z_.~-]', (m) => printf('%%%02X', char2nr(m[0])), 'g')
  Curl('https://www.youtube.com/oembed?format=json&url=' .. enc, (body, _, _) => {
    var j: any = {}
    try
      j = json_decode(body)
    catch
    endtry
    if type(j) != v:t_dict || type(get(j, 'title', 0)) != v:t_string || Title(j.title) == ''
      Page()
    else
      Done({title: Title(j.title), image: type(get(j, 'thumbnail_url', 0)) == v:t_string ? Resolve(url, j.thumbnail_url) : ''})
    endif
  })
enddef

# ---- 添付
# %E3%81%82 をバイトに戻す
def Unescape(s: string): string
  return substitute(s, '%\(\x\x\)', (m) => eval('"\x' .. m[1] .. '"'), 'g')
enddef
def Free(dir: string, name0: string): string
  var name = substitute(name0, '[[:space:]()\[\]<>#?%"''\\]', '_', 'g')
  name = substitute(name, '^\.\+', '', '') ?? 'file'
  const m = matchlist(name, '^\(.\+\)\(\.[^.]\+\)$')
  const [stem, ext] = empty(m) ? [name, ''] : [m[1], m[2]]
  var n = 1
  var try = name
  while getftype(dir .. '/' .. try) != ''
    n += 1
    try = stem .. '-' .. n .. ext
  endwhile
  return try
enddef
def Attachments(root: string): string
  mkdir(root .. '/attachments', 'p')
  return root .. '/attachments'
enddef
def KindOf(path: string): string
  const h = readblob(path, 0, 16)
  if len(h) < 12
    return ''
  elseif h[0 : 3] == 0z89504E47
    return 'png'
  elseif h[0 : 2] == 0zFFD8FF
    return 'jpg'
  elseif h[0 : 3] == 0z47494638
    return 'gif'
  elseif h[0 : 3] == 0z52494646 && h[8 : 11] == 0z57454250
    return 'webp'
  elseif h[4 : 11] == 0z6674797061766966
    return 'avif'
  endif
  return ''
enddef
# Done(本文に入れる行) か、だめなら Done('')
export def Image(root: string, url: string, Done: func(string))
  if !executable('curl')
    Done('')
    return
  endif
  const dir = Attachments(root)
  const tmp = printf('%s/.get-%d-%s', dir, getpid(), substitute(reltimestr(reltime()), '\D', '', 'g'))
  Run(['curl', '-fsSL', '--proto', '=http,https', '--max-time', '30', '--max-filesize', '50000000', '-A', 'Mozilla/5.0', '-o', tmp, '--', url], (code, _) => {
    const ext = code == 0 && filereadable(tmp) ? KindOf(tmp) : ''
    if ext == ''
      delete(tmp)
      Done('')
      return
    endif
    var stem = fnamemodify(substitute(url, '[?#].*$', '', ''), ':t')
    stem = Unescape(stem)
    stem = strcharpart(substitute(substitute(stem, '/', '_', 'g'), '\.\w\+$', '', ''), 0, 60)
    const name = Free(dir, stem .. '.' .. ext)
    if rename(tmp, dir .. '/' .. name) != 0
      delete(tmp)
      Done('')
      return
    endif
    Done('![](attachments/' .. name .. ')')
  })
enddef
# 貼られた文字が、このパソコンのファイルの場所だけなら、その並び
export def Paths(text0: string): list<string>
  const text = trim(substitute(text0, "\r", '', 'g'))
  if text == '' || len(text) > 20000
    return []
  endif
  const File = (p0: string): string => {
    var p = p0
    if p =~# '^file://'
      p = Unescape(substitute(p, '^file://[^/]*', '', ''))
    endif
    return (p[0] == '/' || p =~ '^\a:[/\\]') && filereadable(p) ? p : ''
  }
  if File(text) != ''
    return [File(text)]
  endif
  var out: list<string> = []
  for w in split(text, '\n')->len() > 1 ? split(text, '\n') : [text]
    # 端末にファイルを落とすと、引用符や \ が付くことがある
    var p = trim(w)
    if p =~ '^''.*''$' || p =~ '^".*"$'
      p = p[1 : -2]
    elseif !has('win32')
      p = substitute(p, '\\\(.\)', '\1', 'g')
    endif
    p = File(p)
    if p == ''
      return []
    endif
    add(out, p)
  endfor
  return out
enddef
export def AddFiles(root: string, files: list<string>): list<string>
  const dir = Attachments(root)
  var out: list<string> = []
  for p in files
    const title = fnamemodify(p, ':t')
    const name = Free(dir, title)
    if writefile(readblob(p), dir .. '/' .. name) != 0
      throw title .. conf.T(' を写せませんでした: ')
    endif
    add(out, name =~ IMAGE ? '![](attachments/' .. name .. ')' : printf('[%s](attachments/%s)', substitute(title, '[\[\]]', '_', 'g'), name))
  endfor
  return out
enddef
# クリップボードの画像・ファイル。文字しか無ければ []
export def Clipboard(root: string): list<string>
  if $ALMANOTE_CLIPBOARD == '0'
    return []
  endif
  var list = ''
  var Take: func(string): string
  if $WAYLAND_DISPLAY != '' && executable('wl-paste')
    list = 'wl-paste --list-types'
    Take = (t) => 'wl-paste --no-newline --type ' .. t
  elseif $DISPLAY != '' && executable('xclip')
    list = 'xclip -selection clipboard -t TARGETS -o'
    Take = (t) => 'xclip -selection clipboard -t ' .. t .. ' -o'
  else
    return []
  endif
  const types = split(system(list .. ' 2>/dev/null'), '\n')
  if index(types, 'text/uri-list') >= 0
    const files = flattennew(mapnew(filter(split(system(Take('text/uri-list')), '[\r\n]\+'), (_, l) => l =~# '^file://'), (_, l) => Paths(l)))
    if !empty(files)
      return AddFiles(root, files)
    endif
  endif
  for [t, ext] in [['image/png', 'png'], ['image/jpeg', 'jpg'], ['image/webp', 'webp'], ['image/gif', 'gif']]
    if index(types, t) >= 0
      const dir = Attachments(root)
      const name = Free(dir, strftime('%Y%m%d%H%M%S') .. '.' .. ext)
      system(Take(t) .. ' > ' .. shellescape(dir .. '/' .. name))
      if getfsize(dir .. '/' .. name) <= 0
        delete(dir .. '/' .. name)
        throw conf.T('画像を取り出せませんでした')
      endif
      return ['![](attachments/' .. name .. ')']
    endif
  endfor
  return []
enddef
# 文字だけ。+clipboard の無い Vim でも使えるように
export def Text(): string
  if has('clipboard') && getreg('+') != ''
    return getreg('+')
  endif
  for [env, cmd] in [[$WAYLAND_DISPLAY, 'wl-paste --no-newline'], [$DISPLAY, 'xclip -selection clipboard -o'], ['1', 'pbpaste']]
    if env != '' && executable(split(cmd)[0])
      const s = system(cmd .. ' 2>/dev/null')
      if v:shell_error == 0
        return s
      endif
    endif
  endfor
  return getreg('"')
enddef
