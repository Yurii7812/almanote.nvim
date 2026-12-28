# 改行の決まり（画面版・スマホの句読点アプリと同じ例文 breaks.txt）。モデルは使わない
#   python3 test/breaks.py
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, '..', 'tools'))
from punct import add_blanks, join_lines

bad = 0
for case in open(os.path.join(here, 'breaks.txt'), encoding='utf-8').read()[:-1].split('\n===\n'):
    src, want = case.split('\n---\n')
    got = add_blanks(join_lines(src))
    if got != want:
        bad += 1
        print(f'NG\n--- 出た\n{got}\n--- 欲しい\n{want}')
# 空行は全体の長さで段落の大きさを変える。入っている空行と箇条書きは、そのまま
a, b = '今日は朝から雨が降ってたから、駅まで歩くのやめてバスに乗ったんだけど、かなり混んでて座れなかった。', 'でも、会社にはそんなに遅れなかったから、特に問題なかった。'
for src, want in ((f'{a}\n{b}\n\n- 牛乳', f'{a}\n\n{b}\n\n- 牛乳'), ('短いです。\nこれも短い。', '短いです。\nこれも短い。')):
    if add_blanks(src) != want:
        bad += 1
        print('NG 空行\n' + add_blanks(src))
# 長すぎる1文は、短文・中文なら真ん中に近い「、」で空ける
if add_blanks('朝のうちに洗濯を終わらせて、昼からは部屋の片付けを進めて、思ったより時間がかかったので、夕方は近くの店まで歩いて行ったんだけど、帰りに雨が降ってきたから、急いで戻って早めに寝ることにした。') != '朝のうちに洗濯を終わらせて、昼からは部屋の片付けを進めて、思ったより時間がかかったので、\n\n夕方は近くの店まで歩いて行ったんだけど、帰りに雨が降ってきたから、急いで戻って早めに寝ることにした。':
    bad += 1
    print('NG 長い1文')
print('ok' if not bad else f'{bad} 件')
sys.exit(bad)
