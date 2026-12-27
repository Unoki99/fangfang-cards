# 台語 words' English, from their 華語 definitions: each meaning's 華語 words (關掉; 阻止、不許可) looked up in CC-CEDICT, and
# of what CC-CEDICT gives for them, what fits the meaning best (its word class, and what its other words say too).
# A meaning with no such word in it (用手掌打人的臉): the 華語 word whose own definition says the same (摑), or the word
# itself when 華語 has it with that meaning.
import collections, math, re

HAN = r"\u3400-\u9fff\U00020000-\U0003ffff"
JUNK = re.compile(r"^(see$|see |CL:|variant of|old variant|surname |see |see also|also written|also pr\.|abbr\. |Taiwan pr|used in |same as |erroneous|Japanese variant|"
                  r"erhua variant|Japanese:|Kangxi radical|radical in|\(?archaic\)?$|old name|bound form$|equivalent of|pr\. |phonetic |transliteration|unit of .*radical)", re.I)
STOP = set("a an the to of or in on at for with by from as be is are one one's sb sth and not it that this etc esp very more used having being who which into up out off".split())
LEAD = re.compile(r"^(泛指|專指|特指|多指|也指|指的是|是指|意指|意思是|引申為|引申指|引申|比喻為|比喻|形容|用來|用以|借指|亦指|或指|表示|稱呼|稱|指|罵人|即|就是|叫做|心中感到|心裡感到|感到|感覺|一種|用於|計算)")
# sentences that only say what kind of thing it is: the next one tells more
KIND = set("魚類 稱謂 顏色名 客氣語 病名 植物名 植物 動物 動物名 昆蟲 昆蟲類 鳥類 蔬菜類 蔬果類 花卉 花木 草本植物 木本植物 果類 水果類 哺乳類動物 哺乳動物 爬蟲類動物 甲殼類動物 "
           "貝類 食品名 地名 人名 器物名 樂器名 助詞 語氣詞 感嘆詞 擬聲詞 罵人語 粗俗語 戲曲名 節日名 海產 軟體動物 菜名 五穀類 蟲類 疾病名 成語 俗語 蔬菜 水果 樹木 罵人的話 食品 樂器 語尾助詞 中藥 地名 神明".split())
NEG = re.compile(r"^(?:沒有|沒|無)(?=.)|^(?:不能|不可|不會|不要|不|未曾|未)(?=.)")
END = re.compile(r"(起來|下來|出來|下去|出去|過來|過去|完畢|別人|他人|一下|掉|除|住|到|上|下|完|成|出|開|好|來|去|人)$")
TAIL = re.compile(r"(類?的總稱|類?的通稱|的簡稱|的代稱|的俗稱|的泛稱|的別稱|的尊稱|的總名|類|的樣子|的意思|之意|的動作|的行為|的東西|等等|等)$")
FIX = [("煞車", "剎車"), ("台", "臺"), ("裏", "裡"), ("佔", "占"), ("著", "着"), ("汙", "污"), ("祕", "秘"), ("臺", "台")]


def stem(w):
    w = w.lower()
    for e in ("ing", "ed", "es", "s", "ly"):
        if w.endswith(e) and len(w) - len(e) >= 3:
            w = w[:-len(e)]
            if len(w) > 3 and w[-1] == w[-2] and e in ("ing", "ed"): w = w[:-1]
            break
    return w[:-1] if len(w) > 4 and w.endswith("e") else w


def content(g):
    return {stem(w) for w in re.findall(r"[a-z]+", re.sub(r"\([^)]*\)", "", g.lower())) if w not in STOP}


class Gloss:
    def __init__(self, cedict, zh_entries=(), freq=None, evidence=None):
        self.ce = collections.defaultdict(list)
        self.freq = freq or {}
        self.readings = collections.Counter()
        for line in open(cedict, encoding="utf-8"):
            if line.startswith("#"): continue
            m = re.match(r"^(\S+) \S+ \[([^\]]*)\] /(.*)/\s*$", line)
            if not m or m[2][:1].isupper() and len(m[1]) == 1: continue
            self.readings[m[1]] += 1
            for i, g in enumerate(m[3].split("/")):
                fig = 0
                for j, x in enumerate(g.split(";")):
                    # (what it only means in a figure of speech: after the rest)
                    if re.search(r"\(?\b(?:fig|figuratively)\b", x): fig = 3
                    if re.match(r"\s*\(of ", x): fig = max(fig, 2)
                    x = self.clean(x)
                    if x and len(x) <= 80: self.ce[m[1]].append((x, i + j * 0.3 + fig))
        self.evidence = evidence or {}          # key -> set of words (only to choose by, never shown)
        # the 華語 words by what their definitions say
        self.defs, self.inv, self.of = [], collections.defaultdict(list), collections.defaultdict(set)
        for h, text in zh_entries:
            if h not in self.ce: continue
            for t in self.short(text):
                gs = self.grams(t)
                self.of[h] |= gs
                if 3 <= len(gs) <= 40:
                    i = len(self.defs); self.defs.append((h, gs))
                    for g in gs: self.inv[g].append(i)
        n = max(1, len(self.defs))
        self.idf = {g: math.log(n / len(v)) for g, v in self.inv.items()}

    @staticmethod
    def clean(x):
        x = re.sub(r"\s*\((?:loanword|idiom|dialect|Tw|Taiwan|coll\.|old|archaic|literary|bound form|slang|polite|honorific|fig\.|lit\.|onom\.|math\.|PRC|figuratively|literally|classical|formal|TCM|idiom, from[^)]*)[^()]*\)", "", x)
        x = re.sub(r"^\((?:[^()]*)\)\s+(?=\S)", "", x) if re.match(r"^\((?:bound form|of |old|archaic|literary|coll|dialect|Tw|slang|idiom|fig|lit|classifier)", x) else x
        x = re.sub(r"^\((?:medicine|computing|music|biology|botany|zoology|sports|chess|law|physics|chemistry|geology|math|linguistics)[^)]*\)\s*", "", x)
        x = re.sub(r"\b(?:lit|fig)\. ", "", x)
        x = re.sub(r"\S*\|?\S*\[[a-zA-Z0-9: ]+\]", "", x)
        x = re.sub(r"\s+", " ", x).strip(" ,;")
        if not x or JUNK.match(x) or "in the negative" in x or re.search(f"[{HAN}]", x): return ""
        return x

    @staticmethod
    def short(text):
        """the sentences of a definition that say what the word is"""
        t = re.sub(r"〔[^〕]*〕|（[^）]*）|\([^)]*\)", "", text)
        return [s for s in re.split(r"[。；]", t)[:2] if s]

    @staticmethod
    def grams(s):
        s = LEAD.sub("", re.sub(f"[^{HAN}]", "", s))
        s = re.sub("[的之了地得著着]", "", s)
        return {s[i:i + 2] for i in range(len(s) - 1)} or ({s} if s else set())

    def look(self, w):
        if w in self.ce: return w
        for a, b in FIX:
            if a in w and w.replace(a, b) in self.ce: return w.replace(a, b)
        return None

    def phrase(self, p):
        """a 華語 phrase of a definition as a CC-CEDICT word, or None"""
        p = re.sub(f"[^{HAN}]", "", re.sub(r"[（(].*?[）)]", "", p))
        tries = [p]
        q = LEAD.sub("", p); tries.append(q)
        for x in (p, q):
            y = TAIL.sub("", x); tries.append(y)
            if y.endswith("的") or y.endswith("地") and len(y) > 2: tries.append(y[:-1])
            if y.endswith("之人") or y.endswith("的人"): pass
        for x in tries:
            if x:
                w = self.look(x)
                if w and self.ce[w]: return w
        return None

    def compose(self, p, pos):
        """突然的災難 → sudden disaster: two words CC-CEDICT has, put together"""
        p = LEAD.sub("", re.sub(f"[^{HAN}]", "", p))
        n = NEG.match(p)
        if n:
            w = self.phrase(p[n.end():])
            if not w: return None
            none = n[0] in ("沒有", "沒", "無")
            if self.readings[w] > 1 or len(w) < 2 and not none: return None
            g = self.pick([w], "名詞" if none else pos if pos in ("動詞", "形容詞") else "", frozenset(), 1)
            if g and len(re.sub("^to ", "", g[0]).split()) > 2: return None
            if not g or len(g[0]) > 24 or "(" in g[0]: return None
            if n[0] in ("沒有", "沒", "無"): return "without " + g[0] if not g[0].startswith("to ") else "not " + g[0]
            return "not " + g[0]
        m = re.match(r"^(.{1,4})的(.{1,4})$", p) or re.match(r"^([大小新舊空老好壞白黑紅長短厚薄硬軟熱冷])()(.{1,3})$", p)
        if not m: return None
        if len(m.groups()) == 3:
            m = (p, m[1], m[3])
        a, b = self.phrase(m[1]), self.phrase(m[2])
        if not a or not b or self.readings[a] > 1 or self.readings[b] > 1: return None
        A = [g for g, _ in self.ce[a] if re.match(r"^[a-z-]+$", g) and not g.startswith("to ")]
        B = [g for g, _ in self.ce[b] if re.match(r"^(?:the |a )?[a-z-]+(?: [a-z-]+)?$", g) and not g.startswith("to ")]
        return f"{A[0]} {re.sub('^(the|a) ', '', B[0])}" if A and B else None

    def alike(self, a, b):
        """two words with a gloss in common, or of the same kind (both only verbs, both only adjectives)"""
        A, B = [g for g, _ in self.ce[a]], [g for g, _ in self.ce[b]]
        ca = set().union(*map(content, A)) if A else set(); cb = set().union(*map(content, B)) if B else set()
        return bool(ca & cb) or A and B and all(g.startswith("to ") for g in A + B)

    def pick(self, words, pos, ev, most=3):
        """the glosses of a meaning's words that fit it best: [text]"""
        verb = pos in ("動詞", "助動詞", "離合詞"); noun = pos in ("名詞", "時間詞", "方位詞", "量詞")
        rows, seen_by = [], collections.defaultdict(set)
        for i, w in enumerate(words):
            for g, _ in self.ce[w]:
                for c in content(g): seen_by[c].add(i)
        for i, w in enumerate(words):
            for g, at in self.ce[w]:
                cs = content(g)
                s = -0.32 * min(at, 6) - 0.25 * i
                isv = g.startswith("to ")
                if verb: s += 1.2 if isv else -1.0
                elif pos in ("形容詞", "副詞"): s += -1.2 if isv else 0.3
                elif noun: s += -1.6 if isv else 0.4
                s += 1.3 * min(1, sum(1 for c in cs if len(seen_by[c]) > 1) / max(1, len(cs)))
                s += 0.8 * min(1, len(cs & ev) / max(1, len(cs)))
                if len(g) > 40: s -= 0.8
                if re.search(r"\(", g): s -= 0.3
                if re.match(r"^[A-Z]", g) : s -= 0.4
                if g.startswith("classifier"): s += 3 if pos == "量詞" else -3
                rows.append((s, i, g, cs))
        rows.sort(key=lambda r: (-r[0], r[1]))
        out, used, per = [], [], collections.Counter()
        for s, i, g, cs in rows:
            if len(out) >= most or out and s < rows[0][0] - 1.5: break
            if per[i] >= 2 or per[i] and s < rows[0][0] - 0.9 or any(cs and (cs <= u or u <= cs) for u in used) or g in out: continue
            out.append(g); used.append(cs); per[i] += 1
        return out

    def like(self, text):
        """the 華語 word whose definition says the same as this one: (word, how close 0…1)"""
        best = (None, 0.0)
        for s in self.short(text)[:1]:
            a = self.grams(s)
            if len(a) < 4: continue
            ia = sum(self.idf.get(g, 12) ** 2 for g in a)
            hit = collections.Counter()
            for g in a:
                v = self.inv.get(g, ())
                if len(v) < 6000:
                    for i in v: hit[i] += self.idf[g] ** 2
            for i, x in hit.most_common(30):
                ib = sum(self.idf[g] ** 2 for g in self.defs[i][1])
                c = x / math.sqrt(ia * ib)
                c += 0.002 * min(10, math.log1p(self.freq.get(self.defs[i][0], 0)))
                if c > best[1]: best = (self.defs[i][0], c)
        return best

    def itself(self, han, text):
        """how much 華語's definition of the same 漢字 says what this one does"""
        w = self.look(han)
        if not w: return None, 0
        a = set().union(*[self.grams(s) for s in self.short(text)] or [set()])
        b = self.of.get(w) or self.of.get(han) or set()
        both = a & b
        return w, sum(self.idf.get(g, 5) for g in both)

    def sense(self, han, text, pos, extra=(), ev=frozenset(), only=False, same=False, num=0):
        """a meaning's English: (text, where it's from) or ("", "")"""
        t = re.sub(r"^\d+\. ", "", text)
        t = re.sub(r"看「.*", "", t)
        t = re.sub(r"附錄[－-].*|（?附錄.*|借自日語.*|源自日語.*", "", t)
        t = re.sub(r"「([^」]*)」", r"\1", t)
        ss = [x for x in re.split(r"[。；]", t) if x.strip()]
        while len(ss) > 1 and (re.match(r"^.{1,5}類(動物|植物)?$", ss[0].strip()) or ss[0].strip() in KIND or re.sub(r"^一種|的一種$|[^\\w].*$", "", ss[0]) in KIND): ss = ss[1:]
        if not ss: return ("a surname", "surname") if "百家姓" in text else ("", "")
        first = ss[0]; t = "。".join(ss)
        first = re.sub(r"^.{0,8}?(?:俗稱|又稱|又名|也叫|也稱|又叫|即是|即|指)(?=[^，。]{1,5}$)", "", first) or first
        # the 華語 words that say it
        ws = []
        for p in re.split(r"[、，,/]|或是|或者|或(?=.{2})", first):
            w = self.phrase(p)
            if w and re.match("^[一二三四五六七八九十百兩]+$", w) and w != first.strip(): continue
            if w and w not in ws: ws.append(w)
            elif not w:
                # (保護守衛, 痛快舒暢: two words that say the same)
                q = TAIL.sub("", LEAD.sub("", re.sub(f"[^{HAN}]", "", p)))
                a, b = self.look(q[:2]), self.look(q[2:])
                if len(q) == 4 and a and b and self.alike(a, b): ws += [x for x in (a, b) if x not in ws]
        parts = len(re.split(r"[、，]", first))
        # (only the odd word of a long sentence: it doesn't say what the word means)
        whole = len(re.sub(f"[^{HAN}]", "", first)) or 1
        if ws and not (sum(map(len, ws)) >= whole * 0.45 or self.phrase(re.split(r"[、，,]", first)[0]) and parts <= 3): ws = []
        if ws:
            g = self.pick(ws[:4], pos, ev)
            if g: return ", ".join(g), "words"
        w0, sim = self.itself(han, t)
        if w0 and re.search(r"行政區|地名|站名|鄉鎮|捷運|火車站", text): 
            g = self.pick([w0], "", ev, 1)
            if g: return g[0], "place"
        near = w0 and ev and any(len(content(g) & ev) >= max(1, len(content(g)) * 0.5) for g, _ in self.ce[w0] if content(g))
        if w0 and (same and num == 0 or sim >= 9 or len(han) > 1 and (sim >= 4 or near and num == 0) or near and sim > 0):
            g = self.pick([w0], pos, ev, 1 if len(han) == 1 and not only else 2)
            if g: return ", ".join(g), "itself"
        w, c = self.like(t)
        if w and c >= 0.66:
            g = self.pick([w], pos, ev, 2)
            if g: return ", ".join(g), "like:" + w
        if only:
            xs = [x for x in (self.phrase(e) for e in extra if e not in KIND and not e.endswith("類")) if x]
            if xs:
                g = self.pick(xs[:3], pos, ev)
                if g: return ", ".join(g), "extra"
        ps = [LEAD.sub("", re.sub(f"[^{HAN}]", "", p)) for p in re.split(r"[、，]", first)]
        for p in ps[:2]:
            g = self.compose(p, pos)
            if g: return g, "compose"
        # (存下錢來, 刮除: the word without what's after it)
        for p in ps[:2]:
            if 3 <= len(p) <= 5 or len(p) == 2 and pos == "動詞":
                w = self.phrase(END.sub("", p))
                if w and (len(w) > 1 or pos == "動詞"):
                    g = self.pick([w], pos, ev, 1)
                    if g: return g[0], "end"
        # (what it's a figure of speech for)
        for s in ss[1:3]:
            if LEAD.match(s.strip()):
                ws = [w for w in (self.phrase(p) for p in re.split(r"[、，]", s)) if w and len(w) > 1]
                if ws:
                    g = self.pick(ws[:3], pos, ev, 2)
                    if g: return ", ".join(g), "figure"
        if pos == "量詞" and re.search("單位|量詞", first): return "a classifier", "classifier"
        if "百家姓" in text: return "a surname", "surname"
        return "", ""

    def word(self, han, senses, poses, extra=(), ev=frozenset(), same=False):
        """a 台語 word's meanings in English, one for each of the dictionary's ("" where there's none)"""
        out, was = [], set()
        for n, s in enumerate(senses):
            g, how = self.sense(han, s, poses[n] if n < len(poses) else "", extra, ev, only=len(senses) == 1, same=same, num=n)
            # (the word itself has many meanings: what one of them got isn't given to the next one too)
            if how.startswith("itself") or how.startswith("extra"):
                if g in was: g, how = "", ""
            was.add(g)
            out.append((g, how))
        return out
