#!/usr/bin/env python3
"""The 華語 and 瑞典語 dictionaries fill each other: fjäska means 巴結, so 巴結 gets fjäska, and the other way round.
Made from the meanings written for the app, both ways (zh_sv.txt, sv_zh.txt, SV_OWN in Install/swedish.js), and the list of
Swedish words with how common they are (sv.json, as the app makes it; only the order comes from it).
    python3 build_fill.py FangfangCards sv.json
Writes zh_sv_more.txt (漢字<tab>注音<tab>word, word) and sv_zh_more.txt (word<tab>瑞nn<tab>詞、詞): only what the word doesn't
have already, the closest and most common first."""
import collections, json, os, re, sys

DIR, SVJSON = sys.argv[1], sys.argv[2]
MAX_SV, MAX_ZH = 12, 10


def table(name):
    out = {}
    with open(os.path.join(DIR, name), encoding="utf-8") as f:
        for l in f:
            if l[0] != "#" and "\t" in l:
                k, v = l.rstrip("\n").rsplit("\t", 1)
                out[k] = v
    return out


sv = table("sv_zh.txt")
js = open(os.path.join(DIR, "Install", "swedish.js"), encoding="utf-8").read()
own = re.search(r"const SV_OWN = `(.*?)`", js, re.S).group(1).strip().split("\n")
entries = json.load(open(SVJSON, encoding="utf-8"))["e"]
keys = {e["k"] for e in entries}
for l in own:
    i = l.index(" ", l.index(":"))
    k = l[:i].replace(":", "\t瑞")
    if k in keys and k not in sv:
        sv[k] = l[i + 1:].strip()
zh = table("zh_sv.txt")
common = {e["k"]: e.get("y") or 30 for e in entries}
classes = collections.defaultdict(set)
synonyms = {}
for k in keys:
    w, c = k.split("\t")
    classes[w.lower()].add(c[1:])
for e in entries:
    synonyms[e["h"].lower()] = {x.lower() for x in e.get("j") or []}
place = {k: i for i, k in enumerate(zh)}
VERB = {"vb"}


def kinds(alt):
    """the word classes a Swedish meaning can be (none: not known)"""
    a = alt.lower()
    if a in classes:
        return classes[a]
    t = a.split()
    if len(t) < 2:
        return set()
    if "vb" in classes.get(t[0], ()) and re.search("[aåoyöe]$|s$", t[0]):
        return VERB
    return classes.get(t[-1], set())


def alts(text):
    """(word, its notes, the meaning's place) of "a, b; (litt.) c" """
    out = []
    for m, mean in enumerate(re.split(r";(?![^()]*\))", text)):
        lead = re.match(r"\s*\(([^)]*)\)", mean)
        for a in re.split(r",(?![^()]*\))", mean):
            notes = re.findall(r"\(([^)]*)\)", a)
            if lead and lead.group(1) not in notes:
                notes.append(lead.group(1))
            w = " ".join(re.sub(r"\([^)]*\)", " ", a).split())
            if w:
                out.append((w, notes, m))
    return out


def zparts(text):
    for i, p in enumerate(re.split("、(?![^（]*）)", text)):
        notes = re.findall("（([^）]*)）", p)
        yield i, re.sub("（[^）]*）", "", p).strip(), notes


meant = {k: [(z, n) for _, z, n in zparts(v)] for k, v in sv.items()}
zalts = {k: alts(v) for k, v in zh.items()}
byhan = collections.defaultdict(list)
for k in zh:
    byhan[k.split("\t")[0]].append(k)
zclass = {k: set().union(*[kinds(w) for w, _, _ in a]) if a else set() for k, a in zalts.items()}
meantby = collections.defaultdict(set)   # 詞 → the Swedish words that mean it
for k, l in meant.items():
    for z, _ in l:
        meantby[z].add(k.split("\t")[0].lower())

own_forms = {e["k"] for e in entries if e.get("m")}
tagged = {e["k"] for e in entries if re.search(r":e$", e.get("s") or "")}
bases = collections.defaultdict(set)     # a form → the words it's of
for e in entries:
    for x in e.get("m") or []:
        if x.lower() != e["h"].lower():
            bases[x.lower()].add(e["h"].lower())
means = collections.defaultdict(set)
for k, l in meant.items():
    means[k.split("\t")[0].lower()] |= {z for z, _ in l} | {z[:-1] for z, _ in l if z.endswith("的")}
ENDS = ("er", "ar", "or", "n", "en", "et", "erna", "arna", "orna", "na", "r", "t", "s", "are", "a")


def isform(k, z):
    """a form with an entry of its own (slantarna, utger, allvarligt): its word is given instead (but 非常: väldigt)"""
    w, c = k.split("\t")[0].lower(), k.split("\t")[1][1:]
    if k in own_forms or c in ("pp", "kn", "ab", "pn", "article"):
        return False
    b = bases[w] | {w[:-len(x)] for x in ENDS if w.endswith(x) and len(w) - len(x) > 2} | {w[:-len(x)] + "a" for x in ("or", "er", "orna") if w.endswith(x)}
    if any(z in means.get(x, ()) for x in b if x != w):
        return True
    return not w.endswith("t") and (bool(bases[w]) or k in tagged)


# ── 華語 ← 瑞典語 ──
NOTE = {"口語": "vard.", "粗": "vulg.", "俚": "slang", "舊": "åld.", "舊式": "åld.", "古": "åld.", "文學": "litt.", "書面": "litt.",
        "貶": "neds.", "方言": "dial.", "兒語": "barnspr."}
give = collections.defaultdict(list)
for k, v in sv.items():
    if re.search(r"\d|, ", k):
        continue
    w, c = k.split("\t")[0], k.split("\t")[1][1:]
    for i, z, notes in zparts(v):
        if isform(k, z):
            continue
        if any(n not in NOTE for n in notes) or not z:
            continue
        forms = [z]
        if c == "jj" and z.endswith("的") and len(z) > 2:
            forms.append(z[:-1])
        for f in forms:
            ks = byhan.get(f, [])
            if len(ks) > 1:
                # (read in more than one way: the reading whose Swedish says it's the same word)
                near = (meantby[z] | synonyms.get(w.lower(), set())) - {w.lower()}
                n = {h: len({a.lower() for a, _, _ in zalts[h]} & near) for h in ks}
                best = max(ks, key=lambda h: (n[h], -place[h]))
                ks = [best] if n[best] else []
            for h in ks:
                have = {a.lower() for a, _, _ in zalts[h]}
                if w.lower() in have or re.search(r"(?<!\w)" + re.escape(w.lower()) + r"(?!\w)", zh[h].lower()):
                    continue
                zc = zclass[h]
                if zc and c and c not in zc and c not in ("nm", "pm"):
                    continue
                if f != z and "jj" not in zc:
                    continue
                n = " ".join(NOTE[x] for x in notes)
                give[h].append((i * 3 + common.get(k, 30) + (6 if n else 0), (w + " (" + n + ")") if n else w))
more = {}
for h, l in give.items():
    out, seen = [], set()
    for _, t in sorted(l):
        b = t.split(" (")[0].lower()
        if b not in seen:
            seen.add(b)
            out.append(t)
    more[h] = out[:MAX_SV]

# ── 瑞典語 ← 華語 ──
byword = collections.defaultdict(list)
for k in sv:
    byword[k.split("\t")[0].lower()].append(k)
RARE = re.compile(r"litt|åld|förr|dial|klass|gram|i ord|namn|radikal|variant|Hongkong|kanton|historisk|ljud|härad|ödmj|artig|opera|buddh|i |t\.ex")
back = collections.defaultdict(list)
for h, l in zalts.items():
    han = h.split("\t")[0]
    p = place[h]
    # (a person: 曾樸 isn't more Chinese for författare)
    if re.search(r"\d", zh[h]):
        continue
    if p > 45000 or (len(han) == 1 and p > 7000) or not re.fullmatch("[\u3400-\u9fff\U00020000-\U0003ffff]+", han):
        continue
    for w, notes, m in l:
        ks = byword.get(w.lower())
        if not ks or any(RARE.search(n) for n in notes) or notes:
            continue
        near = set().union(*[kinds(a) for a, _, mm in l if mm == m and a != w]) if len(l) > 1 else set()
        if len(han) == 1 and m > 0 or (w, han) in {("barn", "過家家")}:
            continue
        for k in ks:
            c = k.split("\t")[1][1:]
            mine = "".join(z for z, _ in meant[k])
            if any(z == han or z == han + "的" for z, _ in meant[k]):
                continue
            share = bool(set(han) & set(mine) - set("的了地得不是一"))
            if len(ks) > 1 and not share and not (near and c in near and not all(x.split("\t")[1][1:] in near for x in ks)):
                continue
            if near and c not in near and not share:
                continue
            back[k].append((m * 4000 + p - (3000 if share else 0), han))
fill = {}
for k, l in back.items():
    out = []
    for _, t in sorted(l):
        if t not in out and t.replace("臺", "台") not in [x.replace("臺", "台") for x in out]:
            out.append(t)
    fill[k] = out[:MAX_ZH]

HEAD = ("# Made by tools/build_fill.py from zh_sv.txt (a translation of CC-CEDICT, CC BY-SA 4.0) and sv_zh.txt (from Folkets lexikon, KTH,\n"
        "# CC BY-SA 2.5), both written for this app; shared under CC BY-SA 4.0\n")
with open(os.path.join(DIR, "zh_sv_more.txt"), "w", encoding="utf-8") as f:
    f.write(HEAD + "".join(k + "\t" + ", ".join(more[k]) + "\n" for k in zh if k in more))
with open(os.path.join(DIR, "sv_zh_more.txt"), "w", encoding="utf-8") as f:
    f.write(HEAD + "".join(k + "\t" + "、".join(fill[k]) + "\n" for k in sv if k in fill))
print("華語", len(more), "words,", sum(map(len, more.values())), "Swedish; 瑞典語", len(fill), "words,", sum(map(len, fill.values())), "Chinese")
