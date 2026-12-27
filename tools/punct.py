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

def join_lines(s):  # 1回だけの改行は気にせずつなぐ（短い単語の並びは残す）。空行は、文の途中でなければ残す。句読点を足す前に行う（切れた所に。が付かないように）
    out, para, last, gap = [], None, '', 0
    for l in s.split('\n'):
        if not l.strip():
            gap += 1
            continue
        t = l.strip()
        if para is not None and prose(l) and (continues(last, t) or not gap and min(len(last), len(t)) >= 6):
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

def split_lines(s):  # 1文を1行に
    return '\n'.join(re.sub('([。？！])(?![。？！」』）]|という|っていう|って|$)[ 　]*', '\\1\n', l) if prose(l) else l for l in s.split('\n'))

# 話が変わる所に空行を足す（隣り合う行の意味の近さで判断。入っている空行は消さない）
CUE = ('それと', 'それから', 'ところで', '次に', 'さて', 'そういえば', '一方', '最後に', 'あと、', 'ちなみに', '仕事', '帰り', '夜は')
NEAR = 0.85  # これより遠ければ、話が変わったと見る

def add_blanks(text, similarity):
    lines = text.split('\n')
    out, block = [], []

    def flush():
        last = 0
        for i, l in enumerate(block):
            if i - last >= 2 and len(block) - i >= 2 and similarity(block[i - 1], l) - (0.03 if l.startswith(CUE) else 0) < NEAR:
                out.append('')
                last = i
            out.append(l)
        block.clear()

    for l in lines:
        if l.strip() and prose(l):
            block.append(l)
        else:
            flush()
            out.append(l)
    flush()
    return '\n'.join(out)

def topic_similarity(d):  # 道具が無ければ None
    model, tok = os.path.join(d, 'topic.onnx'), os.path.join(d, 'topic-tokenizer.json')
    if not (os.path.exists(model) and os.path.exists(tok)):
        return None
    import numpy as np
    import onnxruntime as ort
    from tokenizers import Tokenizer
    tokenizer = Tokenizer.from_file(tok)
    tokenizer.enable_truncation(512)
    session = ort.InferenceSession(model, providers=['CPUExecutionProvider'])
    names = [i.name for i in session.get_inputs()]
    seen = {}

    def embed(s):
        if s not in seen:
            ids = np.array([tokenizer.encode('query: ' + s).ids], dtype=np.int64)
            feed = {'input_ids': ids, 'attention_mask': np.ones_like(ids), 'token_type_ids': np.zeros_like(ids)}
            v = session.run(None, {k: feed[k] for k in names})[0][0].mean(0)
            seen[s] = v / np.linalg.norm(v)
        return seen[s]

    return lambda a, b: float(embed(a) @ embed(b))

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
        text = split_lines('\n'.join(lines))
        similarity = topic_similarity(sys.argv[1]) if text.count('\n') >= 3 else None
        lines = [add_blanks(text, similarity) if similarity else text]
    sys.stdout.buffer.write('\n'.join(lines).encode('utf-8'))

if __name__ == '__main__':
    main()
