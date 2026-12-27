# 句読点の無い長い行に、、。？を足す。標準入力の文を、標準出力へ返す。画面版の core/punct.ts と同じ決まり
# 入れるのは `almanote punct`。モデルは hayamimi-punct-ja-4class（MIT、学習データ FineWeb-2 ODC-By）
import os, re, sys, unicodedata

MARKS = '。、！？!?…,.，．'
JA = re.compile('[ぁ-んァ-ヶ一-龠]')
SKIP = re.compile(r'^[ \t]*(\[|!\[|https?:|[|<>`]|\d+[.)] |[-*+#] )|https?://|\]\(')

def needs(line):  # 8字以上の文で、行の終わりに句読点が無いか、30字を超えて句読点の無い所がある
    t = line.strip()
    if len(t) < 8 or not prose(t):
        return False
    return t[-1] not in MARKS or any(len(x) > 30 for x in re.split('[' + re.escape(MARKS) + ']', t))

def full_width(s):
    return re.sub(r'(?<=[ぁ-んァ-ヶ一-龠ー々」』）？])\?+', lambda m: '？' * len(m.group()), s)

# 改行・空行。スマホの句読点アプリ（punct-ja の breakLines）と同じ決まり
def prose(l):
    return bool(JA.search(l)) and not SKIP.search(l) and not l.lstrip().startswith(tuple('・■□●○◆◇※①②③④⑤⑥⑦⑧⑨'))

def split_para(s):  # 段落は、短文（150字まで）35字・中文（400字まで）60字・長文100字たまった文の終わりで区切る。残りが半分に満たなければ区切らない
    out, length, i = '', 0, 0
    limit = 35 if len(s) <= 150 else 60 if len(s) <= 400 else 100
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
        if len(s) - nxt < max(10, limit // 2) or s[nxt] in '。？！」』）' or s.startswith(('という', 'っていう', 'って'), nxt):
            continue
        if length >= limit:
            out += '\n\n'
            length = 0
            i = nxt
    return out

# 行が文の途中で切れているか（次の行をつなぐ）。「。？！」で終わる行と、短い言葉を並べた行は、つながない
CONT = re.compile('([てでがをにはともへやのしばず、]|から|ので|けど|のに|たら|なら|って)$')
NOUN = re.compile('(こと|もの|かも)$')
NEXT = re.compile('^(けど|だけど|ので|のに|って|んだ|んで|です|ます)')

def continues(last, nxt):
    if last[-1] in '。？！':
        return False
    if last[-1] == '、' or NEXT.match(nxt):
        return True
    return len(last) >= 6 and bool(CONT.search(last)) and not NOUN.search(last)

def join_lines(s):  # 改行し過ぎをつなぐ。句読点を足す前に行う（切れた所に。が付かないように）
    out, para, last, gap = [], None, '', 0
    for l in s.split('\n'):
        if not l.strip():
            gap += 1
            continue
        t = l.strip()
        if para is not None and prose(l) and continues(last, t):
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

# 行を並べたメモの中の長い行は、文ごとに改行。前後が空行のひと続きの文章は、段落に分ける
def split_lines(s):
    lines = s.split('\n')
    out = []
    for i, l in enumerate(lines):
        if not prose(l):
            out.append(l)
        elif (i and lines[i - 1].strip()) or (i + 1 < len(lines) and lines[i + 1].strip()):
            out.append(re.sub('([。？！])(?![。？！」』）]|という|って|$)[ 　]*', '\\1\n', l) if len(l) > 60 else l)
        else:
            out.append(split_para(l))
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
        lines = [split_lines('\n'.join(lines))]
    sys.stdout.buffer.write('\n'.join(lines).encode('utf-8'))

if __name__ == '__main__':
    main()
