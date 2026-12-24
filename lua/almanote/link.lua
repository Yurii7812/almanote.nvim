-- 外の AI からの入口を、almanote を開いている間だけ裏で動かす。中身は mcp_server.lua
local M = {}
local fn = vim.fn

local job
--- url = 出来た入口、by = つながってきた AI の名前、err = 止まった理由
M.state = {}
local listeners = {}

local function tell(ev)
  for _, f in pairs(listeners) do pcall(f, ev) end
end

function M.on(key, f) listeners[key] = f end
function M.running() return job ~= nil end

function M.stop()
  if not job then return end
  local j = job
  job = nil
  M.state = {}
  pcall(fn.chanclose, j, 'stdin') -- これで向こうが、ngrok なども閉じてから終わる
end

function M.start()
  if job then return end
  M.state = {}
  local here = vim.fs.normalize(fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h'))
  local rest, errs, id = '', '', nil
  local function line(l)
    local ok, ev = pcall(vim.json.decode, l)
    if not ok or type(ev) ~= 'table' or not ev.event or job ~= id then return end
    if ev.event == 'url' then M.state.url, M.state.err = ev.url, nil
    elseif ev.event == 'hello' then M.state.by = ev.name
    elseif ev.event == 'closed' or ev.event == 'busy' then M.state.err = ev end
    tell(ev)
  end
  -- detach: almanote が終わる時に待たせない。閉じたことは、向こうが標準入力で知る
  id = fn.jobstart({ vim.v.progpath, '--headless', '-l', here .. '/mcp_server.lua', 'serve', 'app' }, {
    detach = true,
    on_stdout = function(_, d)
      d[1] = rest .. d[1]
      rest = table.remove(d)
      for _, l in ipairs(d) do line((l:gsub('\r$', ''))) end
    end,
    on_stderr = function(_, d) errs = (errs .. table.concat(d, '\n')):sub(-600) end,
    on_exit = function()
      if job ~= id then return end
      job = nil
      M.state.url = nil
      if not M.state.err then
        M.state.err = { event = 'closed', why = vim.trim(errs) }
        tell(M.state.err)
      end
    end,
  })
  job = id > 0 and id or nil
  return job ~= nil
end

return M
