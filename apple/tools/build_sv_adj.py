#!/usr/bin/env python3
"""華語's Swedish search: the forms of adjectives (noggrant, vitt, vackra) with their word (noggrann, vit, vacker) →
FangfangCards/sv_adj.txt ("form<tab>word"). From Braxen 1.0's word classes (Apache 2.0, licenses/sv-ipa-data.txt); only
words in zh_sv.txt, and no meaning that's a noun or a verb too (lätta).
    python3 build_sv_adj.py braxen-sv.tsv zh_sv.txt sv_adj.txt"""
import collections
import re
import sys

words = set()
for l in open(sys.argv[2], encoding="utf8"):
    if l[0] != "#":
        for a in re.split("[;,]", re.sub(r"\([^)]*\)", " ", l.rstrip("\n").rsplit("\t", 1)[1].lower())):
            words.add(" ".join(a.split()))
tags = collections.defaultdict(set)
for l in open(sys.argv[1], encoding="utf8"):
    c = l.rstrip("\n").split("\t")
    if l[0] != "#" and c[3] == "swe":
        tags[c[0]].add(c[2])
ENDS = [("nt", "nn"), ("nt", "nd"), ("tt", "t"), ("tt", "d"), ("tt", ""), ("t", ""), ("ra", "er"), ("la", "el"), ("na", "en"), ("na", "n"), ("ma", ""), ("a", ""),
        ("rare", "er"), ("lare", "el"), ("nare", "en"), ("are", ""), ("rast", "er"), ("last", "el"), ("nast", "en"), ("ast", "")]
cls = lambda w: {t[:2] for t in tags[w]}
out = {}
for q in sorted(tags):
    c = cls(q)
    if not q.isalpha() or not q.islower() or len(q) < 4 or "JJ" not in c or q in words and c & {"NN", "VB", "PP", "PN", "KN"}:
        continue
    for e, t in ENDS:
        b = q[:len(q) - len(e)] + t
        if q.endswith(e) and len(b) >= 2 and b != q and b in words and any(x.startswith("JJ") and "POS" in x and "UTR" in x for x in tags[b]):
            out[q] = b
            break
with open(sys.argv[3], "w", encoding="utf8") as f:
    f.write("# From Braxen 1.0 (c) 2025 Swedish Agency for Accessible Media, Spr\u00e5kbanken Tal, Apache 2.0. Made by tools/build_sv_adj.py\n")
    for q, b in out.items():
        f.write(q + "\t" + b + "\n")
print(len(out))
