-- 句読点と改行を足す道具（`almanote punct` で入れた時だけ）。返すのは、文と、道具が動いたか
-- 改行はスマホの句読点アプリと同じ決まり。breaks が false なら句読点だけ
local M = {}
local T = require('almanote.lang').t
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')

local function data() return (vim.env.XDG_DATA_HOME or (vim.env.HOME or '') .. '/.local/share') .. '/almanote-punct' end

local installing = false
-- 「句読点を足す」をオンにした時、道具が無ければ裏で入れる
function M.ensure()
  if installing or vim.fn.filereadable(data() .. '/tokenizer.json') == 1 then return end
  if vim.fn.has('win32') == 1 then return vim.notify('almanote: ' .. T('句読点の道具は、Windows ではまだ使えません'), vim.log.levels.WARN) end
  installing = true
  vim.notify('almanote: ' .. T('句読点の道具を入れています（約200MB）。終わるまで開いたままにしてください'))
  vim.system({ 'sh', root .. '/tools/punct.sh' }, {}, vim.schedule_wrap(function(r)
    installing = false
    if r.code == 0 then return vim.notify('almanote: ' .. T('句読点の道具を入れました')) end
    vim.notify('almanote: ' .. T('句読点の道具を入れられませんでした') .. '\n' .. (r.stderr or ''), vim.log.levels.WARN)
  end))
end
local script = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h') .. '/tools/punct.py'

function M.add(text, breaks)
  local dir = data()
  local py = dir .. '/venv/bin/python'
  -- 短い文では動かさない（読み込みに少しかかるので）
  if vim.fn.executable(py) == 0 or vim.fn.filereadable(dir .. '/model.onnx') == 0 then return text, false end
  -- 道具がある時は、短い文を今までの改行（約22字ごと）にも回さない
  if #text <= 120 then return text, true end
  local ok, r = pcall(function() return vim.system({ py, script, dir, not breaks and 'nobreak' or nil }, { stdin = text }):wait(8000) end)
  if not ok or r.code ~= 0 or not r.stdout or r.stdout == '' then return text, false end
  return r.stdout, true
end

return M
