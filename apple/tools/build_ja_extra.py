#!/usr/bin/env python3
"""日語's extras for the words of ja.json:
  ja_pitch.txt    "key<tab>accent": the mora after which the pitch falls (0: it doesn't), from UniDic (NINJAL, BSD;
                  unidic_accents.py's table)
  ja_meanings.txt "key<tab>中文<tab>svenska": written for the app from JMdict's English (CC BY-SA 4.0)
    python3 build_ja_extra.py ja.json accents.tsv meanings.tsv… outdir"""
import collections
import json
import os
import sys

E = json.load(open(sys.argv[1], encoding="utf8"))["e"]
hira = lambda s: "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in s)
A = collections.defaultdict(dict)
for l in open(sys.argv[2], encoding="utf8"):
    w, k, p, a = l.rstrip("\n").split("\t")
    A[(w, k)][p] = a
ORDER = {"動詞": ["動詞"], "い形容詞": ["形容詞"], "な形容詞": ["形状詞", "名詞-普通", "名詞"], "副詞": ["副詞", "名詞-普通"],
         "代名詞": ["代名詞"], "連體詞": ["連体詞"], "連接詞": ["接続詞"], "感嘆詞": ["感動詞"], "接尾詞": ["接尾辞", "名詞"],
         "數詞": ["名詞-数詞"], "助動詞": ["助動詞"], "助詞": ["助詞"], "名詞": ["名詞-普通", "名詞-固有", "名詞"]}


def pick(e):
    k = hira(e["s"].replace(" ", ""))
    morae = sum(c not in "ゃゅょぁぃぅぇぉゎ" for c in k)
    want = []
    for w in e.get("w", []):
        for n, v in ORDER.items():
            if w.endswith(n) and not (n == "動詞" and w in ("助動詞", "する名詞")) or (n == "名詞" and w == "する名詞"):
                want += v
    for h in [e["h"]] + e.get("m", []):
        ps = A.get((h, k))
        if not ps:
            continue
        hit = next((a for v in want for p, a in ps.items() if p.startswith(v)), None)
        if hit is None and len(set(ps.values())) == 1 and not all(p.startswith("記号") for p in ps):
            hit = next(iter(ps.values()))
        if hit is None:
            continue
        n = int(hit.split(",")[0])
        if n <= morae:
            return n
    return None


keys = {e["k"] for e in E}
out = sys.argv[-1]
n = c = 0
with open(os.path.join(out, "ja_pitch.txt"), "w", encoding="utf8") as f:
    f.write("# From UniDic 2.1.2, (c) The UniDic Consortium 2011-2017, BSD (licenses/ja-pitch-data.txt). Made by tools/build_ja_extra.py\n")
    for e in E:
        a = pick(e)
        if a is not None:
            n += 1
            c += bool(e.get("x"))
            f.write(f"{e['k']}\t{a}\n")
with open(os.path.join(out, "ja_meanings.txt"), "w", encoding="utf8") as f:
    f.write("# Written from JMdict's English (EDRDG, CC BY-SA 4.0), shared the same way (licenses/ja-meanings-data.txt)\n")
    m = 0
    for p in sys.argv[3:-1]:
        for l in open(p, encoding="utf8"):
            k, r, zh, sv = (lambda x: (x[0], x[1], x[2], x[3]))(l.rstrip("\n").split("\t"))
            assert k + "\t" + r in keys, l
            f.write(f"{k}\t{r}\t{zh}\t{sv}\n")
            m += 1
print(len(E), "words,", n, "with an accent,", c, "of the", sum(bool(e.get("x")) for e in E), "common ones;", m, "meanings")
