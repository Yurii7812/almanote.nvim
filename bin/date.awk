# 開いた日の日付を、年・月・日が縦に流れる形で出す（真ん中が今日）。bin/almanote から使う。
#   awk -v today=2026-12-24 -v cols=80 -v rows=24 -f date.awk
# 端末に入らない時は、1行だけにする。

# 文字列 t を、x 列目から、上下の真ん中を k*gap ずらして置く。sx・sy は1点の大きさ。縦の1点は半行
function put(t, x, sx, sy, k, gap, color,    i, r, c, a, b, g, line, w, y, top) {
  top = int((H - 5 * sy) / 2) + k * gap
  for (i = 1; i <= length(t); i++) {
    g = font[substr(t, i, 1)]
    w = (length(g) - 4) / 5
    for (r = 0; r < 5; r++) {
      line = substr(g, r * (w + 1) + 1, w)
      for (c = 0; c < w; c++) {
        if (substr(line, c + 1, 1) != "#") continue
        for (a = 0; a < sy; a++) {
          y = top + r * sy + a
          if (y >= 0 && y < H) for (b = 0; b < sx; b++) dot[y, x + c * sx + b] = color
        }
      }
    }
    x += w * sx + 1
  }
}

function days(y, m) {
  if (m == 2) return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
  return m == 4 || m == 6 || m == 9 || m == 11 ? 30 : 31
}

BEGIN {
  split(today, t, "-"); y = t[1] + 0; m = t[2] + 0; d = t[3] + 0
  split("JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC", month, " ")
  OFF = "\033[0m"
  # 1 = 前後（薄い灰色）、2 = 今日（端末の文字の色）、3 = 日（赤）
  ink[1] = "\033[38;5;240m"; ink[2] = "\033[39m"; ink[3] = "\033[38;5;203m"
  W = 57; H = 30 # 30点 = 15行
  if (cols < W + 4 || rows < H / 2 + 3) {
    printf "\n  \033[1m%d %s %s%02d%s\n\n", y, month[m], ink[3], d, OFF
    exit
  }
  font["0"] = "### # # # # # # ###"; font["1"] = " #  ##   #   #  ###"
  font["2"] = "###   # ### #   ###"; font["3"] = "###   # ###   # ###"
  font["4"] = "# # # # ###   #   #"; font["5"] = "### #   ###   # ###"
  font["6"] = "### #   ### # # ###"; font["7"] = "###   #   #   #   #"
  font["8"] = "### # # ### # # ###"; font["9"] = "### # # ###   # ###"
  font["A"] = " ##  #  # #### #  # #  #"; font["B"] = "###  #  # ###  #  # ### "
  font["C"] = " ### #    #    #     ###"; font["D"] = "###  #  # #  # #  # ### "
  font["E"] = "#### #    ###  #    ####"; font["F"] = "#### #    ###  #    #   "
  font["G"] = " ### #    # ## #  #  ###"; font["J"] = "  ##    #    # #  #  ## "
  font["L"] = "#    #    #    #    ####"; font["M"] = "#   # ## ## # # # #   # #   #"
  font["N"] = "#  # ## # # ## #  # #  #"; font["O"] = " ##  #  # #  # #  #  ## "
  font["P"] = "###  #  # ###  #    #   "; font["R"] = "###  #  # ###  # #  #  #"
  font["S"] = " ### #     ##     # ### "; font["T"] = "#### ##   ##   ##   ##  "
  font["U"] = "#  # #  # #  # #  #  ## "; font["V"] = "#  # #  # #  # #  #  ## "
  font["Y"] = "#  # #  #  ###    # ### "

  for (k = -1; k <= 1; k++) put(y + k "", 0, 2, 3, k, 18, k ? 1 : 2)
  for (k = -2; k <= 2; k++) {
    put(month[(m + k + 11) % 12 + 1], 31, 1, 1, k, 7, k ? 1 : 2)
    n = d + k
    if (n < 1) n += days(y, m == 1 ? 12 : m - 1)
    else if (n > days(y, m)) n -= days(y, m)
    put(sprintf("%02d", n), 50, 1, 1, k, 7, k ? 1 : 3)
  }

  print ""
  for (r = 0; r < H; r += 2) {
    out = "  "; now = 0
    for (c = 0; c < W; c++) {
      a = dot[r, c]; b = dot[r + 1, c]
      if (!a && !b) { out = out " "; continue }
      k = a ? a : b
      if (k != now) { out = out ink[k]; now = k }
      out = out (a && b ? "█" : a ? "▀" : "▄")
    }
    sub(/ +$/, "", out)
    print out OFF
  }
  print ""
}
