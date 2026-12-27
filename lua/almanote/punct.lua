-- 句読点と改行を足す道具（`almanote punct` で入れた時だけ）。返すのは、文と、道具が動いたか
-- 改行はスマホの句読点アプリと同じ決まり。breaks が false なら句読点だけ
local M = {}
local script = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h') .. '/tools/punct.py'

function M.add(text, breaks)
  local dir = (vim.env.XDG_DATA_HOME or (vim.env.HOME or '') .. '/.local/share') .. '/almanote-punct'
  local py = dir .. '/venv/bin/python'
  -- 短い文では動かさない（読み込みに少しかかるので）
  if #text <= 120 or vim.fn.executable(py) == 0 or vim.fn.filereadable(dir .. '/model.onnx') == 0 then return text, false end
  local ok, r = pcall(function() return vim.system({ py, script, dir, not breaks and 'nobreak' or nil }, { stdin = text }):wait(8000) end)
  if not ok or r.code ~= 0 or not r.stdout or r.stdout == '' then return text, false end
  return r.stdout, true
end

return M
