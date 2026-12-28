# 改行の決まり（画面版・スマホの句読点アプリと同じ例文 breaks.txt）。モデルは使わない
#   python3 test/breaks.py
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, '..', 'tools'))
from punct import add_blanks, join_lines, split_lines

bad = 0
for case in open(os.path.join(here, 'breaks.txt'), encoding='utf-8').read()[:-1].split('\n===\n'):
    src, want = case.split('\n---\n')
    got = split_lines(join_lines(src))
    if got != want:
        bad += 1
        print(f'NG\n--- 出た\n{got}\n--- 欲しい\n{want}')
# 空行は全体の長さで段落の大きさを変える。入っている空行と箇条書きは、そのまま
a, b = '今日は朝から雨が降ってたから、駅まで歩くのやめてバスに乗ったんだけど、かなり混んでて座れなかった。', 'でも、会社にはそんなに遅れなかったから、特に問題なかった。'
for src, want in ((f'{a}\n{b}\n\n- 牛乳', f'{a}\n\n{b}\n\n- 牛乳'), ('短いです。\nこれも短い。', '短いです。\nこれも短い。')):
    if add_blanks(src) != want:
        bad += 1
        print('NG 空行\n' + add_blanks(src))
print('ok' if not bad else f'{bad} 件')
sys.exit(bad)
