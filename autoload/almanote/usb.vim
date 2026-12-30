vim9script
# 設定の「スマホ（USB）」。仕事は almanote-usb（almanote lite の道具）がして、ここは実行して結果を見せるだけ
import autoload './conf.vim'

const T = conf.T
const ITEMS = [['合わせる', ''], ['自動で合わせる（オン・オフ）', 'auto'], ['アプリを入れる・新しくする', 'install'], ['控えを開く', 'backup']]

export def Command(): string
  if executable('almanote-usb')
    return 'almanote-usb'
  endif
  const p = expand('~/.local/bin/almanote-usb')
  return executable(p) ? p : ''
enddef

var k = 0
var id = 0
var info: list<string> = []
var out: list<string> = []
var busy = false

def Draw()
  if popup_getpos(id) != {}
    popup_settext(id, mapnew(ITEMS, (_, it) => T(it[0])) + [''] + info)
    win_execute(id, 'call cursor(' .. (k + 1) .. ', 1)')
  endif
enddef
def Run(dir: string, args: list<string>)
  busy = true
  out = []
  const Take = (_: channel, l: string) => {
    add(out, l)
  }
  job_start([Command()] + args, {env: {ALMANOTE_DIR: dir}, out_cb: Take, err_cb: Take, close_cb: (_) => {
    busy = false
    info = out
    Draw()
    silent! checktime
  }})
enddef
export def Open(dir: string)
  k = 0
  info = [T('確かめています…')]
  const Filter = (win: number, key: string): bool => {
    if index(["\<Esc>", 'q', "\<BS>", "\<C-q>", "\<C-c>"], key) >= 0
      popup_close(win)
      return true
    elseif index(['j', "\<Down>", "\<Tab>"], key) >= 0
      k = min([len(ITEMS) - 1, k + 1])
    elseif index(['k', "\<Up>", "\<S-Tab>"], key) >= 0
      k = max([0, k - 1])
    elseif index(["\<CR>", ' '], key) >= 0 && !busy
      info = [T('実行中…')]
      Run(dir, ITEMS[k][1] == '' ? [] : [ITEMS[k][1]])
    endif
    Draw()
    return true
  }
  id = popup_create([''], {title: ' ' .. T('スマホ（USB）') .. ' ', border: [], borderchars: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'], highlight: 'Normal', borderhighlight: ['AlmanoteBorder'], padding: [0, 1, 0, 1], cursorline: true, mapping: false, zindex: 200, minwidth: min([60, &columns - 6]), maxwidth: &columns - 6, filter: Filter, filtermode: 'a'})
  Draw()
  Run(dir, ['status'])
enddef
