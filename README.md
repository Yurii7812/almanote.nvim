# almalog

何も考えずに書いて、あとから目次、週、月へと縮めていくジャーナル。Neovim で動きます。全部オフラインで、中身はただの md ファイルです。

## インストール（Linux / macOS）

```sh
curl -fsSL https://raw.githubusercontent.com/Yurii7812/almalog/main/install.sh | sh
```

専用の Neovim ごと入ります。普段の Neovim と設定には混ざりません。管理者権限も要りません。

更新は `almalog --update`、起動は `almalog` です。

## 流れ

1. `almalog` で今日のジャーナルが開く。書く
2. `Space m` で、左にジャーナル、右に目次が並ぶ。読みながら箇条書きにする
3. `Space u` で、左に目次、右に週のファイルが並ぶ。その日のトピックを書く
4. もう一度 `Space u` で、左に週、右に月。週のトピックを書く

トピックは、いつも一つ上のファイルに書きます。全部やらなくても構いません。

## キー

| キー | 動き |
|---|---|
| `Space j` | 今日を開いて、一番下から書く |
| `Space m` | ジャーナル｜目次。もう一度押すと閉じる |
| `Space u` | 上へ（日 → 週 → 月 → 年） |
| `Space s` | 全部のファイルから検索（新しい順） |
| `Tab` / `Shift+Tab` | 次／前のリンクへ |
| `Enter` | リンクを開く |

目次を書いている途中（挿入モード）だけ、`Tab` / `Shift+Tab` は左を次／前の30行へ進めます。書くことがなければ、そのまま `Tab` で飛ばせます。

## ファイル

`~/almalog/` に入ります。保存は自動です。

```
2026-12-23.md   日（目次とジャーナル）
2026-W52.md     週（日のトピック）
2026-12.md      月（週のトピック）
2026.md         年（月のトピック）
```

- 本文には30行ごとに `<a id="1"></a>` という目印が入ります（`Space m` を押した時）。画面では見えません
- 週は月曜始まり。月をまたぐ週は、月曜がある月に入ります
- 0時を過ぎても、開いているファイルにそのまま書けます。次に `Space j` を押すと新しい日になります

## 設定

`~/.config/almalog/config.lua`（無くても動きます）

```lua
return {
  dir = '~/almalog',
  lines = 30,
  keys = { today = '<Space>j', toc = '<Space>m', up = '<Space>u', search = '<Space>s' },
}
```

## 消す

```sh
rm -rf ~/.local/share/almalog ~/.local/bin/almalog
```

`~/almalog/` のジャーナルは残ります。
