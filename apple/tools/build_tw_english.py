#!/usr/bin/env python3
# 台語: English for the 教育部 dictionary's words, into a file of its own (FangfangCards/tw_en.json). The dictionary's own
# data (dict.json) isn't changed: the app only adds the English to a word's page and an English section to the search.
#   python3 build_tw_english.py dict.json OUT [kaikki.org-dictionary-Chinese.jsonl|- [cedict_ts.u8 [zh.json [essay.txt]]]]
#   (without the Wiktionary file: this project's copy in fangfang-data/common, else kaikki.org: wikt_lines.py)
#
# Each meaning's English is the one translated from its 華語 definition for this project (tw_hand.tsv), else made from the
# definition with CC-CEDICT (CC BY-SA): tw_gloss.py. So the English says what the dictionary says, one for each of its
# meanings, and "s" says where each one is from (h: tw_hand.tsv, c: CC-CEDICT, w: Wiktionary; a word not there: all c). Wiktionary (kaikki.org, CC BY-SA) only helps choose among
# CC-CEDICT's words, and is shown for the words whose definitions gave nothing.
#
# A Wiktionary page counts for a word only when it has the same 漢字 and gives a Hokkien reading (Tâi-lô) that is
# the dictionary's reading without the tones: 行 kiânn and 行 hâng don't get each other's English. The meanings
# Wiktionary marks as Hokkien come first; meanings marked as another variety's (Cantonese, Mandarin…) are left out.
import hashlib, io, json, os, re, sys, unicodedata, urllib.request
sys.path.insert(0, __import__('os').path.dirname(__import__('os').path.abspath(__file__)))
import wikt_lines

DICT, OUT = sys.argv[1], sys.argv[2]
KAIKKI = sys.argv[3] if len(sys.argv) > 3 and sys.argv[3] != "-" else None
def opt(n): return sys.argv[n] if len(sys.argv) > n and os.path.isfile(sys.argv[n]) else None
CEDICT, ZH, ESSAY = opt(4), opt(5), opt(6)
URL = "https://kaikki.org/dictionary/Chinese/kaikki.org-dictionary-Chinese.jsonl"

d = json.load(open(DICT, encoding="utf-8"))
tl = d["tl"]                 # syllable code → [Tâi-lô, Tâi-lô with a number]


def bare(s):
    """'tsia̍h-pn̄g' / 'tsiah8 png7' → 'tsiahpng' (no tones, no hyphens, no spaces)"""
    s = unicodedata.normalize("NFD", s.lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    s = s.replace("ⁿ", "nn").replace("o͘", "oo")
    return re.sub(r"[^a-z]", "", s)


def code_bare(codes):
    out = []
    for c in codes.split(" "):
        t = tl.get(c)
        if not t: return None
        out.append(bare(t[1] if len(t) > 1 else t[0]))
    return "".join(out)


# the dictionary's words: 漢字 → [(key, readings without tones)]
words = {}
for han, codes in d["words"]:
    k = han + "\t" + codes
    b = code_bare(codes)
    if b is None: continue
    rs = {b}
    for a in d.get("alt", {}).get(k, []):
        ab = code_bare(a[0]) if a and a[0] else None
        if ab: rs.add(ab)
    words.setdefault(han, []).append((k, rs))
print(f"台語 words: {sum(len(v) for v in words.values())}", file=sys.stderr)

OTHER = {"Cantonese", "Mandarin", "Beijing", "Hakka", "Wu", "Shanghainese", "Teochew", "Min-Dong", "Eastern-Min",
         "Gan", "Xiang", "Jin", "Sichuanese", "Taishanese", "Puxian-Min", "Northern-Min", "Dungan", "Hainanese",
         "Leizhou-Min", "Guangzhou-Cantonese", "Hong-Kong-Cantonese", "Taiwanese-Mandarin", "Singapore-Mandarin",
         "Mainland-China", "Malaysian-Mandarin", "Jianghuai-Mandarin", "Southwestern-Mandarin", "Northeastern-Mandarin"}
HOKKIEN = {"Hokkien", "Taiwanese-Hokkien", "Xiamen", "Quanzhou", "Zhangzhou", "Philippine-Hokkien", "Singapore-Hokkien",
           "Penang-Hokkien", "Min-Nan", "Southern-Min"}


# meanings that say nothing about the 台語 word: surnames, places, transcription, other forms
JUNK = re.compile(r"^(alternative form of|variant of|obsolete form of|synonym of|a surname|used in (transcription|place names|personal names)|"
                  r"only used in|short for|abbreviation of|\(historical\)|.*\(an? (town|county|district|village|township|city|prefecture|subdistrict)\b)",
                  re.I)


def clean(g):
    g = re.sub(r"\s*\(Classifier:[^)]*\)", "", g)
    g = re.sub(r"\s+", " ", g).strip()
    return g


def lines():
    # (the file given, else this project's copy in fangfang-data, else kaikki.org: wikt_lines.py)
    return wikt_lines.lines(KAIKKI)


english = {}                  # key → (Hokkien glosses, other glosses)
pages = 0


def wiktionary():
    global pages
    for line in lines():
        if '"zh"' not in line[:400] and '"lang_code": "zh"' not in line: continue
        try: w = json.loads(line)
        except ValueError: continue
        if w.get("lang_code") != "zh": continue
        han = w.get("word", "")
        cands = words.get(han)
        if not cands: continue
        # the page's Hokkien readings (Tâi-lô), without tones
        reads = set()
        for s in w.get("sounds", []):
            t = set(s.get("tags") or []) | set(s.get("raw_tags") or [])
            if not (t & {"Hokkien", "Min-Nan"}) or "Teochew" in t or "Leizhou" in t: continue
            if not (t & {"Tai-lo", "Tâi-lô"}): continue
            for p in re.split(r"[/,;]", s.get("zh_pron") or ""):
                b = bare(p)
                if b: reads.add(b)
        if not reads: continue
        hok, gen = [], []
        for s in w.get("senses", []):
            t = set(s.get("tags") or []) | set(s.get("raw_tags") or [])
            if s.get("form_of") or s.get("alt_of"): continue
            gl = [clean(g) for g in s.get("glosses") or [] if g]
            # (and the xiangqi pieces: 馬 "knight, horse: 🩪 (sometimes only on the black side)")
            gl = [g for g in gl if g and not JUNK.search(g) and not re.search("[\U0001FA60-\U0001FA6F]|on the (red|black) side", g)]
            if not gl: continue
            g = gl[-1] if len(gl) > 1 else gl[0]
            if t & HOKKIEN: hok.append(g)
            elif t & OTHER: continue
            else: gen.append(g)
        if not hok and not gen: continue
        hit = False
        for k, rs in cands:
            if rs & reads:
                h0, g0 = english.setdefault(k, ([], []))
                for g in hok:
                    if g not in h0: h0.append(g)
                for g in gen:
                    if g not in g0: g0.append(g)
                hit = True
        if hit: pages += 1


try: wiktionary()
except Exception as e:
    # (without it: CC-CEDICT's all the same)
    if not CEDICT: raise
    print(f"維基詞典 ✗ {e}", file=sys.stderr)

out = {}
nh = 0
for k, (h, g) in english.items():
    gs = (h + [x for x in g if x not in h])[:6]
    if not gs: continue
    if h: nh += 1
    # (a leading "*" marks a word with meanings Wiktionary says are Hokkien's own: they come first in the search)
    out[k] = ("*" if h else "") + "; ".join(x.replace(";", ",") for x in gs)

# the ones translated for this project: fingerprint → English (the file has none of the dictionary's words in it; a
# meaning whose definition has changed since isn't found, and is left to CC-CEDICT)
hand = {}
HAND = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tw_hand.tsv")
if os.path.isfile(HAND):
    for line in open(HAND, encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) == 2 and not line.startswith("#"): hand[p[0]] = p[1]


def fingerprint(key, n, definition):
    t = re.sub(r"\s+", "", re.sub(r"^\d+\. *", "", definition))
    return hashlib.sha1(f"{key}\t{n}\t{t}".encode()).hexdigest()[:12]


sources = {}                  # key → a letter for each of its meanings: h, c, w (left out when all are c)
numbers = {}                  # key → which meaning each one is of, where not every meaning has one ([]: Wiktionary's, of none)
if CEDICT:
    from tw_gloss import Gloss, content
    freq = {}
    if ESSAY:
        for line in open(ESSAY, encoding="utf-8"):
            p = line.rstrip("\n").split("\t")
            if len(p) > 1 and p[1].isdigit(): freq[p[0]] = int(p[1])
    zh = []
    if ZH:
        z = json.load(open(ZH, encoding="utf-8"))
        zh = [(e["h"], x[0]) for e in z["e"] if e.get("q") != 1 for x in e.get("d", [])]
        del z
    G = Gloss(CEDICT, zh, freq)
    wikt, out = out, {}
    gl = {k: [x.lstrip("~") for x in v.split("|") if x.lstrip("~")] for k, v in d.get("gl", [])}
    made = 0; count = {}
    for k, i in d["defs"]["m"].items():
        senses = [x for x in d["defs"]["t"][i].split("\n") if x.strip()]
        r = G.word(k.split("\t")[0], senses, (d["pos"].get(k) or "").split("|"), gl.get(k, []),
                   frozenset(content(wikt.get(k, ""))), d["typ"].get(k) == 1)
        gs = []
        for n, s in enumerate(senses):
            h = hand.get(fingerprint(k, n + 1, s))
            if h: gs.append((n + 1, h, "h"))
            elif n < len(r) and r[n][0]: gs.append((n + 1, r[n][0].replace(";", ","), "c"))
        if gs:
            out[k] = "; ".join(g for _, g, _ in gs); made += 1
            src = "".join(x for _, _, x in gs)
            for x in src: count[x] = count.get(x, 0) + 1
            if "h" in src: sources[k] = src
            if [n for n, _, _ in gs] != list(range(1, len(senses) + 1)): numbers[k] = [n for n, _, _ in gs]
    for k, v in wikt.items():
        if k not in out:
            out[k] = v; sources[k] = "w" * len(v.split("; "))
            # (Wiktionary's: not one for each of the dictionary's meanings)
            if k in d["defs"]["m"]: numbers[k] = []
    print(f"English from the 華語 definitions: {made} words (meanings: {count}); from Wiktionary: {len(out) - made}", file=sys.stderr)
else:
    for k, v in out.items(): sources[k] = "w" * len(v.split("; "))
with open(OUT, "w", encoding="utf-8") as f:
    json.dump({"v": 5, "e": out, "n": numbers, "s": sources}, f, ensure_ascii=False, separators=(",", ":"))
print(f"English for {len(out)} 台語 words", file=sys.stderr)

# FANGFANG_TWEN_FP=FILE: the same English for the Firefox add-on (tools/tw_en_addon.tsv), which makes its dictionary in the
# browser: a fingerprint and the English, none of the dictionary's words; Wiktionary's by the word's own (meaning 0).
# install-worker.js finds their places (twEnglish).
if os.environ.get("FANGFANG_TWEN_FP"):
    rows, src = {}, {}
    for k, v in out.items():
        items = v.split("; ")
        senses = [x for x in d["defs"]["t"][d["defs"]["m"][k]].split("\n") if x.strip()] if k in d["defs"]["m"] else []
        if "w" in sources.get(k, ""): x = fingerprint(k, 0, ""); rows[x] = v; src[x] = "w"
        else:
            for i, (n, g) in enumerate(zip(numbers.get(k) or range(1, len(senses) + 1), items)):
                x = fingerprint(k, n, senses[n - 1]); rows[x] = g; src[x] = sources[k][i] if k in sources else "c"
    with open(os.environ["FANGFANG_TWEN_FP"], "w", encoding="utf-8") as f:
        f.write("# 台語 words' English for the Firefox add-on, Android and the computer, made by build_tw_english.py (FANGFANG_TWEN_FP): a fingerprint and the\n"
                "# English. Translated for 方方詞卡 by Claude (AI), or from CC-CEDICT and Wiktionary (both CC BY-SA 4.0).\n")
        # (where they're from, for the app: h, c, w, each part under its "#=" line; also Android's and the computer's
        # copy, android/app/src/main/assets/install/tw_en.tsv)
        for l in "hcw":
            f.write(f"#={l}\n")
            for x in sorted(x for x in rows if src[x] == l): f.write(f"{x}\t{rows[x]}\n")
