-- 書き方のマニュアル（~/.config/almanote/manual.md）。AI は、ジャーナルに入れる前に読む。書き換えられるのは本人だけ
local M = {}

local DEFAULT = {
  ja = [[
# 書き方

- 一文ごとに改行する。長い文は「けど」「って」などの切れ目で改行する
- 1行は20〜40字くらい。短い一言だけの行も、そのままでいい
- 考えが少し動いたら、空行を入れる
- 話が変わったら、--- で区切る
- 「うーん」「どうしよう」「かも」などは消さない
- 句点は無理に付けない。見出しは付けない

# 例

うーん、傘どうしよう。

降るかもって言ってたけど、
今は晴れてるし。

まあ荷物になるくらいなら、濡れてもいいか。

---

そういえば、りんごが安かった。
]],
  en = [[
# How to write

- One sentence per line. Break long sentences where the speaker would pause
- Keep lines short, around 40-80 characters. A line of just a few words is fine
- Leave a blank line when the thought shifts a little
- Separate with --- when the topic changes
- Keep "hmm", "maybe" and other hesitations
- Do not add headings
]],
  ru = [[
# Как писать

- Одно предложение — одна строка. Длинные предложения переносить там, где говорящий сделал бы паузу
- Строки короткие, примерно 40–80 знаков. Строка из пары слов — это нормально
- Когда мысль немного сдвинулась — пустая строка
- Когда тема сменилась — разделять с помощью ---
- «Хм», «может быть» и другие колебания не убирать
- Заголовки не добавлять
]],
}

function M.path() return vim.fn.stdpath('config') .. '/manual.md' end

--- 今のマニュアル。まだ無ければ初めの形
function M.read(lang)
  local f = io.open(M.path(), 'r')
  if not f then return DEFAULT[lang] or DEFAULT.ja end
  local s = f:read('*a')
  f:close()
  return s
end

--- 書き換えられるように、ファイルを用意する
function M.prepare(lang)
  if not vim.uv.fs_stat(M.path()) then require('almanote.tree').write(M.path(), M.read(lang)) end
  return M.path()
end

return M
