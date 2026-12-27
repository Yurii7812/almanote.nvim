# 句読点の無い長い行に、、。？を足す。標準入力の文を、標準出力へ返す。画面版の core/punct.ts と同じ決まり
# 入れるのは `almanote punct`。モデルは hayamimi-punct-ja-4class（MIT、学習データ FineWeb-2 ODC-By）
import os, re, sys, unicodedata

MARKS = '。、！？!?…,.，．'
JA = re.compile('[ぁ-んァ-ヶ一-龠]')
SKIP = re.compile(r'^[ \t]*(\[|!\[|https?:|[|<>`]|\d+[.)] |[-*+#] )|https?://|\]\(')

def needs(line):
    if len(line) <= 40 or not JA.search(line) or SKIP.search(line):
        return False
    return len(line) / (sum(c in MARKS for c in line) + 1) > 30

def full_width(s):
    return re.sub(r'(?<=[ぁ-んァ-ヶ一-龠ー々」』）？])\?+', lambda m: '？' * len(m.group()), s)

# 改行・空行。スマホの句読点アプリ（punct-ja の breakLines）と同じ決まり
TOPIC = ('それと', 'それから', 'あと、', 'あとは', 'ところで', '次に', 'つぎに', 'さて', 'ちなみに', 'でも', 'そういえば', 'そういうのは', '一方', '最後に', 'それでは', 'じゃあ')

def break_lines(s):
    out, length, block, i = '', 0, 0, 0  # block: 最後の空行からの文字数
    while i < len(s):
        c = s[i]
        out += c
        i += 1
        length += 1
        block += 1
        end = c in '。？！'
        if not end and not (c == '、' and length >= 50):
            continue
        nxt = i
        while nxt < len(s) and s[nxt] in ' 　':
            nxt += 1
        if nxt >= len(s) or s[nxt] in '。？！」』）':
            continue
        topic = s.startswith(TOPIC, nxt)
        rest = len(s) - nxt >= 10
        blank = rest and end and (block >= 80 or (topic and block >= 40))
        if blank or (topic and length >= 15) or (rest and length >= 35):
            out += '\n\n' if blank else '\n'
            length = 0
            if blank:
                block = 0
            i = nxt
    return out

def restore(text, tokenizer, session):
    import numpy as np
    start = len(text) - len(text.lstrip())
    body, ends, at, norm = text.strip(), [], start, ''
    for c in re.findall(r'[\s\S][ﾞﾟ]*', body):  # モデルには NFKC にした字を渡し、位置は元の字に対応させる
        at += len(c)
        n = ' ' if c.isspace() else unicodedata.normalize('NFKC', c)
        norm += n
        ends += [at] * len(n)
    if not norm:
        return text
    enc = tokenizer.encode(norm)
    ids = np.array([enc.ids], dtype=np.int64)
    logits = session.run(['logits'], {'input_ids': ids, 'attention_mask': np.ones_like(ids)})[0][0]
    mark = {}
    for l, (a, b) in zip(logits, enc.offsets):
        if b <= a:
            continue
        p = np.exp(l - l.max())
        top = 0  # ！は使わない。、は確かな時だけ
        for k in (1, 2, 3):
            if not (k == 1 and p[1] / p.sum() < 0.5) and l[k] > l[top]:
                top = k
        if top:
            mark[ends[b - 1]] = ['', '、', '。', '？'][top]
    out = ''
    for i, c in enumerate(text):
        out += c
        m = mark.get(i + 1)
        if m and c not in MARKS and not (i + 1 < len(text) and text[i + 1] in MARKS):
            out += m
    return out

def main():
    text = sys.stdin.buffer.read().decode('utf-8')
    breaks = sys.argv[2:] != ['nobreak']
    lines = text.split('\n')
    if any(needs(l) for l in lines):
        import onnxruntime as ort
        from tokenizers import Tokenizer
        d = sys.argv[1]
        tokenizer = Tokenizer.from_file(os.path.join(d, 'tokenizer.json'))
        session = ort.InferenceSession(os.path.join(d, 'model.onnx'), providers=['CPUExecutionProvider'])
        for i, l in enumerate(lines):
            if needs(l):
                lines[i] = full_width(''.join(restore(l[j:j + 400], tokenizer, session) for j in range(0, len(l), 400)))
    if breaks:
        lines = [break_lines(l) if JA.search(l) and not SKIP.search(l) else l for l in lines]
    sys.stdout.buffer.write('\n'.join(lines).encode('utf-8'))

main()
