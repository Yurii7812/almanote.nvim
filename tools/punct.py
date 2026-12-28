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

def join_lines(s):  # すでにある改行は残し、文の途中で切れた所だけつなぐ。空行は、文の途中でなければ残す。句読点を足す前に行う（切れた所に。が付かないように）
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

def split_lines(s):  # 文の切れ目で分ける（空行を入れる場所を探すのに使う）
    return '\n'.join(re.sub('([。？！])(?![。？！」』）]|という|っていう|って|$)[ 　]*', '\\1\n', l) if prose(l) else l for l in s.split('\n'))

# 空行は全体の長さで段落の大きさを変える：150字まで35字、400字まで60字、それより長ければ100字たまった文の終わり。
# 残りが半分に満たなければ区切らない。入っている空行と、文の形でない行は、そのまま
def halve(p, most):  # 長すぎるかたまりは、真ん中に近い「。」で空ける。無ければ「、」（前後が20字以上ある所だけ）
    for marks in ('。？！', '、'):
        at = [i + 1 for i, c in enumerate(p) if c in marks and len(p[:i + 1].strip()) >= 20 and len(p[i + 1:].strip()) >= 20
              and p[i + 1] not in '。？！」』）']
        if at:
            break
    if len(p.strip()) <= most or not at:
        return p
    m = min(at, key=lambda i: abs(i - len(p) / 2))
    return halve(p[:m], most) + '\n\n' + halve(p[m:], most)

def add_blanks(text):
    n = len(text.replace('\n', ''))
    limit = 35 if n <= 150 else 60 if n <= 400 else 100
    most = 80 if n <= 150 else 120 if n <= 400 else None  # これより長いかたまりは「、」でも空ける。長文はしない
    out, block = [], []

    def flush():  # 行の中の文の切れ目にも空行を入れる。空行でない所に、改行は足さない
        parts = [(s, j > 0) for l in block for j, s in enumerate(split_lines(l).split('\n'))]
        length, rest, buf, blank = 0, sum(len(s.strip()) for s, _ in parts), '', False
        for s, same in parts:
            if buf:
                buf += '\n\n' if blank else '' if same else '\n'
            buf += s
            length += len(s.strip())
            rest -= len(s.strip())
            blank = length >= limit and (s.rstrip()[-1] in '。？！' or len(s.strip()) >= 8) and rest >= max(10, limit // 2)
            if blank:
                length = 0
        if parts:
            out.append('\n'.join(halve(l, most) for l in buf.split('\n')) if most else buf)
        block.clear()

    for l in text.split('\n'):
        if l.strip() and prose(l):
            block.append(l)
        else:
            flush()
            out.append(l)
    flush()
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
        lines = [add_blanks('\n'.join(lines))]
    sys.stdout.buffer.write('\n'.join(lines).encode('utf-8'))

if __name__ == '__main__':
    main()
