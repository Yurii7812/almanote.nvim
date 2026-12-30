vim9script
# 設定・言葉・色。設定の場所と中身は Neovim 版と同じもの（~/.config/almanote）を使う
import autoload './doc.vim'
import autoload './data.vim'

const DEFAULT = {lang: 'ja', colors: 'vim', lines: 30, write_at: 0.75, show_time: false, left: 0.6, wrap: true, breaks: true, links: true, ime: true, arrows: true}
export const ITEMS = [
  {key: 'lang', label: '言語', choices: ['ja', 'en', 'ru']},
  {key: 'colors', label: '色', list: true},
  {key: 'left', label: '書く画面の左の幅', range: [0.3, 0.8, 0.05]},
  {key: 'write_at', label: '書いている行の高さ', range: [0.3, 1.0, 0.05]},
  {key: 'show_time', label: '書いた時刻'},
  {key: 'lines', label: '1ブロックの行数', range: [10, 100, 5]},
  {key: 'ime', label: '日本語入力を自動で切る'},
  {key: 'wrap', label: '句読点と改行'},
  {key: 'links', label: 'URL のタイトルを取ってくる'},
  {key: 'vault', label: 'vault'},
  {key: 'usb', label: 'スマホ（USB）'},
]
# gt で切り替えるもの
export const QUICK = [
  {key: 'arrows', label: 'Ctrl＋矢印で移動'},
  {key: 'wrap', label: '句読点と改行'},
  {key: 'show_time', label: '書いた時刻'},
]
export const LANGS = {ja: '日本語', en: 'English', ru: 'Русский'}
export var conf: dict<any> = copy(DEFAULT)

def Home(env: string, unix: string): string
  if has('win32')
    return expand('$LOCALAPPDATA') .. '/almanote' .. (env == 'XDG_CONFIG_HOME' ? '' : '-data')
  endif
  return (getenv(env) ?? expand('~') .. '/' .. unix) .. '/almanote'
enddef
export def ConfigDir(): string
  return Home('XDG_CONFIG_HOME', '.config')
enddef
export def StateDir(): string
  return Home('XDG_STATE_HOME', '.local/state')
enddef

def Saved(): dict<any>
  const f = ConfigDir() .. '/settings.json'
  if !filereadable(f)
    return {}
  endif
  try
    var t = json_decode(join(readfile(f), "\n")) # const だと、返した先でも書き換えられない
    return type(t) == v:t_dict ? t : {}
  catch
    return {}
  endtry
enddef
export def ColorNames(): list<string>
  return mapnew(data.Get().colors, (_, c) => c.name)
enddef
export def Load()
  conf = copy(DEFAULT)
  for [k, v] in items(Saved())
    if has_key(DEFAULT, k)
      const d = DEFAULT[k]
      const num = type(d) == v:t_number || type(d) == v:t_float
      if num ? type(v) == v:t_number || type(v) == v:t_float : type(v) == type(d)
        conf[k] = v
      endif
    endif
  endfor
  conf.lines = max([1, type(conf.lines) == v:t_float ? float2nr(conf.lines) : conf.lines])
  if !has_key(LANGS, conf.lang)
    conf.lang = 'ja'
  endif
  if conf.colors == 'almanote'
    conf.colors = 'nvim' # 前の名前
  endif
  if index(ColorNames(), conf.colors) < 0
    conf.colors = 'vim'
  endif
  g:almanote_lang = conf.lang
enddef
# Neovim 版だけの設定（AI など）も残す。読めない時は、壊さないように書かない
# 「句読点と改行」をオンにした時、道具が無ければ裏で入れる
const punct_sh = fnamemodify(expand('<script>:p'), ':h:h:h') .. '/tools/punct.sh'
var installing = false
def Ensure()
  const data_ = (empty($XDG_DATA_HOME) ? $HOME .. '/.local/share' : $XDG_DATA_HOME) .. '/almanote-punct'
  if installing || filereadable(data_ .. '/tokenizer.json')
    return
  endif
  if has('win32')
    echomsg 'almanote: ' .. T('句読点の道具は、Windows ではまだ使えません')
    return
  endif
  installing = true
  echomsg 'almanote: ' .. T('句読点の道具を入れています（約200MB）。終わるまで開いたままにしてください')
  job_start(['sh', punct_sh], {exit_cb: (_, code) => {
    installing = false
    echomsg 'almanote: ' .. T(code == 0 ? '句読点の道具を入れました' : '句読点の道具を入れられませんでした')
  }, out_io: 'null', err_io: 'null'})
enddef
export def Save(key: string, value: any)
  conf[key] = value
  const f = ConfigDir() .. '/settings.json'
  var t = Saved()
  if empty(t) && filereadable(f) && doc.Text(join(readfile(f), '')) && substitute(join(readfile(f), ''), '\s', '', 'g') != '{}'
    throw f
  endif
  t[key] = value
  doc.Write(f, [json_encode(t)])
  if key == 'wrap' && value
    Ensure()
  endif
enddef
export def Chosen(key: string): bool
  return has_key(Saved(), key)
enddef

# ---- 言葉
export def T(s: string): string
  if conf.lang == 'ja'
    return s
  endif
  const e = get(data.Get().text, s, [])
  return empty(e) ? s : e[conf.lang == 'en' ? 0 : 1]
enddef
const MONTHS = {
  en: ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
  ru: ['Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь'],
}
const DAYS = {en: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], ru: ['вс', 'пн', 'вт', 'ср', 'чт', 'пт', 'сб']}
export def Head(line: string): string
  if conf.lang == 'ja'
    return line[2 :]
  endif
  return (conf.lang == 'en' ? {'# 目次': 'Contents', '# ジャーナル': 'Journal', '# 本文': 'Text'} : {'# 目次': 'Содержание', '# ジャーナル': 'Журнал', '# 本文': 'Текст'})[line]
enddef
export def Label(name: string): string
  const kind = doc.Kind(name)
  const ja = doc.Label(name)
  if conf.lang == 'ja'
    return ja
  elseif kind == 'month'
    return MONTHS[conf.lang][str2nr(name[5 :]) - 1]
  elseif kind == 'year'
    return name
  elseif kind == 'week'
    const m = matchlist(ja, '^第\(.\{-}\)週（\(\d\+\)/\(\d\+\)〜\(\d\+\)）$')
    const many = stridx(m[1], '〜') >= 0
    const n = substitute(m[1], '〜', '–', '')
    return conf.lang == 'en' ? printf('%s %s (%s/%s–%s)', many ? 'Weeks' : 'Week', n, m[2], m[3], m[4]) : printf('%s %s (%s–%s.%02d)', many ? 'Недели' : 'Неделя', n, m[3], m[4], str2nr(m[2]))
  endif
  return ja
enddef
export def Title(name: string): string
  const kind = doc.Kind(name)
  if conf.lang == 'ja' || kind == 'index' || kind == 'note'
    return doc.Title(name)
  elseif kind == 'day'
    return printf('%s (%s)', name, DAYS[conf.lang][index(['日', '月', '火', '水', '木', '金', '土'], matchstr(doc.Title(name), '（\zs.'))])
  elseif kind == 'year'
    return name
  endif
  const month = MONTHS[conf.lang][str2nr(name[5 : 6]) - 1] .. ' ' .. name[0 : 3]
  return kind == 'month' ? month : month .. ' · ' .. Label(name)
enddef

# ---- 色。vim なら、使っている Vim の色のまま
const VIM = {
  H1: 'Title', H2: 'Statement', H3: 'Type', Rule: 'PreProc', Done: 'Type', B1: 'Constant', B2: 'Statement', B3: 'Type', B4: 'Special',
  Link: 'Underlined', Quote: 'Comment', Code: 'Special', Hit: 'WarningMsg', Label: 'Directory', Prompt: 'Question', Info: 'Comment',
  Border: 'Comment', Pick: 'Visual',
}
var before: dict<any> = {} # 見本の色にする前の、Vim の色
var painting = false
def Hi(name: string, c: list<any>)
  const style = c[2] == '' ? 'NONE' : c[2]
  execute printf('highlight %s guifg=%s guibg=%s gui=%s ctermfg=%s ctermbg=%s cterm=%s term=%s', name, c[0] ?? 'NONE', c[1] ?? 'NONE', style, c[3] ?? 'NONE', c[4] ?? 'NONE', style, style)
enddef
export def Colors()
  if painting
    return
  endif
  painting = true
  try
    const c = data.Get().colors[max([0, index(ColorNames(), conf.colors)])]
    const whole = !empty(c.groups)
    if whole
      if empty(before)
        before = {name: get(g:, 'colors_name', ''), background: &background, rgb: has('termguicolors') && &termguicolors}
      endif
      if has('termguicolors') && $COLORTERM != ''
        &termguicolors = true
      endif
      &background = c.light ? 'light' : 'dark'
      highlight clear
    elseif !empty(before)
      if has('termguicolors')
        &termguicolors = before.rgb
      endif
      &background = before.background
      highlight clear
      if before.name != ''
        execute 'colorscheme' before.name
      endif
      before = {}
    endif
    const dark = &background == 'dark'
    for [k, v] in items(VIM)
      execute 'highlight! link Almanote' .. k v
    endfor
    Hi('AlmanoteDim', dark ? ['#767676', '', '', '243', ''] : ['#9e9e9e', '', '', '247', ''])
    Hi('AlmanoteBold', ['', '', 'bold', '', ''])
    # 下のバーは、Neovim 版と同じ灰色
    Hi('AlmanoteBar', dark ? ['#e0e2ea', '#4f5258', '', '254', '239'] : ['#14161b', '#9b9ea4', '', '233', '247'])
    for [k, v] in items(whole ? c.groups : has_key(c, 'own') ? c.own[&background] : {})
      execute 'highlight! link' k 'NONE'
      Hi(k, v)
    endfor
    if whole
      highlight! link AlmanoteBar StatusLine
    endif
  finally
    painting = false
  endtry
enddef
