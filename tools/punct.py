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

def full_width(s):  # 日本語の行で、文の終わりの ? を ？ にする。URL などの中の ? は、次が日本語や空白ではないので残る
    return re.sub(r'(?<=[^\s?])\?+(?=$|\s|[ぁ-んァ-ヶ一-龠」』）])', lambda m: '？' * len(m.group()), s)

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

# 空行は字数の境目で決めず、ゆるく決める。ちょうどいい段落の長さは全体が長いほど少しずつ大きくし（30〜100字）、
# それに近くなる切れ目を全体を見て選ぶ。「。」と入っている改行が先で、「、」は切ったほうがずっと読みやすい時だけ
COMMA = 0.25  # 「、」で切る分の重み
SHORTEST = 12  # これより短い段落は作らない

def fit(pieces, want):  # pieces = [(文字, 切らない時のつなぎ, 切る重み)]。空行を入れて返す
    n = len(pieces)
    best, back = [0.0] + [None] * n, [0] * (n + 1)
    for j in range(1, n + 1):
        length = 0
        for i in range(j - 1, -1, -1):
            length += len(pieces[i][0].strip())
            cost = best[i] + ((length - want) / want) ** 2 + (pieces[i][2] if i else 0) + (10 if length < SHORTEST and (i or j < n) else 0)
            if best[j] is None or cost < best[j]:
                best[j], back[j] = cost, i
    cuts, j = set(), n
    while j:
        j = back[j]
        cuts.add(j)
    return ''.join(('' if not k else '\n\n' if k in cuts else sep) + t for k, (t, sep, _) in enumerate(pieces))

def add_blanks(text):
    want = min(100, max(30, len(text.replace('\n', '')) * 0.2 + 15))
    out, block = [], []

    def flush():
        pieces = []
        for line in block:
            for j, sentence in enumerate(split_lines(line).split('\n')):
                for k, part in enumerate(re.findall('[^、]*、|[^、]+$', sentence)):
                    pieces.append((part, '' if j or k else '\n', COMMA if k else 0))
        if pieces:
            out.append(fit(pieces, want))
        block.clear()

    for l in text.split('\n'):
        if l.strip() and prose(l):
            block.append(l)
        else:
            flush()
            out.append(l)
    flush()
    return '\n'.join(out)

# あいさつや単語だけの文。「。」は付けず、付いていたら取る（漢字・カタカナ・英数だけは10字まで、ひらがなだけは6字まで、ほかは下の一覧）
GREETINGS = ('おはようございます', 'ありがとうございます', 'ありがとうございました', 'おやすみなさい', 'お疲れ様でした', 'お疲れさまでした', 'よろしくお願いします', 'よろしくお願いいたします', 'お疲れ様', 'お疲れさま', 'お疲れ様です', 'お疲れさまです', 'お願いします', 'よろしくです', '了解です', '了解しました')

def alone(text):  # それだけの文なら「。」を取った文、そうでなければ None
    t = text.strip()
    body = re.sub('[。．]+$', '', t)
    if '\n' in body or not prose(body) or re.search('[。、！？!?]', body):
        return None
    return text.replace(t, body) if re.fullmatch('[ァ-ヶー一-龠々A-Za-z0-9Ａ-Ｚａ-ｚ０-９]{1,10}|[ぁ-んー〜～]{1,6}', body) or body in GREETINGS else None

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
    if alone(text) is not None:
        sys.stdout.buffer.write(alone(text).encode('utf-8'))
        return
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
                lines[i] = ''.join(restore(l[j:j + 400], tokenizer, session) for j in range(0, len(l), 400))
    lines = [full_width(l) if prose(l) else l for l in lines]  # 初めから ? で終わっている行も
    if breaks:
        lines = [add_blanks('\n'.join(lines))]
    sys.stdout.buffer.write('\n'.join(lines).encode('utf-8'))

if __name__ == '__main__':
    main()
