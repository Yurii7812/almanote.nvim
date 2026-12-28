vim9script
# 句読点と改行を足す道具（`almanote punct` で入れた時だけ）。返すのは [文, 道具が動いたか]
# 改行はスマホの句読点アプリと同じ決まり。breaks が false なら句読点だけ
const script = fnamemodify(expand('<script>:p'), ':h:h:h') .. '/tools/punct.py'

export def Add(text: string, breaks: bool): list<any>
  const dir = (empty($XDG_DATA_HOME) ? $HOME .. '/.local/share' : $XDG_DATA_HOME) .. '/almanote-punct'
  const py = dir .. '/venv/bin/python'
  # 短い文では動かさない（読み込みに少しかかるので）
  if !executable(py) || !filereadable(dir .. '/model.onnx')
    return [text, false]
  endif
  # 道具がある時は、短い文を今までの改行（約22字ごと）にも回さない
  if len(text) < 24
    # それだけの短い文は「。」を取る
    const body = substitute(text, '[。．]\+$', '', '')
    if body =~# '^\%([ァ-ヶー一-龠々]\+\|[ぁ-んー〜～]\{1,6}\|お疲れ様\|お疲れさま\|了解です\)$'
      return [body, true]
    endif
    return [text, true]
  endif
  const out = system('timeout 8 ' .. shellescape(py) .. ' ' .. shellescape(script) .. ' ' .. shellescape(dir) .. (breaks ? '' : ' nobreak'), text)
  return v:shell_error != 0 || empty(out) ? [text, false] : [out, true]
enddef
