#!/usr/bin/env python3
"""瑞典語's IPA → FangfangCards/sv_ipa.txt ("word<tab>IPA", or "word<tab>IPA<tab>class" where the classes of a word are
said differently: jag, dom; class "-": a form's entry), for the words of sv.json.
From Braxen 1.0 (Swedish Agency for Accessible Media, Språkbanken Tal; Apache 2.0) and, for the words it doesn't have, the
NST pronunciation lexicon for Swedish (Språkbanken, Nasjonalbiblioteket; CC0).
    python3 build_sv_ipa.py braxen-sv.tsv swe030224NST.pron-ws.utf8 sv.json sv_ipa.txt
ˈ is accent 1 (ˈandən: and), ² accent 2 (²andən: ande), ˌ the second stress of a compound."""
import collections
import json
import re
import sys

BRAXEN = dict(zip("p b t rt d rd k g f v s rs h x c m n rn ng r l rl j w sh zh z dh th rh rx tc dj xx".split(),
                  "p b t ʈ d ɖ k ɡ f v s ʂ h ɧ ɕ m n ɳ ŋ r l ɭ j w ʃ ʒ z ð θ r r tʃ dʒ x".split()))
BRAXEN["r0"] = ""
VOWEL = dict(zip("i: i ih y: y e: e eh ex ä: ä ae: ae ö: ö oe: oe u: u oh o: o uu: uu uuh uw: uw a: a aa: au eu ei ai oi ou eex iex uex an en on un".split(),
                 "iː ɪ ɪ yː ʏ eː ɛ e ə ɛː ɛ æː æ øː ø œː œ uː ʊ o oː ɔ ʉː ɵ ʉ uː ʊ ɑː a aː aʊ ɛʊ eɪ aɪ ɔɪ əʊ eə ɪə ʊə ã ɛ̃ ɔ̃ œ̃".split()))
NST_C = {"rt": "ʈ", "rd": "ɖ", "rn": "ɳ", "rs": "ʂ", "rl": "ɭ", "N": "ŋ", "C": "ɕ", "x": "ɧ", "S": "ʃ", "g": "ɡ"}
NST_V = {"i:": "iː", "I": "ɪ", "u0": "ɵ", "}:": "ʉː", "a": "a", "A:": "ɑː", "a:": "aː", "u:": "uː", "U": "ʊ", "E:": "ɛː", "{:": "æː",
         "E": "ɛ", "{": "æ", "au": "aʊ", "y:": "yː", "Y": "ʏ", "e:": "eː", "e": "ɛ", "2:": "øː", "9:": "œː", "2": "ø", "9": "œ",
         "o:": "oː", "O": "ɔ", "@": "ə", "eu": "ɛʊ"}


def write(syls, compound):
    """[(stress, text, long)] → the word; the second stress only where it's heard as one (a compound's, a long vowel's)"""
    if len(syls) == 1 and syls[0][0] == "²":
        syls = [("ˈ",) + syls[0][1:]]
    out, past = "", False
    for st, t, lng, edge in syls:
        past = past or edge
        out += (st if st != "ˌ" or past or lng else "") + t
    return out


def braxen(p):
    words = []
    for w in p.split("|"):
        syls, st, t, lng, edge, nxt = [], "", "", False, False, False
        for s in w.split() + ["."]:
            if s in (".", "-", "~"):
                if t:
                    syls.append((st, t, lng, edge))
                    st, t, lng, edge = "", "", False, False
                if s == "-":
                    edge = True
                continue
            if s[0] in "'\",":
                st, s = {"'": "ˈ", '"': "²", ",": "ˌ"}[s[0]], s[1:]
            if s in VOWEL:
                t += VOWEL[s]
                lng = lng or s.endswith(":")
            elif s in BRAXEN:
                t += BRAXEN[s]
            else:
                return None
        words.append(write(syls, False))
    return " ".join(words)


def nst(p):
    syls, main = [], False
    for part in p.split(" . "):
        st, t, lng, edge = "", "", False, False
        ss = part.split()
        for i, s in enumerate(ss):
            if s in ('"', '""', "%"):
                st = {'"': "ˈ", '""': "²", "%": "ˌ"}[s]
                main = main or st != "ˌ"
            elif s in NST_V:
                v = NST_V[s]
                lng = lng or s.endswith(":")
                last = i == len(ss) - 1
                if not st:
                    if s == "e":
                        v = "ə" if main else "e" if last else "ɛ"
                    elif s == "u0" and last:
                        v = "ʉ"
                    elif s == "O" and last and not main:
                        v = "o"
                t += v
            elif s in NST_C:
                t += NST_C[s]
            elif re.fullmatch(r"[pbtdkfvshmnrljw]", s):
                t += s
            else:
                return None
        syls.append((st, t, lng, st == "ˌ"))
    return write(syls, False)


CLASS = {"nn": ["NN"], "vb": ["VB"], "jj": ["JJ", "PC", "PF"], "ab": ["AB", "HA", "PL"], "pn": ["PN", "DT", "HP"], "pp": ["PP", "PL"], "kn": ["KN", "SN"],
         "sn": ["SN", "KN"], "in": ["IN"], "rg": ["RG"], "ro": ["RO"], "pm": ["PM"], "hp": ["HP", "HA", "HD"], "ie": ["IE"], "ps": ["PS", "HS"], "article": ["DT"]}


def best(rows, cls):
    """the readings of a word of this class, in its base form; [] when it can't be told"""
    a = [r for r in rows if r[0][:2] in CLASS.get(cls, [])]
    if not a:
        # (a form with an entry of its own, kan, bort: not the rare noun written the same way)
        a = [r for r in rows if r[0][:2] not in ("PM", "NN")] or [r for r in rows if r[0][:2] != "PM"] or rows
        if len({r[2] for r in a}) > 1:
            return []
    good = {"nn": r"(?=.*\bIND\b)(?=.*\bSIN\b)", "vb": r"INF(?!.*SFO)", "jj": r"POS|SIN"}.get(cls)
    if good:
        b = [r for r in a if re.search(good, r[0])] or [r for r in a if "IND" in r[0]] or a
        a = b
    # (not of a compound's first part only, nor a genitive)
    a = [r for r in a if not re.search(r"\bSMS\b|\bGEN\b", r[0])] or a
    return list(dict.fromkeys(r[2] for r in a))


def main():
    bx, ns = collections.defaultdict(list), collections.defaultdict(list)
    for l in open(sys.argv[1], encoding="utf8"):
        c = l.rstrip("\n").split("\t")
        if l[0] != "#" and c[3] == "swe":
            p = braxen(c[1])
            if p:
                bx[c[0]].append((c[2], c[3], p))
    for l in open(sys.argv[2], encoding="utf8"):
        c = l.rstrip("\n").split("\t")
        p = nst(c[7])
        if p:
            ns[c[0]].append((c[1] + " " + c[2].replace("|", " "), "swe", p))
    bare = lambda s: re.sub("[ˌɛeəɪʉɵoɔæœø]", "", s)
    out, n, two, none, lack = {}, 0, [], [], {}
    words = json.load(open(sys.argv[3], encoding="utf8"))["e"]
    for e in words:
        h, cls = e["h"], e["k"].split("\t瑞")[1].rstrip("＊")
        if cls == "abbrev" or (h.isupper() and len(h) > 1):
            continue
        rs = []
        for d in (bx, ns):
            rs = best(d.get(h) or d.get(h.lower()) or [], cls)
            if rs:
                break
        if len(rs) > 1:
            # (which of them the other lexicon has too)
            o = {bare(x) for x in best(ns.get(h) or [], cls)}
            rs = [x for x in rs if bare(x) in o] or rs
            if len(rs) > 1:
                two.append((h, cls, rs))
        if rs:
            n += 1
            out.setdefault(h, {})[cls] = " · ".join(rs[:2])
        else:
            none.append(e)
            lack.setdefault(h, set()).add(cls)
    with open(sys.argv[4], "w", encoding="utf8") as f:
        f.write("# Braxen 1.0 (c) 2025 Swedish Agency for Accessible Media, Spr\u00e5kbanken Tal, Apache 2.0; NST, CC0. Made by tools/build_sv_ipa.py\n")
        for h, c in out.items():
            # (a form's entry without its own: as the word's; another class without: none shown)
            if len(set(c.values())) == 1 and not lack.get(h, set()) - {""}:
                f.write(h + "\t" + next(iter(c.values())) + "\n")
            else:
                for k, v in c.items():
                    f.write(h + "\t" + v + "\t" + (k or "-") + "\n")
    print(len(words), "words,", n, "with IPA;", len(two), "with more than one:", two[::max(1, len(two) // 40)])
    print("common without:", [(e["h"], e["k"][-2:]) for e in none if e.get("x")][:150])


if __name__ == "__main__":
    main()
