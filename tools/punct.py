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
TOPIC = ('それと', 'それから', 'あと、', 'あとは', 'ところで', '次に', 'つぎに', 'さて', 'ちなみに', 'でも', 'そういえば', 'そういうのは', '一方', '最後に', 'それでは', 'じゃあ', '午前中は', '午後は', '夕方', '夜は', '帰りに')

def prose(l):
    return bool(JA.search(l)) and not SKIP.search(l) and not l.lstrip().startswith(tuple('・■□●○◆◇※①②③④⑤⑥⑦⑧⑨'))

def split_para(s):  # 文の終わりで、60字たまった時か、40字たまって話が変わる時に空行
    out, length, i = '', 0, 0
    while i < len(s):
        c = s[i]
        out += c
        i += 1
        length += 1
        if c not in '。？！':
            continue
        nxt = i
        while nxt < len(s) and s[nxt] in ' 　':
            nxt += 1
        if len(s) - nxt < 10 or s[nxt] in '。？！」』）' or s.startswith(('という', 'っていう', 'って'), nxt):
            continue
        if length >= 60 or (length >= 40 and s.startswith(TOPIC, nxt)):
            out += '\n\n'
            length = 0
            i = nxt
    return out

# 行が文の途中で切れているか（次の行をつなぐ）。短い言葉を並べた行は、つながない
CONT = re.compile('([てでがをにはともへやのしば、。？！]|から|ので|けど|のに|たら|なら|って)$')
NOUN = re.compile('(こと|もの)$')
ENDING = re.compile('(です|ます|ました|ません|でした|った|いた|んだ|だね|よね|かな)$')
NEXT = re.compile('^(けど|だけど|ので|のに|って|んだ|んで|です|ます)')

def continues(para, last, nxt):
    if para[-1] in '。？！、' or NEXT.match(nxt):
        return True
    return (len(last) >= 6 and bool(CONT.search(last)) and not NOUN.search(last)) or (len(last) >= 12 and bool(ENDING.search(last)))

def join_lines(s):  # 改行し過ぎをつなぐ。句読点を足す前に行う（切れた所に。が付かないように）
    out, para, last, gap = [], None, '', 0
    for l in s.split('\n'):
        if not l.strip():
            gap += 1
            continue
        t = l.strip()
        if para is not None and prose(l) and continues(para, last, t):
            para += t
            last, gap = t, 0
            continue
        if para is not None:
            out.append(para)
        while gap:
            if not out or out[-1]:
                out.append('')
            gap -= 1
        if prose(l):
            para, last = l.rstrip(), t
        else:
            para = None
            out.append(l)
    if para is not None:
        out.append(para)
    out += [''] * gap
    return '\n'.join(out)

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
            mark[ends[b - 1]] = ['', '、', '。', '。'][top]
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
    if breaks:
        text = join_lines(text)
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
        lines = [split_para(l) if prose(l) else l for l in lines]
    sys.stdout.buffer.write('\n'.join(lines).encode('utf-8'))

if __name__ == '__main__':
    main()
