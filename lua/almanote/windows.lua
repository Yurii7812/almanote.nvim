-- Windows だけで使うもの
local M = {}
local fn = vim.fn

local ready
--- 日本語入力を切る（Windows の IME に直接伝える）
function M.ime_off()
  local ffi = require('ffi')
  if not ready then
    ffi.cdef([[
      void *GetForegroundWindow(void);
      void *ImmGetDefaultIMEWnd(void *);
      intptr_t SendMessageTimeoutW(void *, unsigned int, uintptr_t, intptr_t, unsigned int, unsigned int, uintptr_t *);
    ]])
    ready = { user = ffi.load('user32'), imm = ffi.load('imm32') }
  end
  local top = ready.user.GetForegroundWindow()
  local ime = top ~= nil and ready.imm.ImmGetDefaultIMEWnd(top) or nil
  -- WM_IME_CONTROL, IMC_SETOPENSTATUS, 0 = 切る
  if ime ~= nil then ready.user.SendMessageTimeoutW(ime, 0x283, 6, 0, 2, 100, nil) end
end

local function powershell(script)
  local r = vim.system({ 'powershell', '-NoProfile', '-STA', '-Command', '[Console]::OutputEncoding=[Text.Encoding]::UTF8; ' .. script }, { text = true }):wait(15000)
  return r.stdout or ''
end

--- クリップボードの画像・ファイル。文字が入っていれば、時間のかかる PowerShell は動かさない
function M.clipboard()
  if fn.getreg('+') ~= '' or fn.executable('powershell') == 0 then return {} end
  local png = vim.fs.normalize(fn.tempname()) .. '.png'
  local out = powershell(([[Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$c=[Windows.Forms.Clipboard]
if($c::ContainsFileDropList()){$c::GetFileDropList()|%%{'file://'+$_}}elseif($c::ContainsImage()){$c::GetImage().Save('%s',[Drawing.Imaging.ImageFormat]::Png);'image'}]]):format((png:gsub("'", "''"))))
  if out:find('file://', 1, true) then
    return { ['text/uri-list'] = true }, function()
      return (out:gsub('file://([^\r\n]+)', function(p) return 'file:///' .. p:gsub('\\', '/'):gsub('%%', '%%25') end))
    end
  elseif out:find('image', 1, true) then
    return { ['image/png'] = true }, function()
      local f = io.open(png, 'rb')
      local s = f and f:read('*a') or ''
      if f then f:close() end
      os.remove(png)
      return s
    end
  end
  return {}
end

return M
