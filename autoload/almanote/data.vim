vim9script
# Neovim 版と同じ表（言葉の訳・文節・色）。data.json は test/vimdata.lua が作る
var data: dict<any> = {}
const PATH = expand('<sfile>:p:h') .. '/data.json'
export def Get(): dict<any>
  if empty(data)
    data = json_decode(join(readfile(PATH), ''))
  endif
  return data
enddef
