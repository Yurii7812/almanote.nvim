# 改行の決まり（画面版・スマホの句読点アプリと同じ例文 breaks.txt）。モデルは使わない
#   python3 test/breaks.py
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, '..', 'tools'))
from punct import join_lines, prose, split_para

bad = 0
for case in open(os.path.join(here, 'breaks.txt'), encoding='utf-8').read()[:-1].split('\n===\n'):
    src, want = case.split('\n---\n')
    got = '\n'.join(split_para(l) if prose(l) else l for l in join_lines(src).split('\n'))
    if got != want:
        bad += 1
        print(f'NG\n--- 出た\n{got}\n--- 欲しい\n{want}')
print('ok' if not bad else f'{bad} 件')
sys.exit(bad)
