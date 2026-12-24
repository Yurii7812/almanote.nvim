# almanote のインストールと更新（Windows 10 / 11）。PowerShell に貼る:
#   irm https://raw.githubusercontent.com/Yurii7812/almanote.nvim/main/install.ps1 | iex
# ・%LOCALAPPDATA%\almanote-data に、動作を確かめた版の Neovim と本体を置く（管理者権限は不要。普段の Neovim には混ざらない）
# ・almanote コマンドと、スタートメニューの almanote を作る
# もう一度動かすと更新する。書いたもの（vault）には触らない。
& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue' # 進み具合を出すと、とても遅くなる
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

  $version = 'v0.12.7'
  # 公式の配布物の sha256
  $sha = @{
    'nvim-win64'     = 'c487a2c4fbbe633b62e2c981dbd775c1fd01e11312043d15ca613532565e54ab'
    'nvim-win-arm64' = 'c39f908464ef7b6d9ab2afa8e65b649c336d28b68e9fbe2ffd37a522220fd629'
  }
  $ja = (Get-UICulture).Name -like 'ja*'
  function T($j, $e) { if ($ja) { $j } else { $e } }

  $base = Join-Path $env:LOCALAPPDATA 'almanote-data'
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('almanote-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force $tmp, (Join-Path $base 'nvim'), (Join-Path $base 'bin') | Out-Null
  try {
    # 1. Neovim
    $nvim = Join-Path $base "nvim/$version"
    if (-not (Test-Path (Join-Path $nvim 'bin/nvim.exe'))) {
      Write-Host (T "Neovim $version を入れています…" "Installing Neovim $version...")
      $name = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'nvim-win-arm64' } else { 'nvim-win64' }
      $zip = Join-Path $tmp 'nvim.zip'
      Invoke-WebRequest -UseBasicParsing "https://github.com/neovim/neovim/releases/download/$version/$name.zip" -OutFile $zip
      if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $sha[$name]) { throw (T 'Neovim のファイルが壊れています（sha256 が合いません）。' 'The Neovim download is damaged (sha256 mismatch).') }
      Expand-Archive $zip (Join-Path $tmp 'nvim')
      if (Test-Path $nvim) { Remove-Item -Recurse -Force $nvim }
      Move-Item (Join-Path $tmp "nvim/$name") $nvim
    }

    # 2. 本体（ALMANOTE_SRC があれば、そのフォルダから。試験用）
    Write-Host (T 'almanote を入れています…' 'Installing almanote...')
    if ($env:ALMANOTE_SRC) { $src = $env:ALMANOTE_SRC }
    else {
      $zip = Join-Path $tmp 'app.zip'
      Invoke-WebRequest -UseBasicParsing 'https://codeload.github.com/Yurii7812/almanote.nvim/zip/refs/heads/main' -OutFile $zip
      Expand-Archive $zip (Join-Path $tmp 'src')
      $src = (Get-ChildItem -Directory (Join-Path $tmp 'src') | Select-Object -First 1).FullName # 名前はリポジトリの名前で変わる
    }
    $new = Join-Path $tmp 'app'
    New-Item -ItemType Directory $new | Out-Null
    foreach ($f in 'init.lua', 'lua', 'bin', 'assets', 'autoload', 'plugin', 'syntax') { Copy-Item -Recurse (Join-Path $src $f) $new }
    if (-not (Test-Path (Join-Path $new 'bin/almanote.cmd'))) { throw (T '本体の取得に失敗しました。' 'Could not download almanote.') }
    $app = Join-Path $base 'app'
    if (Test-Path $app) { Remove-Item -Recurse -Force $app }
    Move-Item $new $app

    # 3. almanote コマンド（中身は本体の方にあるので、更新しても変わらない）
    $bin = Join-Path $base 'bin'
    $cmd = Join-Path $bin 'almanote.cmd'
    [IO.File]::WriteAllText($cmd, "@echo off`r`n`"%~dp0..\app\bin\almanote.cmd`" %*`r`n", [Text.Encoding]::ASCII)
    if ($env:OS -eq 'Windows_NT') {
      $path = [Environment]::GetEnvironmentVariable('Path', 'User')
      if (($path -split ';') -notcontains $bin) {
        [Environment]::SetEnvironmentVariable('Path', ((@($path -split ';' | Where-Object { $_ }) + $bin) -join ';'), 'User')
      }
      if (($env:Path -split ';') -notcontains $bin) { $env:Path += ";$bin" }

      # 4. スタートメニュー
      try {
        $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'almanote.lnk'))
        $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
        if ($wt) { $link.TargetPath = $wt.Source; $link.Arguments = "--title almanote cmd /c `"$cmd`"" }
        else { $link.TargetPath = $env:ComSpec; $link.Arguments = "/c `"$cmd`"" }
        $link.IconLocation = (Join-Path $app 'assets\almanote.ico')
        $link.WorkingDirectory = $env:USERPROFILE
        $link.Save()
      } catch { Write-Host (T 'スタートメニューには足せませんでした。' 'Could not add almanote to the Start menu.') }

      # 5. 動くか
      $ok = $false
      try { & (Join-Path $nvim 'bin/nvim.exe') --version | Out-Null; $ok = $LASTEXITCODE -eq 0 } catch {}
      if (-not $ok) {
        $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
        Write-Host (T "Neovim が動きません。Microsoft の部品が要ります。これを入れてください: https://aka.ms/vs/17/release/vc_redist.$arch.exe" "Neovim does not start. Please install this Microsoft component: https://aka.ms/vs/17/release/vc_redist.$arch.exe")
        return
      }
    }
    Write-Host ''
    Write-Host (T 'できました。スタートメニューの almanote を開くか、almanote と打つと始まります。' 'Done. Open almanote from the Start menu, or type almanote.')
  } finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}
