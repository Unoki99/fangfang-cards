#!/usr/bin/env python3
"""The accents in UniDic (NINJAL; BSD): every dictionary form with an aType → "orth<tab>reading in hiragana<tab>pos<tab>aType",
read from unidic-lite's sys.dic (pip download --no-deps unidic-lite).
    python3 unidic_accents.py sys.dic out.tsv"""
import csv
import struct
import sys

b = open(sys.argv[1], "rb").read()
h = struct.unpack("<10I", b[:40])
dsize, tsize, fsize = h[6], h[7], h[8]
feats = b[40 + 32 + dsize + tsize:][:fsize].split(b"\0")
hira = lambda s: "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in s)
out = {}
for f in feats:
    try:
        r = next(csv.reader([f.decode("utf8")]))
    except (StopIteration, UnicodeDecodeError):
        continue
    if len(r) < 26:
        continue
    pos, form, orth, kana, acc = r[0] + "-" + r[1], r[5], r[10], r[18], r[23]
    if acc in ("*", "") or not (form == "*" or form.startswith("終止形-一般")):
        continue
    out.setdefault((orth, hira(kana)), {}).setdefault(pos, acc)
with open(sys.argv[2], "w", encoding="utf8") as o:
    for (w, k), ps in out.items():
        for p, a in ps.items():
            o.write(f"{w}\t{k}\t{p}\t{a}\n")
print(len(out))
