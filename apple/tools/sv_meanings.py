"""瑞典語: the Chinese of a Swedish word, chosen by weighing everything known about each candidate.

Where the candidates come from: English Wiktionary's translation tables, where a Swedish and a Chinese word stand under
the same MEANING of an English one (mummy "mother": mamma, 媽媽), and the Chinese of the word's English meanings in the
same tables, in ECDICT and in CC-CEDICT the other way round. Each candidate gets a number for each thing in FEATURES;
WEIGHTS, learned from 3,153 Swedish words whose Chinese people wrote in the Chinese Wiktionary, make one score of them.
Tested on words it hadn't seen, its first word is one of the people's 58 times of 100 (before: 49 in the app, 33 in the
add-on; a right word they didn't write counts as wrong).
Install/swedish.js does the same: svMeanings (kept the same as here)."""
import collections
import csv
import math
import re

FEATURES = ["wsense", "wsenseN", "wfirst", "en1", "ec1", "ecother", "back1", "nterm", "nsrc", "t1", "tpos", "freq",
            "len1", "len2", "len34", "long", "onlyback", "vb1", "jj1", "share"]
WEIGHTS = {"wsense": -0.2731, "wsenseN": 0.8185, "wfirst": 1.1715, "en1": 0.0007, "ec1": 1.0971, "ecother": 0.5699, "back1": 0.8087,
           "nterm": 0.8528, "nsrc": 0.4087, "t1": 0.1624, "tpos": 1.2704, "freq": 0.5238, "len1": -0.1097, "len2": 0.1732,
           "len34": -0.0868, "long": -0.9355, "onlyback": -1.0568, "vb1": -0.0984, "jj1": -0.9898, "share": 2.7113}
POS = {"n": "nn", "v": "vb", "adj": "jj", "adv": "ab", "prep": "pp", "conj": "kn", "interj": "in", "pron": "pn", "num": "rg",
       "determiner": "pn", "prop": "pm", "article": "pn", "cardinal num": "rg", "ordinal num": "ro", "particle": "ab"}
EC = {"n": "nn", "v": "vb", "vt": "vb", "vi": "vb", "a": "jj", "adj": "jj", "ad": "ab", "adv": "ab", "prep": "pp", "conj": "kn",
      "pron": "pn", "int": "in", "num": "rg", "art": "pn"}
ANY = ("", "pn", "rg", "ps", "hp", "article", "abbrev")
HAN = re.compile(r"^[\u3400-\u9fff]+$")
PAREN = re.compile(r"[（(\[][^）)\]]*[）)\]]+")
TW = dict(zip("爲裏着麪衆羣啓牀綫鈎喫", "為裡著麵眾群啟床線鉤吃"))


def tidy(x):
    """a candidate without its notes, and without its 的 (高興的: 高興)"""
    x = PAREN.sub("", x).strip(" 。，、.…")
    x = "".join(TW.get(c, c) for c in x)
    return x[:-1] if len(x) > 2 and x[-1] in "的地" else x


def pieces(x):
    return [y for y in (tidy(z) for z in re.split(r"[、，,；;/。]", PAREN.sub("", x))) if y]


def english(e):
    """a word's English meanings one by one, each once"""
    out = []
    for t in [e["n"]] if e.get("n") else [d[0] for d in e.get("d", [])]:
        while True:             # (notes in notes: the inner ones first)
            u = re.sub(r"\([^()]*\)|\[[^\[\]]*\]", "", t)
            if u == t:
                break
            t = u
        for x in re.split(r"[,;]\s*", t):
            x = re.sub(r"^(to|a|an|the|be) ", "", x.strip().lower())
            if x and x not in out:
                out.append(x)
    return out


def table(path):
    with open(path, encoding="utf-8") as f:
        for l in f:
            if l.startswith("#") or " :: " not in l:
                continue
            a, b = l.rstrip("\n").split(" :: ", 1)
            m = re.match(r"^(.*?) \{([^}]*)\}\s*(.*)$", a)
            if m:
                p = m.group(2).split(",")[0].strip()
                yield m.group(1).lower(), POS.get(p, p), re.sub(r" SEE:.*", "", m.group(3)).strip(), b


class Meanings:
    def __init__(self, sv_table, zh_table, ecdict, cedict_rows, freq, trad, wanted):
        self.freq = freq
        plain = trad
        trad = self.trad = lambda x: "".join(TW.get(c, c) for c in plain(x))
        self.sense = {}     # Swedish word → [English word, class, meaning]
        self.zh = {}        # the same → its Chinese
        self.order = {}     # English word, class → its meanings, in order
        self.en = {}        # English word, class → Chinese → (which meaning, which place)
        for w, p, g, b in table(sv_table) if sv_table else []:
            for t in re.split(r",(?![^(\[]*[)\]])", b):
                t = re.sub(r"\{[^}]*\}|\([^)]*\)|\[[^\]]*\]|/[^/]*/", "", t).strip().lower()
                if t:
                    l = self.sense.setdefault(t, [])
                    if (w, p, g) not in l:
                        l.append((w, p, g))
        for w, p, g, b in table(zh_table) if zh_table else []:
            out = []
            for t in re.split(r"[,;]", re.sub(r"/[^/]*/|\[[^\]]*\]|\([^)]*\)|\{[^}]*\}", "", b)):
                t = t.strip().replace(" ", "")
                if HAN.match(t) and len(t) <= 6:
                    t = trad(t)
                    if t not in out:
                        out.append(t)
            if out:
                self.zh[(w, p, g)] = out
                o = self.order.setdefault((w, p), [])
                o.append(g)
                d = self.en.setdefault((w, p), {})
                for i, t in enumerate(out):
                    d.setdefault(t, (len(o) - 1, i))
        self.ec = {}
        if ecdict:
            csv.field_size_limit(10 ** 7)
            with open(ecdict, encoding="utf-8", newline="") as f:
                for r in csv.reader(f):
                    w = r[0].lower() if r else ""
                    if w not in wanted or len(r) < 4 or not r[3]:
                        continue
                    d = {}
                    # ("[經] 保管箱", a trade's word: only when there's no other)
                    ls = r[3].replace("\\n", "\n").split("\n")
                    for l in [x for x in ls if not x.startswith("[")] or [re.sub(r"^\[[^\]]*\]\s*", "", x) for x in ls]:
                        m = re.match(r"\s*([a-z]+)\.\s*(.*)", l)
                        c = EC.get(m.group(1), "*") if m else "*"
                        for x in pieces(m.group(2) if m else l):
                            if HAN.match(x) and len(x) <= 6:
                                x = trad(x)
                                if x not in d.setdefault(c, []):
                                    d[c].append(x)
                    # (admiral, not Admiral the name)
                    if any(d.values()) and (r[0] == w or w not in self.ec):
                        self.ec[w] = d
        self.back = {}
        for t, en in cedict_rows:
            if freq.get(t, 0) < 50:
                continue
            for i, g in enumerate(en.split("/")):
                for j, x in enumerate(re.split(r";\s*", re.sub(r"\([^)]*\)", "", g))):
                    x = x.strip().lower()
                    v = x.startswith("to ")
                    x = re.sub(r"^(to|a|an|the) ", "", x)
                    if x in wanted and not re.match(r"surname|variant|see ", x):
                        self.back.setdefault((x, v), []).append((t, i + j))

    def candidates(self, h, cls, terms):
        T = set(terms)
        F, src, by = {}, {}, {}

        def add(x, f, v, s, t=None, top=False):
            x = tidy(x)
            if not HAN.match(x) or len(x) > 6:
                return
            d = F.setdefault(x, dict.fromkeys(FEATURES, 0.0))
            d[f] = max(d[f], v) if top else d[f] + v
            src.setdefault(x, set()).add(s)
            by.setdefault(x, set())
            if t is not None:
                by[x].add(t)

        for key in self.sense.get(h.lower(), []):
            z = self.zh.get(key)
            p = key[1]
            if not z or not (p == cls or (cls in ANY and p not in ("nn", "vb")) or (cls == "pm" and p == "nn")):
                continue
            w = 1.0 if key[0] in T else 0.35
            rk = self.order[(key[0], p)].index(key[2])
            for i, x in enumerate(z):
                add(x, "wsense", w / (1 + 0.3 * i), "w", key[0] if key[0] in T else None)
                add(x, "wsenseN", 1, "w")
                add(x, "wfirst", w / (1 + rk + i), "w", None, True)
        for i, t in enumerate(terms[:6]):
            dec = 1 / (1 + i)
            z = self.en.get((t, cls)) or (self.en.get((t, "nn")) if cls in ("", "pm") else None) or {}
            for x, (r, j) in z.items():
                add(x, "en1", dec / (1 + r + 0.3 * j), "e", t)
            d = self.ec.get(t, {})
            own = d.get(cls)
            for j, x in enumerate((own or d.get("*") or [])[:12]):
                add(x, "ec1" if own else "ecother", dec / (1 + j), "c", t)
            if not own:
                for l in d.values():
                    for j, x in enumerate(l[:4]):
                        add(x, "ecother", 0.5 * dec / (1 + j), "c", t)
            for x, j in self.back.get((t, cls == "vb"), []):
                add(x, "back1", dec / (1 + j), "b", t)
        xs = list(F)
        tot = max(1, len(terms[:6]))
        n_all = sum(len(src[x]) for x in xs)
        for x in xs:
            f, n = F[x], len(x)
            f["nterm"] = len(by[x]) / tot
            f["nsrc"] = len(src[x])
            f["t1"] = 1.0 if terms and terms[0] in by[x] else 0.0
            f["tpos"] = min([i for i, t in enumerate(terms) if t in by[x]] or [6]) / 6
            f["freq"] = math.log10(self.freq.get(x, 0) + (self.freq.get(x + "的", 0) if cls == "jj" else 0) + 1)
            f["len1"], f["len2"], f["len34"], f["long"] = float(n == 1), float(n == 2), float(n in (3, 4)), float(n > 4)
            f["onlyback"] = float(src[x] == {"b"})
            f["vb1"], f["jj1"] = float(cls == "vb" and n == 1), float(cls == "jj" and n == 1)
            c = set(x)
            f["share"] = sum(len(src[y]) for y in xs if y != x and c & set(y)) / max(1, n_all - len(src[x]))
        return F

    def best(self, h, cls, terms, most=3):
        """its Chinese, the likeliest first: only the ones about as likely as the first"""
        F = self.candidates(h, cls, terms)
        s = sorted(((sum(WEIGHTS[k] * v for k, v in f.items()), i, x) for i, (x, f) in enumerate(F.items())), key=lambda a: (-a[0], a[1]))
        out = []
        for v, _, x in s:
            if v < s[0][0] - 1.6 or len(out) >= most:
                break
            out.append(x)
        return out
