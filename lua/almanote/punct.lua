-- 句読点を足す道具（`almanote punct` で入れた時だけ）。無ければ、失敗すれば、そのまま返す
local M = {}
local script = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h') .. '/tools/punct.py'

function M.add(text)
  local dir = (vim.env.XDG_DATA_HOME or (vim.env.HOME or '') .. '/.local/share') .. '/almanote-punct'
  local py = dir .. '/venv/bin/python'
  -- 短い文では動かさない（読み込みに少しかかるので）
  if #text <= 120 or vim.fn.executable(py) == 0 or vim.fn.filereadable(dir .. '/model.onnx') == 0 then return text end
  local ok, r = pcall(function() return vim.system({ py, script, dir }, { stdin = text }):wait(8000) end)
  if not ok or r.code ~= 0 or not r.stdout or r.stdout == '' then return text end
  return r.stdout
end

return M
