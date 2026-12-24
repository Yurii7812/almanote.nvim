@echo off
setlocal
if /i "%~1"=="--update" powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Yurii7812/almanote.nvim/main/install.ps1 | iex" & exit /b
set "base=%LOCALAPPDATA%\almanote-data"
set "nvim=%base%\nvim\v0.12.7\bin\nvim.exe"
if defined ALMANOTE_NVIM set "nvim=%ALMANOTE_NVIM%"
if not exist "%nvim%" echo almanote: Neovim not found: "%nvim%". Please install again. 1>&2 & exit /b 1
set "NVIM_APPNAME=almanote"
if /i "%~1"=="mcp" goto mcp
if /i "%~1"=="--vault" set "ALMANOTE_CHOOSE=1" & shift & goto open
if /i "%~1"=="--tutorial" set "ALMANOTE_TUTORIAL=1" & shift & goto open
set "use="
if /i "%~1"=="vim" set "use=vim"
if /i "%~1"=="nvim" set "use=nvim"
if "%use%"=="vim" where vim >nul 2>nul || (echo almanote: Vim not found. 1>&2 & exit /b 1)
if defined use >"%base%\editor" echo %use%& goto open
if not "%~1"=="" goto run
if exist "%base%\editor" set /p use=<"%base%\editor"
if "%use%"=="vim" where vim >nul 2>nul || set "use=nvim"
:open
chcp 65001 >nul
set "cols=0" & set "rows=0"
if defined WT_SESSION for /f "tokens=1,2" %%a in ('powershell -NoProfile -Command "$s=$Host.UI.RawUI.WindowSize; \"$($s.Width) $($s.Height)\""') do set "cols=%%a" & set "rows=%%b"
if defined WT_SESSION "%nvim%" -l "%base%\app\bin\date.lua" %cols% %rows%
if "%use%"=="vim" vim --cmd "let &rtp = '%base%\app,' .. &rtp" -c Almanote & exit /b
"%nvim%" -u "%base%\app\init.lua"
exit /b
:run
"%nvim%" -u "%base%\app\init.lua" %*
exit /b
:mcp
if /i "%~2"=="web" "%nvim%" --headless -l "%base%\app\lua\almanote\mcp_server.lua" web & exit /b 1
"%nvim%" --headless -l "%base%\app\lua\almanote\mcp_server.lua"
