#!/usr/bin/env python3
# 華語 語法檢查: builds zh_grammar.sqlite, the data the app's offline grammar checker (轉換 → 語法) reads.
#
# What's in it, and where it's from (all openly licensed; the file is built on your Mac, never put in the repository):
#   - words, how often they're used, and their word classes: jieba's dictionary (dict.txt, MIT)
#   - 簡體 for each 繁體 character, each character's pinyin, each noun's measure words (CL:): CC-CEDICT (CC BY-SA 4.0)
#   - how often each word follows each other word (the "bigrams" the checker compares sentences with), counted in:
#       * Tatoeba's Mandarin sentences (CC BY 2.0 FR): everyday sentences, counted five times over
#       * Chinese Wikipedia (CC BY-SA 4.0): millions of sentences of written Chinese
#
#   python3 build_zh_grammar.py OUT.sqlite --jieba dict.txt --cedict cedict_ts.u8 [--tatoeba cmn_sentences.tsv(.bz2)]
#                               [--wiki zhwiki-latest-pages-articles.xml.bz2] [--max-sentences 8000000] [--min-count 4]
#
# Everything is counted in 簡體 (every 繁體 character has one 簡體 one, not the other way round); the app turns what you
# write into 簡體 the same way before it checks it, and shows the result in your own characters.

import argparse, bz2, collections, heapq, io, math, multiprocessing as mp, os, re, sqlite3, struct, sys, tempfile, time

VERSION = 1
NUM, LAT, BOS, EOS, UNK = "<NUM>", "<LAT>", "<s>", "</s>", "<unk>"
ID_BITS = 21                       # word ids < 2 097 152; a pair is id1 << 21 | id2
MAXLEN = 7                         # the longest word looked for

def is_han(ch):
    o = ord(ch)
    return 0x4E00 <= o <= 0x9FFF or 0x3400 <= o <= 0x4DBF or 0x20000 <= o <= 0x2FFFF or 0xF900 <= o <= 0xFAFF

def say(*a):
    print(*a, file=sys.stderr, flush=True)

# ---------------------------------------------------------------- the dictionaries

def read_cedict(path):
    """CC-CEDICT: 繁 → 簡 for single characters (and back), each 簡 character's pinyin (no tones), each word's measure
    words. A character's 簡體 is the one most words give it, and only when most words change it (as the app does)"""
    changed, kept = collections.defaultdict(collections.Counter), collections.Counter()
    py, cl, words = collections.defaultdict(set), {}, set()
    line_re = re.compile(r"^(\S+) (\S+) \[([^\]]*)\] /(.*)/\s*$")
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("#"):
                continue
            m = line_re.match(line)
            if not m:
                continue
            trad, simp, pin, defs = m.groups()
            if len(trad) == len(simp):
                for a, b in zip(trad, simp):
                    if not (is_han(a) and is_han(b)):
                        continue
                    if a != b:
                        changed[a][b] += 1
                    else:
                        kept[a] += 1
            if all(is_han(c) for c in simp):
                words.add(simp)
            syl = pin.lower().split()
            if len(simp) == 1 and len(syl) == 1 and is_han(simp):
                py[simp].add(re.sub(r"[0-9]", "", syl[0]).replace("u:", "v"))
            for d in defs.split("/"):
                if d.startswith("CL:"):
                    for part in d[3:].split(","):
                        c = part.strip().split("[")[0].split("|")[-1]
                        if c and all(is_han(x) for x in c):
                            cl.setdefault(simp, [])
                            if c not in cl[simp]:
                                cl[simp].append(c)
    t2s, back = {}, {}
    for a, m in changed.items():
        b, n = m.most_common(1)[0]
        if n > kept[a]:
            t2s[a] = b
            if n > kept[b] and (b not in back or n > back[b][1]):
                back[b] = (a, n)
    s2t = {b: a for b, (a, _) in back.items()}
    return t2s, s2t, py, cl, words

def read_jieba(path):
    """jieba's dict.txt: word frequency word-class"""
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            p = line.split()
            if len(p) >= 2 and p[1].isdigit():
                out[p[0]] = (int(p[1]), p[2] if len(p) > 2 else "")
    return out

# ---------------------------------------------------------------- cutting text into words

class Seg:
    """words found by the most likely way to cut the sentence (each word's frequency; a character not in a word: a
    word of its own, rarely used)"""
    def __init__(self, vocab_freq):
        self.f = vocab_freq
        total = sum(vocab_freq.values()) or 1
        self.lp = {w: math.log(n / total) for w, n in vocab_freq.items()}
        self.unk = math.log(0.5 / total)

    def cut(self, s):
        n = len(s)
        best = [0.0] + [-1e18] * n
        back = [0] * (n + 1)
        lp = self.lp
        for i in range(n):
            bi = best[i]
            if bi <= -1e17:
                continue
            # (one character always: a word, or an unknown one)
            for L in range(1, min(MAXLEN, n - i) + 1):
                w = s[i:i + L]
                v = lp.get(w)
                if v is None:
                    if L > 1:
                        continue
                    v = self.unk
                sc = bi + v
                if sc > best[i + L]:
                    best[i + L] = sc
                    back[i + L] = i
        out, j = [], n
        while j > 0:
            i = back[j]
            out.append(s[i:j])
            j = i
        out.reverse()
        return out

# ---------------------------------------------------------------- sentences from the sources

SPLIT = re.compile(r"[。！？!?；;\n]+")
TOKEN = re.compile(r"[0-9０-９]+(?:[.,][0-9]+)*|[A-Za-zＡ-Ｚａ-ｚ]+|[㐀-䶿一-鿿豈-﫿\U00020000-\U0002ffff]+|\S")

def han_share(s):
    h = sum(1 for c in s if is_han(c))
    return h, (h / max(1, len(s)))

def wiki_clean(t):
    """wikitext → plain sentences (roughly: templates, tables, references and markup out)"""
    t = re.sub(r"<!--.*?-->", "", t, flags=re.S)
    t = re.sub(r"<ref[^>/]*/>", "", t)
    t = re.sub(r"<ref[^>]*>.*?</ref>", "", t, flags=re.S)
    for _ in range(6):
        t2 = re.sub(r"\{\{[^{}]*\}\}", "", t)
        if t2 == t:
            break
        t = t2
    t = re.sub(r"\{\|.*?\|\}", "", t, flags=re.S)
    # -{zh-hans:A;zh-hant:B}- → A; -{X}- → X
    t = re.sub(r"-\{(?:[^{}]*?:)?([^;{}]*?)(?:;[^{}]*)?\}-", r"\1", t)
    t = re.sub(r"\[\[(?:File|Image|Category|文件|檔案|档案|圖像|图像|分類|分类|Wikipedia|Template)[^\]]*\]\]", "", t, flags=re.I)
    t = re.sub(r"\[\[[^\]|]*\|([^\]]*)\]\]", r"\1", t)
    t = re.sub(r"\[\[([^\]]*)\]\]", r"\1", t)
    t = re.sub(r"\[https?://[^\s\]]+ ?([^\]]*)\]", r"\1", t)
    t = re.sub(r"<[^>]+>", "", t)
    t = t.replace("'''", "").replace("''", "")
    keep = []
    for line in t.split("\n"):
        line = line.strip()
        if not line or line[0] in "=*#:;|!{}[<":
            continue
        keep.append(line)
    return "\n".join(keep)

def wiki_articles(path, limit_chars=None):
    """the text of each article (namespace 0, not a redirect), streamed from the .xml.bz2"""
    import xml.etree.ElementTree as ET
    opener = bz2.open if path.endswith(".bz2") else open
    with opener(path, "rb") as f:
        ns = None
        text, is_main, redirect = None, False, False
        for ev, el in ET.iterparse(f, events=("end",)):
            tag = el.tag.rsplit("}", 1)[-1]
            if tag == "ns":
                is_main = (el.text or "").strip() == "0"
            elif tag == "redirect":
                redirect = True
            elif tag == "text":
                text = el.text or ""
            elif tag == "page":
                if is_main and not redirect and text:
                    yield text
                text, is_main, redirect = None, False, False
                el.clear()

def tatoeba_sentences(path):
    opener = bz2.open if path.endswith(".bz2") else open
    with opener(path, "rt", encoding="utf-8", errors="replace") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) >= 3 and p[1] == "cmn":
                yield p[2]
            elif len(p) == 1:
                yield p[0]

# ---------------------------------------------------------------- counting (in several processes)

G = {}

def init_worker(state):
    G.update(state)
    G["seg"] = Seg(state["freq"])

def sentence_ids(s):
    """a sentence → word ids (with <s> and </s>), in 簡體"""
    t2s, ids, seg = G["t2s"], G["ids"], G["seg"]
    s = "".join(t2s.get(c, c) for c in s)
    out = [ids[BOS]]
    for tok in TOKEN.findall(s):
        c = tok[0]
        if c.isdigit() or "０" <= c <= "９":
            out.append(ids[NUM])
        elif c.isascii() and c.isalpha() or "Ａ" <= c <= "ｚ":
            out.append(ids[LAT])
        elif is_han(c):
            for w in seg.cut(tok):
                i = ids.get(w)
                if i is None:
                    # (a character not known at all: each its own)
                    for ch in w:
                        out.append(ids.get(ch, ids[UNK]))
                else:
                    out.append(i)
        else:
            # (punctuation inside a sentence: the words on either side aren't a pair)
            if out[-1] != ids[BOS]:
                out.append(ids[EOS]); out.append(ids[BOS])
    out.append(ids[EOS])
    return out

def count_chunk(args):
    """one batch of texts: their pairs counted, written sorted into a file of its own; the words' counts returned"""
    texts, weight, kind, tmpdir = args
    pairs = collections.Counter()
    uni = collections.Counter()
    n = 0
    for t in texts:
        if kind == "wiki":
            t = wiki_clean(t)
        for s in SPLIT.split(t):
            s = s.strip()
            h, share = han_share(s)
            if h < 4 or share < 0.6 or len(s) > 300:
                continue
            ids = sentence_ids(s)
            n += 1
            for a, b in zip(ids, ids[1:]):
                pairs[(a << ID_BITS) | b] += weight
            for a in ids:
                uni[a] += weight
    fd, path = tempfile.mkstemp(dir=tmpdir, suffix=".pairs")
    with os.fdopen(fd, "wb") as f:
        buf = bytearray()
        for k in sorted(pairs):
            buf += struct.pack("<QI", k, pairs[k])
            if len(buf) > 1 << 20:
                f.write(buf); buf = bytearray()
        f.write(buf)
    return path, dict(uni), n

def read_pairs(path):
    with open(path, "rb") as f:
        while True:
            b = f.read(12 * 65536)
            if not b:
                return
            for k, c in struct.iter_unpack("<QI", b):
                yield k, c

def batches(it, size):
    b, n = [], 0
    for x in it:
        b.append(x); n += len(x)
        if n >= size:
            yield b
            b, n = [], 0
    if b:
        yield b

# ---------------------------------------------------------------- the whole

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--jieba", required=True)
    ap.add_argument("--cedict", required=True)
    ap.add_argument("--tatoeba")
    ap.add_argument("--wiki")
    ap.add_argument("--text", action="append", default=[], help="a plain text file of sentences (more data)")
    ap.add_argument("--max-sentences", type=int, default=8_000_000)
    ap.add_argument("--min-count", type=int, default=4)
    ap.add_argument("--max-pairs", type=int, default=3_500_000)
    ap.add_argument("--jobs", type=int, default=max(1, min(6, (os.cpu_count() or 2) - 1)))
    a = ap.parse_args()
    t0 = time.time()

    say("讀 CC-CEDICT 和 jieba 的詞表…")
    t2s, s2t, pys, cl, cwords = read_cedict(a.cedict)
    jb = read_jieba(a.jieba)
    freq = {}
    for w, (n, _) in jb.items():
        ws = "".join(t2s.get(c, c) for c in w)
        if all(is_han(c) for c in ws):
            freq[ws] = freq.get(ws, 0) + n
    for w in cwords:
        if w not in freq and len(w) <= MAXLEN:
            freq[w] = 1
    # every character a word of its own too
    for c in set(pys) | set(t2s.values()):
        freq.setdefault(c, 1)
    words = sorted(freq, key=lambda w: -freq[w])
    vocab = [BOS, EOS, NUM, LAT, UNK] + words
    if len(vocab) >= (1 << ID_BITS):
        vocab = vocab[:(1 << ID_BITS) - 1]
    ids = {w: i for i, w in enumerate(vocab)}
    say(f"  {len(vocab):,} 個詞")

    state = {"t2s": t2s, "ids": ids, "freq": freq}
    tmpdir = tempfile.mkdtemp(prefix="zhgram-")
    parts, uni, sentences = [], collections.Counter(), 0

    def run(jobs_iter, label):
        """the batches counted in a.jobs processes, at most two each waiting (the sources are read as they're needed:
        Wikipedia doesn't fit in memory)"""
        nonlocal sentences
        with mp.Pool(a.jobs, initializer=init_worker, initargs=(state,)) as pool:
            waiting = collections.deque()
            def take():
                nonlocal sentences
                path, u, n = waiting.popleft().get()
                parts.append(path); uni.update(u); sentences += n
                say(f"  {label}：{sentences:,} 句（{time.time() - t0:.0f} 秒）")
            for job in jobs_iter:
                if sentences >= a.max_sentences:
                    break
                waiting.append(pool.apply_async(count_chunk, (job,)))
                while len(waiting) >= a.jobs * 2:
                    take()
            while waiting:
                take()

    if a.tatoeba and os.path.exists(a.tatoeba):
        say("數 Tatoeba 的句子（每句算五次：日常的講法）…")
        run(((b, 5, "plain", tmpdir) for b in batches(tatoeba_sentences(a.tatoeba), 400_000)), "Tatoeba")
    for p in a.text:
        say(f"數 {os.path.basename(p)} 的句子…")
        with open(p, encoding="utf-8", errors="replace") as f:
            run(((b, 1, "plain", tmpdir) for b in batches(f, 2_000_000)), os.path.basename(p))
    if a.wiki and os.path.exists(a.wiki) and sentences < a.max_sentences:
        say("數維基百科的句子（要一段時間）…")
        run(((b, 1, "wiki", tmpdir) for b in batches(wiki_articles(a.wiki), 3_000_000)), "維基百科")

    say(f"合起來（{len(parts)} 個部分）…")
    merged = heapq.merge(*(read_pairs(p) for p in parts))
    import array
    keys, cnts = array.array("q"), array.array("I")
    cur, cnt = None, 0
    for k, c in merged:
        if k == cur:
            cnt += c
        else:
            if cur is not None and cnt >= a.min_count:
                keys.append(cur); cnts.append(min(cnt, 0xFFFFFFFF))
            cur, cnt = k, c
    if cur is not None and cnt >= a.min_count:
        keys.append(cur); cnts.append(min(cnt, 0xFFFFFFFF))
    for p in parts:
        os.unlink(p)
    os.rmdir(tmpdir)
    if len(keys) > a.max_pairs:
        # (only the most used: the count the last one kept has, and as many with just that count as still fit)
        cut = sorted(cnts)[-a.max_pairs]
        room = a.max_pairs - sum(1 for c in cnts if c > cut)
        k2, c2 = array.array("q"), array.array("I")
        for k, c in zip(keys, cnts):
            if c > cut or (c == cut and room > 0):
                if c == cut:
                    room -= 1
                k2.append(k); c2.append(c)
        keys, cnts = k2, c2
    kept = zip(keys, cnts)
    npairs = len(keys)
    say(f"  {npairs:,} 個詞對（至少 {a.min_count} 次）")

    # the words used at all, with how often (in the sentences counted; jieba's frequency when not seen)
    say("寫進 " + a.out + " …")
    if os.path.exists(a.out):
        os.unlink(a.out)
    db = sqlite3.connect(a.out)
    db.executescript("""
        PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
        CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
        CREATE TABLE vocab(w TEXT PRIMARY KEY, id INTEGER, n INTEGER, jb INTEGER, pos TEXT) WITHOUT ROWID;
        CREATE TABLE bi(k INTEGER PRIMARY KEY, n INTEGER);
        CREATE TABLE t2s(t TEXT PRIMARY KEY, s TEXT) WITHOUT ROWID;
        CREATE TABLE s2t(s TEXT PRIMARY KEY, t TEXT) WITHOUT ROWID;
        CREATE TABLE py(c TEXT PRIMARY KEY, p TEXT) WITHOUT ROWID;
        CREATE TABLE cl(w TEXT PRIMARY KEY, c TEXT) WITHOUT ROWID;
    """)
    pos = {}
    for w, (n, p) in jb.items():
        ws = "".join(t2s.get(c, c) for c in w)
        if p and ws not in pos:
            pos[ws] = p
    total = sum(uni.values())
    db.executemany("INSERT INTO vocab VALUES(?,?,?,?,?)",
                   ((w, i, uni.get(i, 0), freq.get(w, 0), pos.get(w, "")) for i, w in enumerate(vocab)))
    db.executemany("INSERT INTO bi VALUES(?,?)", kept)
    db.executemany("INSERT INTO t2s VALUES(?,?)", sorted(t2s.items()))
    db.executemany("INSERT INTO s2t VALUES(?,?)", sorted(s2t.items()))
    db.executemany("INSERT INTO py VALUES(?,?)", ((c, " ".join(sorted(p))) for c, p in sorted(pys.items())))
    db.executemany("INSERT INTO cl VALUES(?,?)", ((w, " ".join(c)) for w, c in sorted(cl.items())))
    meta = {"v": str(VERSION), "bits": str(ID_BITS), "sentences": str(sentences), "tokens": str(total),
            "pairs": str(npairs), "min": str(a.min_count),
            "jbtotal": str(sum(freq.values())), "words": str(len(vocab)),
            "sources": "jieba dict.txt (MIT); CC-CEDICT (CC BY-SA 4.0)"
                       + ("; Tatoeba (CC BY 2.0 FR)" if a.tatoeba else "")
                       + ("; 中文維基百科 (CC BY-SA 4.0)" if a.wiki else ""),
            "built": time.strftime("%Y-%m-%d")}
    db.executemany("INSERT INTO meta VALUES(?,?)", meta.items())
    db.commit()
    db.execute("VACUUM")
    db.close()
    say(f"✓ {a.out}：{os.path.getsize(a.out) / 1e6:.0f} MB，{sentences:,} 句，{time.time() - t0:.0f} 秒")

if __name__ == "__main__":
    mp.freeze_support()
    main()
