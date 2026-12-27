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
# 空行は、話が遠い所にだけ足す。入っている空行と箇条書きは、そのまま
far = lambda a, b: 0.5 if b.startswith('話') else 0.99
if add_blanks('あ。\nい。\n話が変わる。\nう。\n\n- え', far) != 'あ。\nい。\n\n話が変わる。\nう。\n\n- え':
    bad += 1
    print('NG 空行')
print('ok' if not bad else f'{bad} 件')
sys.exit(bad)
