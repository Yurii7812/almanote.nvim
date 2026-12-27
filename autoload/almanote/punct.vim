vim9script
# 句読点を足す道具（`almanote punct` で入れた時だけ）。無ければ、失敗すれば、そのまま返す
const script = fnamemodify(expand('<script>:p'), ':h:h:h') .. '/tools/punct.py'

export def Add(text: string): string
  const dir = (empty($XDG_DATA_HOME) ? $HOME .. '/.local/share' : $XDG_DATA_HOME) .. '/almanote-punct'
  const py = dir .. '/venv/bin/python'
  # 短い文では動かさない（読み込みに少しかかるので）
  if len(text) <= 120 || !executable(py) || !filereadable(dir .. '/model.onnx')
    return text
  endif
  const out = system('timeout 8 ' .. shellescape(py) .. ' ' .. shellescape(script) .. ' ' .. shellescape(dir), text)
  return v:shell_error != 0 || empty(out) ? text : out
enddef
