// 瑞典語: Folkets lexikon (Swedish–English, KTH, CC BY-SA 2.5) → sv.json, with each word's morphemes (詞素) worked
// out here, how common the words are (FrequencyWords, OpenSubtitles 2018, CC BY-SA 4.0) and, when it can be had, the
// Chinese meanings from the Chinese Wiktionary (as extracted by kaikki.org, CC BY-SA). Downloaded and made on the
// device, like the other dictionaries.
//   buildSwedish({folkets: folkets_sv_en_public.xml, folkets2: (the same, from a copy on GitHub) | null,
//                 freq: sv_50k.txt | null, zhwikt: kaikki.org-dictionary-瑞典語.jsonl | null,
//                 zhwikten: kaikki.org-dictionary-英语.jsonl (the Chinese Wiktionary's English words) | null,
//                 ecdict: ecdict.csv | null, cedict, essay, out: sv.json})
//
// sv.json has the same shape as zh.json ("lang": "sv"), so 瑞典語 uses the same pages:
//   head: {v, lang: "sv", nc: how many are study cards (the common words, first), c: [], tags: {}}
//   one entry a line: {k: "läsa\t瑞vb", h: "läsa", s: the morphemes ("läs:r a:e"), d: [[meaning (English),
//     [[example, its English]…]]…], n: every meaning ("; "), w: word class (中文), m: the inflected forms
//     (läste, läst, läs, läsa, läser), j: synonyms, jp: the Chinese meanings, x = y: group of 500 (common words)}
//
// The morphemes: "text:kind[:word]", kind r 詞根 (root), p 前綴 (prefix), s 後綴 (suffix), l 連接音 (the linking
// s / e / u / o of a compound), e 詞尾 (endings: the verb's -a, -t, -ad, -er…); word: the dictionary word a root is
// (arbet → arbete). Every way of taking a word apart is weighed (svMorphemes); a word left in one piece is one piece
// (sv.json v 5 on: the app doesn't work it out again).
"use strict";

const SV_CLASS = {
    nn: "名詞", vb: "動詞", jj: "形容詞", ab: "副詞", pn: "代名詞", pp: "介詞", kn: "連詞", sn: "從屬連詞",
    in: "感嘆詞", rg: "數詞", ro: "序數詞", pm: "專有名詞", abbrev: "縮寫", prefix: "前綴", suffix: "後綴",
    hp: "疑問詞", ie: "不定式標記", ps: "物主代名詞", article: "冠詞",
};

function svXmlAttr(tag) {
    const o = {};
    for (const m of tag.matchAll(/(\w+)="([^"]*)"/g)) o[m[1]] = svText(m[2]);
    return o;
}
// (Folkets lexikon escapes some things twice: &amp;quot;)
function svText(s) { return decodeEntities(decodeEntities(s)).trim(); }

/// the <word>s of Folkets lexikon: [{value (with |), cls, comment, tr: [English], ex: [[sv, en]], inf: [forms],
/// syn: [words], def: English of the definition}]
function svWords(xml) {
    const out = [];
    let p = 0;
    for (;;) {
        const a = xml.indexOf("<word ", p);
        if (a < 0) break;
        const ae = xml.indexOf(">", a);
        const b = xml.indexOf("</word>", ae);
        if (ae < 0 || b < 0) break;
        const at = svXmlAttr(xml.slice(a, ae));
        let body = xml.slice(ae + 1, b);
        p = b + 7;
        const ex = [];
        // examples and idioms: the Swedish and its English
        for (const m of body.matchAll(/<(example|idiom)\s+([^>]*?)(\/?)>([\s\S]*?)(?:<\/\1>|$)/g)) {
            if (m[3] === "/") { const v = svXmlAttr(m[2]).value; if (v) ex.push([v, ""]); continue; }
            const v = svXmlAttr(m[2]).value;
            const t = /<translation\s+([^>]*?)\/?>/.exec(m[4]);
            if (v) ex.push([v, t ? (svXmlAttr(t[1]).value || "") : ""]);
        }
        let def = "";
        const dm = /<definition\s+[^>]*?>\s*<translation\s+([^>]*?)\/?>/.exec(body);
        if (dm) def = svXmlAttr(dm[1]).value || "";
        // (what's inside the other elements isn't the word's own translation)
        body = body.replace(/<(example|idiom|definition|explanation|compound|derivation|related|variant)\b[^>]*?\/>/g, "")
                   .replace(/<(example|idiom|definition|explanation|compound|derivation|related|variant)\b[\s\S]*?<\/\1>/g, "");
        const tr = [];
        for (const m of body.matchAll(/<translation\s+([^>]*?)\/?>/g)) { const v = svXmlAttr(m[1]).value; if (v) tr.push(v); }
        const inf = [];
        for (const m of body.matchAll(/<inflection\s+([^>]*?)\/?>/g)) { const v = svXmlAttr(m[1]).value; if (v) inf.push(v); }
        const syn = [];
        for (const m of body.matchAll(/<synonym\s+([^>]*?)\/?>/g)) { const v = svXmlAttr(m[1]).value; if (v) syn.push(v); }
        if (!at.value) continue;
        out.push({ value: at.value, cls: at.class || "", comment: at.comment || "", tr, ex, inf, syn, def });
    }
    return out;
}

/// the morphemes of every word: [[text, kind, word]…] (null: one piece)
///
/// Each word is worked out the same way: every way of taking it apart is tried (a compound of two words with or
/// without a linking letter, a prefix and a word, a word and a suffix, a word and an ending, a form of another word),
/// each part again the same way, and each way gets points for what speaks for it: parts that are words of the
/// dictionary of the right kind (-het on an adjective, -ning on a verb), long enough and common, a meaning that goes
/// with the parts' (the English: lycklig "happy" ~ lycka "happiness", but trevlig "nice" isn't treva "grope"), the
/// marks Folkets lexikon puts in compounds, and a whole word that isn't far more common than its parts (helvete
/// isn't hel + vete). The way with the most points wins if it beats the word kept whole: manifest isn't mani + fest,
/// betala isn't be + tala, but sjuk|hus, lyck|lig, be|folk|a are.
function svMorphemes(words) {
    const VOWEL = /[aeiouyåäöéü]/;
    const STOP = new Set(("a an the to of in on for with be as at by or and one sth sb someone something somebody " +
        "is are was it its from into up out not no that this which who very also etc e g eg i ie used use make get " +
        "have has do does done become way kind type thing things his her their your my our them him").split(" "));
    // words that aren't parts of compounds (the small words), though the dictionary has them
    const SMALL = new Set(("en ett den det de dem dess som och att man sig sin sitt sina han hon hen vi ni jag du mig dig " +
        "oss er era min mitt mina din ditt dina hans hennes vår vårt våra deras på i av om till för med mot från ut upp in " +
        "ner ned åt vid hos än så nu då där här när var vad vem vilken vilket vilka ja nej inte icke ej ju väl nog ty men " +
        "eller samt utan kan ska skall vill må är var vara bli blir blev har hade ha ta tog get gav ge tills sedan medan vare " +
        "dess ens fast").split(" "));
    // two-letter words that make compounds (te|fat, el|ljus, halv|ö)
    const TWO = new Set("te el is ek ko tå kö by ö å år ål öl ox bo sy bi ås ur ug rå ny".split(" "));
    function stem(t) {
        for (const suf of ["nesses", "ness", "ments", "ment", "ations", "ation", "tions", "tion", "sions", "sion", "ings",
            "ing", "ities", "ity", "ally", "ly", "fully", "ful", "less", "able", "ible", "ers", "er", "est", "ed",
            "ies", "es", "s", "ive", "ous", "ical", "ic", "ish", "al", "y", "e"]) {
            if (t.length - suf.length >= 3 && t.endsWith(suf)) return t.slice(0, -suf.length);
        }
        return t;
    }
    function enStems(text) {
        const out = new Set();
        for (const t of text.toLowerCase().split(/[^a-z]+/)) if (t.length >= 3 && !STOP.has(t)) out.add(stem(t));
        return out;
    }
    // ---- the dictionary: classes, meanings (English stems), how common, forms, Folkets' compound marks
    const lex = new Map();      // plain → {cls: Set, en: Set, enText, rank}
    const forms = new Map();    // form → [lemma…]
    const marks = new Map();    // plain → [part…]
    for (const w of words) {
        const plain = w.value.replace(/\|/g, "").toLowerCase();
        if (w.cls === "prefix" || w.cls === "suffix" || /[\s\-.,]/.test(plain)) continue;
        let o = lex.get(plain);
        if (!o) { o = { cls: new Set(), en: new Set(), enText: "", rank: 0 }; lex.set(plain, o); }
        o.cls.add(w.cls);
        const text = w.tr.join("; ") + " " + w.def;
        o.enText += " " + text.toLowerCase();
        for (const x of enStems(text)) o.en.add(x);
        for (const f of w.inf) {
            const fl = f.toLowerCase();
            if (fl === plain || /[\s\-.,]/.test(fl)) continue;
            if (!forms.has(fl)) forms.set(fl, []);
            if (forms.get(fl).indexOf(plain) < 0) forms.get(fl).push(plain);
        }
        if (w.value.indexOf("|") > 0 && !marks.has(plain)) marks.set(plain, w.value.toLowerCase().split("|").filter(x => x));
    }
    const freq = svMorphemes.freq || new Map();
    for (const [w, o] of lex) o.rank = freq.get(w) || 0;
    // (a word is as common as its most common form)
    for (const [f, ls] of forms) {
        const r = freq.get(f);
        if (r) for (const l of ls) { const o = lex.get(l); if (o && (!o.rank || r < o.rank)) o.rank = r; }
    }
    const known = x => x.length >= 2 && lex.has(x);
    const has = (x, c) => { const o = lex.get(x); return !!o && o.cls.has(c); };
    const isVerb = x => has(x, "vb");
    const isAdj = x => has(x, "jj") || has(x, "ro");
    const isNoun = x => has(x, "nn") || has(x, "pm");
    // a word that can be part of a compound: a noun, verb, adjective, adverb, number (not the small words)
    function part(x) {
        const o = lex.get(x);
        if (o && TWO.has(x)) return true;
        if (!o || SMALL.has(x) && !(x.length >= 4 && (o.cls.has("nn") || o.cls.has("jj")))) return false;
        for (const c of o.cls) if (["nn", "vb", "jj", "ab", "pm", "ro", ""].indexOf(c) >= 0) return true;
        return (o.cls.has("rg") || o.cls.has("pp") || o.cls.has("pn")) && x.length >= 4;
    }
    // how common: 1 (top 2000) … 0 (not in the list); and its log rank for comparing words
    function common(x) {
        const o = lex.get(x), r = o && o.rank;
        if (!r) return 0;
        return r <= 2000 ? 1 : r <= 10000 ? 0.7 : r <= 30000 ? 0.45 : 0.25;
    }
    const lr = x => { const o = lex.get(x), r = o && o.rank; return Math.log10(r || 100000); };
    // how many words of the dictionary a word is the first / last part of (hus: many; alt: few): words often used in
    // compounds are likely parts of this one too
    const asFirst = new Map(), asLast = new Map(), sLink = new Map(), noLink = new Map();
    // (counted from the compounds Folkets lexikon marks, arbetslös|het, and from the ones whose meaning has their
    // last part's: girlfriend ← friend; not from any word that happens to start with a word, kon|kurs)
    const count = (m, k) => m.set(k, (m.get(k) || 0) + 1);
    const lemmaOf = L => [L, L.endsWith("s") ? L.slice(0, -1) : null, L + "e", L + "a", L.endsWith("s") ? L.slice(0, -1) + "e" : null].find(y => y && lex.has(y));
    for (const [w, parts] of marks) {
        for (let k = 0; k + 1 < parts.length; k++) {
            const L = lemmaOf(parts[k]);
            if (L) { count(asFirst, L); if (parts[k] !== L && parts[k].endsWith("s")) count(sLink, L); else if (parts[k] === L) count(noLink, L); }
        }
        for (let k = 1; k < parts.length; k++) if (lex.has(parts[k])) count(asLast, parts[k]);
    }
    for (const w of lex.keys()) {
        if (w.length < 6 || marks.has(w)) continue;
        for (let i = 3; i <= w.length - 3; i++) {
            const R = w.slice(i);
            if (!lex.has(R) || R.length < 3) continue;
            const L = lemmaOf(w.slice(0, i));
            if (!L || w.slice(0, i).length < 3) continue;
            const A = lex.get(w), B = lex.get(R);
            let rel = false;
            for (const y of B.en) if (y.length >= 3 && A.en.has(y)) { rel = true; break; }
            if (!rel) continue;
            count(asFirst, L); count(asLast, R);
            if (w.slice(0, i) === L) count(noLink, L); else if (w[i - 1] === "s") count(sLink, L);
        }
    }
    const prodL = x => Math.min(1.5, Math.log2(1 + (asFirst.get(x) || 0)) / 3), prodR = x => Math.min(1.5, Math.log2(1 + (asLast.get(x) || 0)) / 3);

    /// the meanings of a and b go together (an English word of one is, or is in, one of the other's)
    function related(a, b) {
        const A = lex.get(a), B = lex.get(b);
        if (!A || !B || !A.en.size || !B.en.size) return 0;
        let best = 0;
        for (const x of A.en) for (const y of B.en) {
            if (x === y) return 1;
            const s = x.length < y.length ? x : y, l = x.length < y.length ? y : x;
            if (s.length >= 4 && l.startsWith(s) && l.length - s.length <= 4) best = Math.max(best, 0.9);
            else if (s.length >= 5 && (l.startsWith(s) || l.endsWith(s)) && l.length - s.length >= 3) best = Math.max(best, 0.4);
            else if (s.length >= 5 && s.slice(0, 5) === l.slice(0, 5)) best = Math.max(best, 0.6);
        }
        return best;
    }
    const NOTNEG = /\binto\b|\binside\b|\binter\w*|\binstead\b|\binclud\w*|\bindian?\w*|\binformation\b|\bincome\b|\bindex\b|\binch\w*|\binjur\w*|\binsur\w*|\binner\b|\bindoor\w*|\binvest\w*|\binstruct\w*|\bimport\w*|\bimpress\w*|\bimag\w*|\bimmedia\w*|\bincreas\w*|\bindicat\w*|\bindividual\w*|\bindustr\w*|\binsist\w*|\binspect\w*|\binstall\w*|\bintend\w*|\bintens\w*|\binterest\w*|\bintroduc\w*|\bunder\w*|\buniform\w*|\bunion\b|\bunit\w*|\buniver\w*|\bdish\w*|\bdist\w*|\bdisc\w*|\bdiss\w*/g;
    const NEG = /\b(un|in|im|ir|il|non|dis|mis)[a-z]{3,}|\bnot\b|\bwithout\b|\bno\b|\bnever\b|less\b|\black/;
    const negative = x => { const o = lex.get(x); return !!o && NEG.test(o.enText.replace(NOTNEG, "")); };

    // ---- the affixes, and what each wants
    // prefixes. neg: the word means "not …" (o|lycklig); en: the prefix's meaning is in the word's English; rel: the
    // word's meaning goes with the rest's (be|folka ~ folk); part: a particle (in, ut, över…), its words mostly what
    // they look like; foreign: from Latin and Greek, on a word of its own
    const PRE = {
        o: { neg: true }, miss: { en: /\bmis|wrong|bad|fail/ }, van: { en: /\bmis|wrong|bad|neglect|\bun/ },
        åter: { en: /\bre[a-z]|again|back|return/ }, sam: { en: /\bco[a-z]|together|joint|common|mutual|inter|fellow|share|simultan/ },
        sär: { en: /special|separate|apart|particular|distinct/ }, all: { en: /\ball|omni|whole|entire|very/ },
        be: {}, för: {}, er: {}, ge: {}, an: {}, bi: { en: /\bby|secondary|assist|side|bee/ },
        ur: { en: /origin|primev|primitive|ancient|out of/ },
        in: { part: true }, ut: { part: true }, upp: { part: true }, av: { part: true }, över: { part: true },
        under: { part: true }, efter: { part: true }, före: { part: true }, fram: { part: true }, till: { part: true },
        om: { part: true }, mot: { part: true }, med: { part: true }, genom: { part: true }, bort: { part: true },
        hem: { part: true }, ned: { part: true }, ner: { part: true }, sönder: { part: true }, åt: { part: true },
        icke: { en: /\bnon|\bnot/ }, anti: { foreign: true }, super: { foreign: true }, mini: { foreign: true },
        multi: { foreign: true }, inter: { foreign: true }, ex: { foreign: true, en: /\bex-|\bformer\b/ },
        re: { foreign: true, en: /\bre[a-z]/ }, pre: { foreign: true, en: /\bpre/ }, post: { foreign: true, en: /\bpost/ },
        sub: { foreign: true, en: /\bsub/ }, trans: { foreign: true, en: /\btrans/ }, neo: { foreign: true },
        mikro: { foreign: true }, makro: { foreign: true }, pseudo: { foreign: true }, ultra: { foreign: true },
        hyper: { foreign: true }, kvasi: { foreign: true }, tele: { foreign: true }, mono: { foreign: true },
        poly: { foreign: true }, stereo: { foreign: true }, aero: { foreign: true }, eko: { foreign: true },
        bio: { foreign: true }, geo: { foreign: true }, foto: { foreign: true }, auto: { foreign: true },
        de: { foreign: true, en: /\bde[a-z]/ }, dis: { foreign: true, en: /\bdis/ }, extra: { foreign: true },
        kontra: { foreign: true }, proto: { foreign: true }, semi: { foreign: true }, mega: { foreign: true },
        anglo: { foreign: true }, euro: { foreign: true }, neuro: { foreign: true }, psyko: { foreign: true },
        ärke: { en: /arch|great|out-and-out/ },
    };
    // (Folkets' own prefixes that are first parts of compounds: lant-, kärn-, huvud-, jätte-)
    const combos = new Set();
    for (const w of words) if (w.cls === "prefix") for (const p of w.value.toLowerCase().split(/[,\s]+/)) { const t = p.replace(/-/g, ""); if (t.length >= 3 && !/[^a-zåäöéü]/.test(t) && !PRE[t]) combos.add(t); }
    // suffixes: what they go on (v: a verb, n: a noun, a: an adjective), the kind of word made, how sure a split is
    // without a meaning to back it (0..1), whether a linking -s- can come before (arbet|s|lös)
    const SUF = {
        het: { on: "a", to: "nn", free: 0.9 }, lös: { on: "n", to: "jj", free: 0.9, link: true },
        fri: { on: "n", to: "jj", free: 0.7, link: true }, full: { on: "n", to: "jj", free: 0.8, link: true },
        aktig: { on: "na", to: "jj", free: 0.8 }, mässig: { on: "n", to: "jj", free: 0.8, link: true },
        skap: { on: "na", to: "nn", free: 0.6 }, dom: { on: "na", to: "nn", free: 0.4 }, bar: { on: "v", to: "jj", free: 0.7 },
        sam: { on: "vn", to: "jj", free: 0.3 }, lig: { on: "nva", to: "jj", free: 0.2 }, ig: { on: "nv", to: "jj", free: 0.2 },
        isk: { on: "n", to: "jj", free: 0.4 }, ning: { on: "v", to: "nn", free: 0.6 }, ing: { on: "v", to: "nn", free: 0.6 },
        else: { on: "v", to: "nn", free: 0.5 }, nad: { on: "v", to: "nn", free: 0.4 }, are: { on: "v", to: "nn", free: 0.6 },
        ande: { on: "v", to: "", free: 0.9 }, ende: { on: "v", to: "", free: 0.9 }, eri: { on: "vn", to: "nn", free: 0.4 },
        itet: { on: "a", to: "nn", free: 0.5 }, ism: { on: "na", to: "nn", free: 0.6 }, ist: { on: "n", to: "nn", free: 0.4 },
        inna: { on: "n", to: "nn", free: 0.6 }, vis: { on: "na", to: "ab", free: 0.8, link: true },
        ska: { on: "n", to: "nn", free: 0.2 },
    };
    // endings: [ending, on what kind of word]
    const END = [
        ["t", "a"], ["a", "a"], ["e", "a"], ["are", "a"], ["ast", "a"], ["aste", "a"],
        ["ad", "v"], ["at", "v"], ["ade", "v"], ["ads", "v"], ["d", "v"], ["dd", "v"], ["t", "v"], ["tt", "v"], ["da", "v"], ["de", "v"], ["ta", "v"],
        ["en", "v"], ["et", "v"], ["na", "v"],
        ["ar", "n"], ["er", "n"], ["or", "n"], ["r", "n"], ["arna", "n"], ["erna", "n"], ["orna", "n"], ["na", "n"], ["en", "n"], ["et", "n"], ["n", "n"],
        ["s", "n"], ["ens", "n"], ["ets", "n"], ["ns", "n"],
    ];
    const NOUN_END = /(ar|er|or|r|arna|erna|orna|na|en|et|n|t|s)$/;
    // short verbs, and their other forms
    const SHORT = [["ta", ["tog", "tagit", "tagen", "taget", "tagna", "tar"]], ["dra", ["drog", "dragit", "dragen", "drar"]],
        ["ge", ["gav", "givit", "given", "givet", "givna", "ger"]], ["gå", ["gick", "gått", "gången", "går"]],
        ["se", ["såg", "sett", "sedd", "ser"]], ["få", ["fick", "fått", "får"]], ["stå", ["stod", "stått", "står"]],
        ["slå", ["slog", "slagit", "slagen", "slår"]], ["dö", ["dog", "dött", "dör"]], ["le", ["log", "lett", "ler"]],
        ["bli", ["blev", "blivit", "bliven", "blir"]], ["nå", ["nådde", "nått", "når"]], ["bo", ["bodde", "bott", "bor"]],
        ["tro", ["trodde", "trott", "tror"]], ["må", ["mådde", "mått", "mår"]], ["sy", ["sydde", "sytt", "syr"]]];

    // ---- the morphemes ms cut to the letters `text` they start with (läs-a → läs, flick-a → flick)
    function cut(ms, text) {
        const out = [];
        let at = 0;
        for (const m of ms) {
            if (at >= text.length) break;
            const n = m[0].length;
            if (text.slice(at, at + n) === m[0]) { out.push(m); at += n; continue; }
            if (m[1] === "e" || m[1] === "l") break;
            out.push([text.slice(at), m[1] === "s" ? "s" : "r", m[1] === "r" ? m[2] : ""]);
            at = text.length;
            break;
        }
        if (at < text.length) {
            if (!out.length) return null;
            const l = out[out.length - 1];
            out[out.length - 1] = [l[0] + text.slice(at), l[1], l[2]];
        }
        return out;
    }
    /// the morphemes of the word w, for the letters `text` it starts with; a root that's the whole word or a word cut
    /// shorter says which word it is
    function stemOf(w, text, cls) {
        const a = analyze(w, cls);
        let ms = a.ms.length === 1 ? [[w, "r", w]] : a.ms;
        if (text !== w) ms = cut(ms, text) || [[text, "r", w]];
        const l = ms[ms.length - 1];
        if (l[1] === "r" && !l[2] && l[0] !== w && ms.length === 1) ms[ms.length - 1] = [l[0], "r", w];
        return ms;
    }

    const memo = new Map();
    /// the best way to take x apart, x a word of the kinds `cls` (a Set; empty: any): {ms, score}; a word the
    /// dictionary doesn't have (julfira of julfirande) is worked out too: kept whole, it scores below 0
    function analyze(x, cls, depth) {
        cls = cls || (lex.get(x) || {}).cls || new Set();
        depth = depth || 0;
        const key = x + "|" + [...cls].sort().join(",");
        if (memo.has(key)) return memo.get(key);
        const o = lex.get(x);
        // keeping it whole: what a word that is a word of its own is worth (more for a common, short one)
        const W = o ? 1 + 1.5 * common(x) + (x.length <= 5 ? 1.5 : x.length <= 7 ? 0.5 : 0) : -1;
        let best = { ms: [[x, "r", ""]], score: W };
        memo.set(key, best);
        if (depth > 7 || x.length < 4) return best;
        const consider = (ms, score) => { if (svMorphemes.trace === x && ms) host.log(score.toFixed(2) + " " + ms.map(m => m.join(":")).join(" ")); if (ms && ms.length > 1 && score > best.score) best = { ms, score }; };
        const n = x.length;
        const anyCls = cls.size === 0 || cls.has("");
        const mk = marks.get(x);
        const markAt = mk ? mk.slice(0, -1).reduce((a, p) => (a.push((a.length ? a[a.length - 1] : 0) + p.length), a), []) : null;

        // a verb made of a short verb (an|ta, omhänder|ta, upp|dra, del|tog, för|stod): the short verb a root of its own
        for (const [v, pasts] of SHORT) {
            for (const end of [v].concat(pasts)) {
                if (!x.endsWith(end) || n - end.length < 2) continue;
                const front = x.slice(0, -end.length);
                if (!isVerb(front + v) || !(cls.has("vb") || anyCls)) continue;
                // (only when the verb's forms say so: anta → antog, but rösta isn't rös + ta)
                if (!((forms.get(front + pasts[0]) || []).indexOf(front + v) >= 0)) continue;
                let fm = null;
                const pre = Object.keys(PRE).filter(p => PRE[p].part && front.startsWith(p) && front.length - p.length >= 3).sort((a, b) => b.length - a.length)[0];
                if (PRE[front]) fm = [[front, "p", ""]];
                else if (known(front) && part(front)) fm = front.length <= 5 ? [[front, "r", ""]] : stemOf(front, front);
                else if (pre && (known(front.slice(pre.length)) || forms.has(front.slice(pre.length)))) fm = [[pre, "p", ""], [front.slice(pre.length), "r", ""]];
                else {
                    const r = analyze(front, new Set(["ab"]), depth + 1);
                    if (r.ms.length > 1 && r.score > 2) fm = r.ms;
                }
                if (fm) consider(fm.concat([[end, "r", end === v ? "" : v]]), W + 2);
            }
        }
        // a verb: its stem's parts and the -a (be|folk|a, kart|lägg|a, läs|a)
        if (cls.has("vb") && n >= 4 && /[^aeiouyåäö]a$/.test(x)) {
            const v = verbStem(x, depth);
            consider(v.ms.concat([["a", "e", ""]]), Math.max(W + 0.5, v.s));
        } else if (cls.has("vb") && /[^aeiouyåäö]as$/.test(x) && n >= 5) {
            // (-as: samlas)
            const v = verbStem(x.slice(0, -1), depth);
            consider(v.ms.concat([["a", "e", ""], ["s", "e", ""]]), Math.max(W + 0.5, v.s));
        }
        // a form of another word (bilarna of bil, önskningar of önskning)
        const lems = forms.get(x);
        if (lems) for (const l of lems) {
            const lo = lex.get(l);
            if (!anyCls && !(lo && [...cls].some(c => lo.cls.has(c)))) continue;
            // (a word with a meaning of its own isn't taken as another's form: rätt isn't rät's)
            if (o && [...o.cls].some(c => c !== "") && (related(x, l) < 0.6 || x.length <= 5)) continue;
            const f = formOf(x, l, depth);
            if (f) consider(f, W + 2);
        }
        // endings (snabb|t, baser|ad, vacker|t, miljard|er)
        let adjForm = false;
        for (const [e, on] of END) {
            if (!x.endsWith(e) || n - e.length < 3) continue;
            if (on === "a" && !(anyCls || cls.has("jj") || cls.has("ab"))) continue;
            if (on === "v" && !(anyCls || cls.has("jj") || cls.has("ab"))) continue;
            if (on === "n" && !(anyCls || (cls.has("nn") && !lems && false))) continue;
            const b = x.slice(0, -e.length);
            for (const r of bases(b, on, depth)) {
                if (on === "n" && !(isNoun(r.w) || r.virt)) continue;
                if (on === "a" && !(isAdj(r.w) || r.virt)) continue;
                // (a word of its own: only when it is the base's form, or means the same: rätt isn't rät + t)
                const ownWord = o && [...o.cls].some(c => c !== "");
                // (a short word of its own stays whole: rätt, not rät + t)
                if (ownWord && x.length <= 5) continue;
                // (a common word of its own isn't made of a word the dictionary doesn't have: intressant)
                if (ownWord && r.virt && common(x) >= 0.45) continue;
                if (ownWord && !r.virt && !(related(x, r.w) >= 0.6 || lems && lems.indexOf(r.w) >= 0 && on !== "n")) continue;
                // (a form of another word whose stem changes: visste of veta, not viss + t + e)
                if (lems && lems.indexOf(r.w) < 0 && !r.virt) continue;
                if (on === "a" && !r.virt && b.length >= 4) adjForm = true;
                consider(r.ms.concat([[x.slice(b.length), "e", ""]]), (o ? W : 0) + 1.5 + r.s + (!r.virt && b.length >= 4 ? 1.5 : 0));
            }
        }
        // suffixes (lyck|lig, skön|het, trän|ing, arbet|s|lös)
        for (const suf in SUF) {
            if (!x.endsWith(suf) || n - suf.length < 2) continue;
            const sp = SUF[suf];
            if (sp.to && !anyCls && !cls.has(sp.to) && !(sp.to === "jj" && cls.has("ab"))) continue;
            const b = x.slice(0, -suf.length);
            const tries = [[b, ""]];
            if (sp.link && b.length > 3 && b.endsWith("s")) tries.push([b.slice(0, -1), "s"]);
            for (const [bb, link] of tries) {
                if (bb.length < 2 || !VOWEL.test(bb)) continue;
                for (const r of bases(bb, sp.on, depth)) {
                    const rel = o ? related(x, r.w) : 0.5;
                    let s = 1 + r.s + 3 * rel + 2.5 * sp.free * Math.max(common(r.w), r.virt ? 0.3 : 0) + (bb.length >= 4 ? 0.5 : bb.length <= 2 ? -2 : 0);
                    if (!rel && sp.free < 0.5) s -= 2;
                    consider(r.ms.concat(link ? [[link, "l", ""]] : [], [[suf, "s", ""]]), s);
                }
            }
        }
        // -nad on a verb in -na: its -d (svullna|d, tystna|d, mogna|d), not svulln|ad
        if (x.endsWith("nad") && n >= 6 && isVerb(x.slice(0, -1)) && (anyCls || cls.has("nn"))) {
            const v = x.slice(0, -1);
            const vm = analyze(v, new Set(["vb"]), depth + 1).ms;
            // (the verb whole, its -a too: svullna; its own parts before it: för|tystna)
            const ms = vm.length > 1 && vm[vm.length - 1][1] === "e" ? vm.slice(0, -1) : vm;
            const l = ms[ms.length - 1];
            ms[ms.length - 1] = [l[0] + (vm.length > 1 && vm[vm.length - 1][1] === "e" ? "a" : ""), "r", ms.length === 1 ? "" : v];
            consider(ms.concat([["d", "s", ""]]), W + 3);
        }
        // prefixes (o|lycklig, miss|tag, över|vak|ning)
        for (const pre in PRE) {
            if (!x.startsWith(pre) || n - pre.length < 3) continue;
            const pp = PRE[pre];
            const rest = x.slice(pre.length);
            const opts = [[rest, rest]];
            // (till + lägg → tillägg: three of a letter are written two)
            if (pre.length >= 3 && pre[pre.length - 1] === pre[pre.length - 2] && !VOWEL.test(pre[pre.length - 1]) && VOWEL.test(rest[0]))
                opts.push([rest, pre[pre.length - 1] + rest]);
            for (const [txt, word] of opts) {
                const r = analyze(word, anyCls ? null : cls, depth + 1);
                const real = known(word) && part(word);
                if (!real && !(r.ms.length > 1 && r.score > (r.ms[r.ms.length - 1][1] === "e" ? 0.5 : 2))) continue;
                const ms = word === txt ? (r.ms.length === 1 ? [[txt, "r", ""]] : r.ms) : stemOf(word, txt, cls);
                const rel = o && real ? related(x, word) : 0;
                const en = o ? o.enText.split(/[^a-z]+/).filter(t => t && !(t.length >= 5 && (t.startsWith(x.slice(0, 5)) || x.startsWith(t.slice(0, 5))))).join(" ") : "";
                const meant = !!(pp.en && pp.en.test(en));
                let s = 1 + (real ? common(word) : 0.3) + (word.length >= 4 ? 0.5 : 0);
                if (pp.neg) { if (!(o ? negative(x) && !negative(word) : depth === 0 && isAdj(word)) && !rel) continue; s += 2.5; }
                else if (pp.part) s += 1.5 + 2 * rel + (o ? 0 : 1);
                else if (pp.foreign) { if (!(rel || meant || word.length >= 5)) continue; s += 1.5 + 2 * rel; }
                else if (!o && depth > 0) continue;
                else if (!rel && !meant && o && !(isVerb(x) && isVerb(word) && word.length >= 4)) continue;
                else s += 1 + 3 * rel + (meant ? 1.5 : 0) + (o ? 0 : 0.5);
                if (markAt) s += markAt.indexOf(pre.length) >= 0 ? 3 : -1.5;
                if (opts.length > 1) s += word !== txt ? 1.5 : -1;
                // (a word far more common than what's left of it: information isn't in + formation)
                if (o && real) s += Math.max(-2.5, Math.min(1, lr(x) - lr(word)));
                consider([[pre, "p", ""]].concat(ms), s);
            }
        }
        // compounds (sjuk|hus, kärlek|s|brev, flick|vän, gat|u|korsning); a verb's are its stem's (above)
        if (!(cls.has("vb") && /[^aeiouyåäö]a$/.test(x))) for (let i = 2; i <= n - 2; i++) {
            const R = x.slice(i);
            // (a last part that's a suffix: barn|dom, regel|mässig, arbets|lös are the suffix's)
            const sufR = SUF[R] || SUF[R.replace(/(a|e|t|are|ast)$/, "")] || (x[i - 1] === "s" ? SUF["s" + R] : null);
            if (sufR && (!sufR.to || anyCls || cls.has(sufR.to))) continue;
            // (an adjective's form isn't a compound with a short last part: regional|t, not region|alt)
            if (adjForm && R.length <= 4) continue;
            // (-ering, -ning are the verb's: planer|ing, not plan|e|ring)
            if ((R === "ring" || R === "ning") && /(er|n)ing$/.test(x)) continue;
            const rr = head(R, x, cls.has("nn") || cls.has("jj") || cls.has("vb") ? cls : null, depth);
            if (!rr) continue;
            for (const left of fronts(x.slice(0, i), depth)) {
                let s = 1.5 + left.s + rr.s;
                const lw = left.len, rw = R.length;
                // (-s- mostly comes after a compound or -ing, -het, -tion…: kärlek|s|brev, skönhet|s|behandling)
                // (and after a word the dictionary's other compounds put -s- after: krig|s|fånge; not after one they don't)
                if (left.link === "s") s += left.ms.filter(m => m[1] !== "l").length > 1 || /(ing|het|else|tion|sion|dom|skap|nad|ande|ende|itet|ism|ist|ör|ad|ek|nk|ng)$/.test(left.w) || (sLink.get(left.w) || 0) >= 2 ? 0.5 : -0.8;
                else if (!left.link && (sLink.get(left.w) || 0) >= 3 && !(noLink.get(left.w) || 0)) s -= 0.6;
                // (short parts only next to a long one: kan|vas and fjor|ton aren't compounds, bil|försäkring is; of two
                // letters only the words that make compounds: te|fat, el|ljus, halv|ö)
                if (lw <= 2 && !TWO.has(left.w) || rw <= 2 && !TWO.has(rr.w)) continue;
                if ((lw === 3 && (asFirst.get(left.w) || 0) < 2 || rw === 3 && (asLast.get(rr.w) || 0) < 2) && !markAt && !(o && (related(x, rr.w) || related(x, left.w)))) s -= 1.5;
                if (Math.min(lw, rw) <= 2) s -= 3.5;
                // (nothing for it: no mark, no meaning shared, a part that makes no other compound: mani|fest, tran|sport)
                if (!markAt && !left.virt && !rr.virt && !(o && Math.max(related(x, rr.w), related(x, left.w)) >= 0.6) &&
                    ((asFirst.get(left.w) || 0) < 2 || (asLast.get(rr.w) || 0) < 2)) s -= 2;
                // (a short part that's a rare word: kon|kurs)
                if (lw <= 3 && !common(left.w) || rw <= 3 && !common(rr.w)) s -= 1.5; else if (Math.min(lw, rw) === 3) s -= Math.max(lw, rw) >= 6 ? 0.3 : 1;
                if (markAt) s += markAt.indexOf(i) >= 0 ? 4 : -2;
                // (parts that make many compounds; few: gest|alt isn't one)
                s += prodL(left.w) + prodR(rr.w) - 0.8;
                // (a last part that's a suffix too: barn|dom, regel|mässig are the suffix's)
                if (SUF[R.replace(/(a|e|t)$/, "")] && rr.virt) s -= 3;
                // (two short parts that don't say what the word means, and few words made of them: gest|alt, gem|ensam)
                if (Math.max(lw, rw) <= 5 && Math.min(lw, rw) <= 3 && !markAt && !(o && (related(x, rr.w) || related(x, left.w))) &&
                    ((asLast.get(rr.w) || 0) < 4 || (asFirst.get(left.w) || 0) < 2)) s -= 2.5;
                else if (Math.max(lw, rw) <= 4 && !markAt && !(o && (related(x, rr.w) || related(x, left.w))) &&
                    ((asLast.get(rr.w) || 0) < 8 || (asFirst.get(left.w) || 0) < 4)) s -= 1.5;
                // (a short last part few words end in: region|alt isn't one)
                if (rw <= 3 && (asLast.get(rr.w) || 0) < 3 && !markAt) s -= 1.5;
                if (o) {
                    // (the word's meaning has a part's: girlfriend ← friend)
                    s += 1.5 * related(x, rr.w) + 0.7 * related(x, left.w);
                    // (a whole far more common than its parts: helvete isn't hel + vete)
                    // (and its rarer part: tran|sport, kon|kurs aren't compounds of a rare word)
                    const d = lr(x) - (lr(left.w) + lr(rr.w)) / 2, d2 = lr(x) - Math.max(lr(left.w), lr(rr.w));
                    s += d >= 0 ? Math.min(1.5, d) : Math.max(-4, 1.5 * d);
                    if (d2 < -1) s += Math.max(-2, d2 + 1);
                }
                // (a word of the same kind as the whole at the end: a noun ends in a noun)
                if (cls.has("nn") && !isNoun(rr.w) && !isVerb(rr.w) && !rr.virt) s -= 2.5;
                if (cls.has("vb") && !isVerb(rr.w)) s -= 3;
                consider(left.ms.concat(rr.ms), s);
            }
        }
        memo.set(key, best);
        return best;
    }

    // the stem of a verb (x without its -a) in its parts: a prefix and a verb (be|tal), a particle or prefix and a
    // noun or adjective (be|folk, av|liv), a word and a verb (kart|lägg): {ms, s}
    function verbStem(v, depth) {
        const st = v.slice(0, -1);
        const o = lex.get(v);
        let best = { ms: [[st, "r", v]], s: -99 };
        const take = (ms, s) => { if (ms && s > best.s) best = { ms, s }; };
        for (const pre in PRE) {
            if (!v.startsWith(pre) || v.length - pre.length < 3) continue;
            const pp = PRE[pre];
            const rest = v.slice(pre.length), rst = rest.slice(0, -1);
            const en = o ? o.enText.split(/[^a-z]+/).filter(t => t && !(t.length >= 5 && (t.startsWith(v.slice(0, 5)) || v.startsWith(t.slice(0, 5))))).join(" ") : "";
            const meant = !!(pp.en && pp.en.test(en));
            // the rest a verb (be|tal|a), or a noun or adjective made a verb (be|folk|a, för|bättr|a)
            const cands = [];
            if (isVerb(rest)) cands.push([rest, 0]);
            if (rst.length >= 3 && (isNoun(rst) || isAdj(rst)) && part(rst)) cands.push([rst, -0.5]);
            for (const [w, pen] of cands) {
                const rel = o ? related(v, w) : 0;
                let s = pen + 1 + common(w) + (w.length >= 4 ? 0.5 : 0);
                if (pp.neg) continue;
                if (pp.part) s += 1.5 + 2 * rel;
                else if (pp.foreign) { if (!(rel || meant)) continue; s += 1.5 + 2 * rel; }
                else if (!rel && !meant && !(w === rest && rest.length >= 4 && common(rest) >= 0.45)) continue;
                else s += 1 + 3 * rel + (meant ? 1.5 : 0);
                const ms = w === rest ? stemOf(rest, rst) : stemOf(w, rst);
                take([[pre, "p", ""]].concat(ms), s);
            }
        }
        for (let i = 2; i <= v.length - 3; i++) {
            const R = v.slice(i);
            if (!isVerb(R) || !part(R)) continue;
            for (const left of fronts(v.slice(0, i), depth)) {
                // (a verb cut short isn't the first part of a verb: förs|vara isn't förse + vara)
                if (left.w !== left.ms[0][0] && isVerb(left.w) && !isNoun(left.w) && !isAdj(left.w)) continue;
                let s = 2 + left.s + common(R) + (R.length >= 4 ? 0.5 : 0) + (o ? 1.5 * related(v, R) : 0) + prodL(left.w) + prodR(R) - 1.2;
                if (o) s += Math.max(-2.5, Math.min(1.5, lr(v) - (lr(left.w) + lr(R)) / 2));
                if (Math.min(left.len, R.length) <= 2) s -= 3.5; else if (Math.min(left.len, R.length) === 3) s -= 0.5;
                take(left.ms.concat(stemOf(R, R.slice(0, -1))), s);
            }
        }
        return best;
    }

    // the word a stem b is, for an affix that goes on `on` (v: a verb, b + a; n: a noun, b or b + e / a; a: an
    // adjective): [{w, ms (for the letters of b), s, virt}]; a word the dictionary doesn't have, if it's a compound of
    // words it has (julfira, skinnflå): virt
    function bases(b, on, depth) {
        const out = [];
        const add = (w, s, cls) => {
            if (!known(w) || !part(w)) return;
            out.push({ w, ms: stemOf(w, b, cls), s });
        };
        const virt = (w, cls, s) => {
            if (known(w) || w.length < 6) return;
            const r = analyze(w, new Set([cls]), depth + 1);
            if (r.ms.length > 1 && r.score > 3 && r.ms.every(m => m[1] !== "r" || m[0].length >= 3)) {
                const ms = w === b ? r.ms : (cut(r.ms, b) || null);
                if (ms && ms.every(m => m[1] !== "r" || m[0].length >= 3)) out.push({ w, ms, s: s - 1.5, virt: true });
            }
        };
        if (on.indexOf("v") >= 0) {
            if (isVerb(b + "a")) add(b + "a", 0.5, new Set(["vb"]));
            if (isVerb(b)) add(b, 0, new Set(["vb"]));
            const l = b[b.length - 1];
            // (skrämm|ande ← skrämma; ställ|ning ← ställa: a doubled letter, or one of two)
            if (b.length > 3 && b[b.length - 2] === l && !VOWEL.test(l) && isVerb(b.slice(0, -1) + "a")) add(b.slice(0, -1) + "a", -0.3, new Set(["vb"]));
            if (b.length > 2 && !VOWEL.test(l) && isVerb(b + l + "a")) add(b + l + "a", -0.3, new Set(["vb"]));
            // (drag|ning ← dra, tag ← ta)
            if (b.length >= 3 && /g$/.test(b) && isVerb(b.slice(0, -1))) add(b.slice(0, -1), -0.2, new Set(["vb"]));
            if (!out.length) virt(b + "a", "vb", 0);
        }
        if (on.indexOf("n") >= 0) {
            if (isNoun(b)) add(b, 0.3);
            if (isNoun(b + "e")) add(b + "e", 0);
            if (isNoun(b + "a")) add(b + "a", 0);
            if (!out.length) virt(b, "nn", 0);
        }
        if (on.indexOf("a") >= 0) {
            if (isAdj(b)) add(b, 0.3);
            // (an adjective in -el / -en / -er without its e: enkl|a ← enkel)
            if (/[^aeiouyåäö][lnr]$/.test(b) && isAdj(b.slice(0, -1) + "e" + b[b.length - 1])) add(b.slice(0, -1) + "e" + b[b.length - 1], -0.3);
            // (an adjective's -t: smidig|t|het, trolig|t|vis)
            if (!out.length && b.length > 4 && b.endsWith("t") && isAdj(b.slice(0, -1))) {
                const w = b.slice(0, -1);
                out.push({ w, ms: stemOf(w, w).concat([["t", "e", ""]]), s: -0.2 });
            }
            if (!out.length) virt(b, "jj", 0);
        }
        const seen = new Set();
        return out.filter(r => !seen.has(r.w) && seen.add(r.w));
    }
    // the last part of a compound: a word (or a form of one: efterkrig|s|åren): {w, ms, s, virt}
    function head(R, x, cls, depth) {
        if (R.length >= 2 && known(R) && part(R) && VOWEL.test(R)) {
            // (the last part as the kind of word the whole is: mät|sticka a noun, not the verb sticka)
            const own = cls && [...cls].some(c => has(R, c)) ? cls : !cls && isNoun(R) && !(lex.get(x) || { cls: new Set() }).cls.has("vb") ? new Set(["nn"]) : null;
            const r = R.length <= 5 && !(isVerb(R) && !isNoun(R)) ? { ms: [[R, "r", ""]] } : analyze(R, own, depth + 1);
            return { w: R, ms: r.ms.length === 1 ? [[R, "r", ""]] : r.ms, s: common(R) + (R.length >= 4 ? 0.5 : 0) };
        }
        const ls = forms.get(R);
        if (ls && R.length >= 3 && NOUN_END.test(R)) for (const l of ls) {
            if (!part(l) || l.length < 2 || R.length < 4 || !(isNoun(l) || isAdj(l))) continue;
            const f = formOf(R, l, depth);
            // (only in a word that is itself a form: efterkrig|s|åren, not antik|vite|t)
            const xo = lex.get(x);
            if (xo && [...xo.cls].some(c => c !== "") && !forms.has(x)) continue;
            if (f) return { w: l, ms: f, s: common(l) - 0.5 };
        }
        // (a compound the dictionary doesn't have: post|kontor of huvud|post|kontor)
        if (R.length >= 6 && !known(R)) {
            const r = analyze(R, null, depth + 1);
            const roots = r.ms.filter(m => m[1] === "r");
            const inflected = r.ms[r.ms.length - 1][1] === "e" && roots.length === 1;
            if (r.ms.length > 1 && r.score > (inflected ? 1 : 3) && roots.every(m => m[0].length >= 3)) {
                const lastRoot = roots[roots.length - 1];
                return { w: lastRoot[2] || lastRoot[0].toLowerCase(), ms: r.ms, s: Math.min(1, (r.score - 3) / 2) - 0.5, virt: true };
            }
        }
        return null;
    }
    // the first part of a compound, before letter `end`: a word (bil), a word without its -a / -e (flick ← flicka),
    // with a linking letter after it (arbet|s ← arbete, gat|u ← gata, res|e ← resa, laboratori|e ← laboratorium):
    // [{w, ms, s, len, end, link}]
    function fronts(L, depth) {
        const out = [];
        const add = (w, txt, link, s) => {
            if (!known(w) || !part(w) || !VOWEL.test(txt) || txt.length < 2) return;
            // (be-, för-, miss-, sam-, anti-… are prefixes, not the words be, föra, miss, sam)
            if (PRE[txt] && (!PRE[txt].part || link)) return;
            // (a verb cut short that starts with a prefix isn't a first part: förs|vann isn't förse + vann)
            if (txt !== w && isVerb(w) && !isNoun(w) && Object.keys(PRE).some(p => !PRE[p].part && txt.startsWith(p) && txt.length - p.length <= 3)) return;
            if (txt !== w && txt.length < 3) return;
            // (a short word as a first part is one piece: rätt|e|gång)
            // (a particle first is a prefix: över|fall, under|gång)
            const ms = (PRE[txt] && !link ? [[txt, "p", ""]] : w.length <= 5 ? [[txt, "r", txt === w ? "" : w]] : stemOf(w, txt)).concat(link ? [[link, "l", ""]] : []);
            out.push({ w, ms, s: s + common(w) + (txt.length >= 4 ? 0.5 : 0), len: txt.length, end: txt.length, link });
        };
        add(L, L, "", 0.3);
        if (combos.has(L) && !known(L)) out.push({ w: L, ms: [[L, "r", ""]], s: 0.8, len: L.length, end: L.length, link: "" });
        add(L + "a", L, "", -0.3);
        add(L + "e", L, "", -0.3);
        // (a form of a noun: ögon|blick ← öga)
        if (!known(L) && forms.has(L) && L.length >= 4 && L.endsWith("on")) for (const l of forms.get(L)) if (isNoun(l) && part(l)) { out.push({ w: l, ms: [[L, "r", l]], s: -0.3 + common(l), len: L.length, end: L.length, link: "" }); break; }
        const l = L[L.length - 1];
        if (L.length >= 3) {
            const b = L.slice(0, -1);
            if (l === "s") { add(b, b, "s", 0.2); add(b + "e", b, "s", -0.1); add(b + "a", b, "s", -0.4); }
            else if (l === "e") { add(b, b, "e", -0.8); add(b + "a", b, "e", -0.6); add(b + "um", b, "e", -0.3); add(b.slice(0, -1) + "um", b, "e", -0.6); }
            else if (l === "u" || l === "o") add(b + "a", b, l, -0.3);
        }
        // (a compound the dictionary doesn't have as the first part: efterkrig|s|åren, medelhav|s|hamnar)
        for (const [txt, link] of [[L, ""], [L.slice(0, -1), L.endsWith("s") ? "s" : null]]) {
            if (link === null || txt.length < 6 || known(txt)) continue;
            const r = analyze(txt, null, depth + 1);
            if (r.ms.length > 1 && r.score > 3 && r.ms.every(m => m[1] !== "e" && (m[1] !== "r" || m[0].length >= 3)))
                out.push({ w: txt, ms: r.ms.concat(link ? [[link, "l", ""]] : []), s: Math.min(1.5, r.score - 3) + (link ? 0.4 : 0), len: txt.length, end: txt.length, link, virt: true });
        }
        // (-es-: hyr|es|hus ← hyra)
        if (L.length >= 5 && L.endsWith("es")) { const b = L.slice(0, -2); add(b + "a", b, "es", -0.8); }
        return out;
    }
    // a form f of the word l (åren of år, önskningar of önskning): the word's morphemes for the letters they share,
    // the rest an ending; null when the word's stem changes (tand → tänder)
    function formOf(f, l, depth) {
        if (!part(l) && l.length < 4) return null;
        let k = 0;
        while (k < f.length && k < l.length && f[k] === l[k]) k++;
        const a = analyze(l, null, depth + 1);
        const ms0 = a.ms.length === 1 ? [[l, "r", ""]] : a.ms;
        let stemLen = l.length;
        const last = ms0[ms0.length - 1];
        if (ms0.length > 1 && last[1] === "e") stemLen -= last[0].length;
        else if (/[ae]$/.test(l) && k === l.length - 1) stemLen = l.length - 1;
        // (-el, -en, -er losing their e: fönster → fönstr|et, regel → regl|er)
        if (k < stemLen) return null;
        if (stemLen >= f.length) return null;
        // (only a usual ending: not tillvarat|og of tillvarata)
        if (!/^(a|e|n|t|s|r|ar|er|or|en|et|na|arna|erna|orna|ade|de|te|at|it|ad|d|dd|tt|are|ast|aste|as|ades|des|tes|ats|ns|ens|ets|ars|ers|ors|ts|es|ad|ade|na|ne|ena|ets)$/.test(f.slice(stemLen))) return null;
        const c = cut(ms0, f.slice(0, stemLen));
        if (!c) return null;
        const ms = c.map(m => m);
        const lm = ms[ms.length - 1];
        if (ms.length === 1 && lm[1] === "r" && !lm[2] && lm[0] !== l) ms[0] = [lm[0], "r", l];
        ms.push([f.slice(stemLen), "e", ""]);
        return ms;
    }

    // ---- a verb's -a where it belongs: a verb whose forms keep it (tala → talar, talade, talat: the first group) has
    // it in its stem (tala, be|visa), and its forms' endings come after it (be|visa|d, kunna|t, relatera|de); other
    // verbs' -a is the infinitive's ending (köp|a → köp|er, köp|te)
    const groupOne = v => ["r", "de", "t"].some(e => (forms.get(v + e) || []).indexOf(v) >= 0);
    const AFTER_A = new Set(["ad", "at", "ade", "ades", "ads", "ats", "as", "ar", "ande"]);
    function tidy(ms, w, cls) {
        ms = ms.map(m => m.slice());
        for (let i = 0; i + 1 < ms.length; i++) {
            const r = ms[i], e = ms[i + 1];
            if (r[1] !== "r") continue;
            const t = r[0].toLowerCase(), lem = (r[2] || "").toLowerCase();
            // (a deponent verb of the first group: and|a|s → anda|s, as andades, andats)
            const dep = cls === "vb" && i === ms.length - 3 && w.endsWith("as") && ["des", "ts"].some(x => (forms.get(w.slice(0, -1) + x) || []).indexOf(w) >= 0);
            // (or the verb with the parts before it: för|lam|ad of förlama, ut|matt|ad of utmatta)
            let whole = "";
            for (let j = i - 1; j >= 0 && !whole; j--) {
                if (ms[j][1] === "l" || ms[j][1] === "e") break;
                const v = ms.slice(j, i + 1).map(m => m[0]).join("").toLowerCase() + "a";
                if (isVerb(v)) whole = v;
            }
            const verb = dep || !!whole || (lem ? lem.endsWith(t + "a") && isVerb(lem) : isVerb(t + "a"));
            if (!verb) continue;
            // (two endings, the first the -a: hemlag|a|d → hemlaga|d, and|a|s → anda|s)
            if (e[1] === "e" && e[0].toLowerCase() === "a" && i + 2 < ms.length && ms[i + 2][1] === "e") {
                ms.splice(i, 2, [r[0] + e[0], "r", lem || (dep ? "" : t + "a")]);
                continue;
            }
            // (an ending that starts with the stem's -a: visa → vis|ad is visa|d, kunna → kunn|at is kunna|t;
            // not -ande, a suffix of every verb: tal|ande)
            if (e[1] === "e" && e[0].length >= 2 && AFTER_A.has(e[0].toLowerCase()) && e[0].toLowerCase() !== "ande") {
                ms.splice(i, 2, [r[0] + e[0][0], "r", lem && !whole ? lem : (whole ? (isVerb(t + "a") ? "" : lem) : t + "a")], [e[0].slice(1), "e", ""]);
            }
        }
        // (a first-group verb itself: be|vis|a → be|visa, tal|a → tala)
        if (cls === "vb" && ms.length >= 2 && groupOne(w)) {
            const l = ms[ms.length - 1], r = ms[ms.length - 2];
            if (l[1] === "e" && l[0].toLowerCase() === "a" && r[1] === "r") ms.splice(ms.length - 2, 2, [r[0] + l[0], "r", r[2] && !r[2].toLowerCase().endsWith(r[0].toLowerCase() + "a") ? r[2] : ""]);
        }
        return ms;
    }
    svMorphemes.tidy = tidy;

    svMorphemes.analyze = analyze; svMorphemes.memo = memo;
    const out = new Map();
    for (const w of words) {
        const plain = w.value.replace(/\|/g, "");
        const low = plain.toLowerCase();
        if (out.has(low + "\t" + w.cls) || /[\s\-.,]/.test(low) || w.cls === "prefix" || w.cls === "suffix") continue;
        let s = tidy(analyze(low, new Set([w.cls])).ms, low, w.cls);
        // (the pieces in the word's own letters: a capital stays)
        let at = 0;
        s = s.map(x => { const t = plain.substr(at, x[0].length); at += x[0].length; return [t, x[1], x[2] && x[2] !== x[0].toLowerCase() ? x[2] : ""]; });
        out.set(low + "\t" + w.cls, s.length > 1 && at === plain.length ? s : null);
    }
    return out;
}

/// the Chinese meanings of the Chinese Wiktionary's Swedish words (word → class → [meaning])
function svChinese(path) {
    const out = new Map();
    if (!path) return out;
    const POS = { noun: "nn", verb: "vb", adj: "jj", adv: "ab", pron: "pn", prep: "pp", conj: "kn", intj: "in", num: "rg" };
    // (a name (Berg, 姓氏) told apart from the word berg: its meanings come after all the others)
    const formOf = /(的|之)(複數|单数|單數|定指|不定指|定式|不定式|屬格|所有格|過去|过去|現在|现在|命令|分詞|分词|比較級|比较级|最高級|最高级|被動|被动|中性|陰性|陽性|通性|變格|变格|變位|变位|形式)|^(複數|复数|單數|单数)(形式)?$/;
    host.readLines(path, line => {
        if (line.length < 10 || line.indexOf("\"sv\"") < 0) return;
        let e;
        try { e = JSON.parse(line); } catch (x) { return; }
        if (e.lang_code !== "sv" || !e.word || !e.senses) return;
        const gl = [];
        for (const s of e.senses) {
            if (s.form_of || (s.tags && s.tags.indexOf("form-of") >= 0)) continue;
            for (const g of s.glosses || []) {
                const t = String(g).trim();
                if (!t || formOf.test(t) || /[a-zA-ZåäöÅÄÖ]{3}/.test(t.replace(/[（(][^）)]*[）)]/g, ""))) continue;
                if (gl.indexOf(t) < 0) gl.push(t);
            }
        }
        if (!gl.length) return;
        const w = e.word.toLowerCase(), c = e.pos === "name" ? "pm" : POS[e.pos] || "";
        if (!out.has(w)) out.set(w, new Map());
        const m = out.get(w);
        m.set(c, (m.get(c) || []).concat(gl).filter((x, i, a) => a.indexOf(x) === i).slice(0, 6));
    });
    return out;
}

/// English → 華語 (CC-CEDICT the other way round): for a word without Chinese meanings, the 華語 words whose
/// meaning is its English one (shown marked as guessed, and only when 設定 says so). "v:pay" (CC-CEDICT's "to pay"),
/// "n:hand"; each with how good a match it is (a word's first meaning, two characters, first)
function svEnglishIndex(path) {
    const out = new Map();
    if (!path) return out;
    host.readLines(path, line0 => {
        const line = line0.replace(/\r$/, "");
        if (!line || line[0] === "#") return;
        const m = /^(\S+) (\S+) \[[^\]]*\] \/(.*)\/$/.exec(line);
        if (!m) return;
        const trad = m[1];
        if (/[A-Za-z0-9]/.test(trad) || [...trad].length > 4) return;
        m[3].split("/").forEach((d0, i) => {
            if (i > 2) return;
            const d = d0.replace(/\([^)]*\)/g, "").trim().toLowerCase();
            // (a meaning narrowed in brackets, "hand (in card games)": a worse match)
            const narrow = d0.indexOf("(") >= 0 ? 5 : 0;
            if (!d || /^(surname|variant of|old variant|see |used in|abbr|cl:|erhua|japanese|taiwan pr|also pr|classifier)/.test(d)) return;
            for (const piece of d.split(/;\s*/)) {
                const t = piece.trim();
                if (!t) continue;
                const key = t.startsWith("to ") ? "v:" + t.slice(3) : "n:" + t;
                const list = out.get(key) || [];
                if (!list.some(x => x[0] === trad)) { list.push([trad, i * 3 + narrow + Math.abs([...trad].length - 2)]); out.set(key, list); }
            }
        });
    });
    return out;
}

/// English → 華語 from the Chinese Wiktionary's English words: word → class → [short meanings, in its order]
function svWiktEnglish(path) {
    const out = new Map();
    if (!path) return out;
    const POS = { noun: "nn", verb: "vb", adj: "jj", adv: "ab", pron: "pn", prep: "pp", conj: "kn", intj: "in", num: "rg" };
    host.readLines(path, line => {
        if (line.length < 10 || line.indexOf("\"en\"") < 0) return;
        let e;
        try { e = JSON.parse(line); } catch (x) { return; }
        const c = POS[e.pos];
        if (e.lang_code !== "en" || !e.word || !e.senses || !c) return;
        const gl = [];
        for (const s of e.senses) {
            const tags = (s.tags || []).concat(s.raw_tags || []);
            if (s.form_of || s.alt_of || tags.some(t => /form-of|alt-of|obsolete|archaic|dated|rare|dialect|slang|vulgar|舊|廢|古|俚/.test(t))) continue;
            for (const g of s.glosses || []) for (const t of svShort(String(g))) if (gl.indexOf(t) < 0) gl.push(t);
        }
        if (!gl.length) return;
        const w = e.word.toLowerCase();
        if (!out.has(w)) out.set(w, new Map());
        const m = out.get(w);
        m.set(c, (m.get(c) || []).concat(gl).filter((x, i, a) => a.indexOf(x) === i).slice(0, 8));
    });
    return out;
}

/// a dictionary's Chinese explanation as its short words: "山，山脈（高的）" → 山, 山脈; none when it's a sentence
function svShort(t) {
    return t.replace(/[（(［\[【][^）)］\]】]*[）)］\]】]/g, "").split(/[，,；;、。／/]/).map(x => x.trim())
        .filter(x => x && [...x].length <= 6 && [...x].every(isHan) && !/的(複數|过去|過去|現在|现在|比較|比较|最高)/.test(x));
}

/// ECDICT's English → Chinese: word → class → [words, in its order] (only the English words asked for)
function svEcdict(path, wanted) {
    const out = new Map();
    if (!path) return out;
    const CLS = { n: "nn", v: "vb", vt: "vb", vi: "vb", a: "jj", adj: "jj", ad: "ab", adv: "ab", pron: "pn", prep: "pp", conj: "kn", int: "in", interj: "in", num: "rg" };
    host.readLines(path, line => {
        const k = line.indexOf(",");
        if (k <= 0) return;
        const w = line.slice(0, k).toLowerCase();
        if (!wanted.has(w) || out.has(w)) return;
        // (word,phonetic,definition,translation,…; a cell with commas in quotes)
        const cells = [];
        let cur = "", q = false;
        for (let i = 0; i < line.length && cells.length < 4; i++) {
            const ch = line[i];
            if (ch === '"') { if (q && line[i + 1] === '"') { cur += '"'; i++; } else q = !q; }
            else if (ch === "," && !q) { cells.push(cur); cur = ""; }
            else cur += ch;
        }
        const m = new Map();
        for (const l of (cells[3] || "").split("\\n")) {
            const x = /^([a-z]+)\.\s*(.*)$/.exec(l.trim());
            // (a phrase, "kick up a fuss", has no class: 大吵大鬧, 起鬨, 滋事)
            if (!x && w.indexOf(" ") > 0 && l.indexOf("网络") < 0) { m.set("*", unique((m.get("*") || []).concat(svShort(l.split(/[;；]/)[0])))); continue; }
            if (!x || !CLS[x[1]]) continue;
            const c = CLS[x[1]];
            m.set(c, unique((m.get(c) || []).concat(svShort(x[2]))));
        }
        if (m.size) out.set(w, m);
    });
    return out;
}

/// an English meaning as the word looked up: "climb (up)" → climb, "to pay" → pay
function svTerm(t) { return t.replace(/\([^)]*\)/g, "").trim().toLowerCase().replace(/^(to|a|an|the) /, "").trim(); }
/// a word's English meanings one by one, each once
function svTerms(all) { return unique(all.flatMap(x => x.replace(/\([^)]*\)/g, "").split(/[,;]\s*/)).map(svTerm).filter(x => x)); }

/// the Chinese each dictionary has for an English word: the Chinese Wiktionary (w), ECDICT (e), CC-CEDICT the other way
/// round (back; first: the ones that mean it first of all)
function svChineseOf(cls, t, d) {
    const ec = d.ec.get(t) || new Map();
    const w = ((d.wikt.get(t) || new Map()).get(cls) || []).map(d.trad), e = (ec.get(cls) || ec.get("*") || []).map(d.trad);
    // (CC-CEDICT the other way round: the commoner words first, 表情 before 情色)
    const f = x => 4 * Math.log10((d.freq.get(x[0]) || 0) + 1);
    const list = (d.idx.get((cls === "vb" ? "v:" : "n:") + t) || []).slice().sort((x, y) => (x[1] - f(x)) - (y[1] - f(y)));
    return { w, e, back: list.map(x => x[0]), first: new Set(list.filter(x => x[1] <= 1).map(x => x[0])) };
}

/// a word without its 的 (高興的, 高興: the same word)
function svStem(x) { return [...x].length > 2 ? x.replace(/的$/, "") : x; }

/// more Chinese words for the same English meanings (shown with 更多, and all of them found when searching). An
/// English word means several things (dog: 狗, 壞蛋), so only the words two dictionaries give, those that say it as
/// their first meaning, those for a whole phrase (cause trouble), and those with a character of a word that's
/// certain (打架, 打鬥); not rare ones, nor single characters hardly used alone
function svMore(cls, terms, have, d) {
    const split = have.flatMap(x => [x, ...x.replace(/[（(][^）)]*[）)]/g, "").split(/[、，,；;]/)]).filter(x => x);
    const seen = new Set(split.map(svStem));
    const freq = x => Math.max(d.freq.get(x) || 0, d.freq.get(svStem(x)) || 0);
    const usable = x => [...x].length <= 5 && !/^(使|被|把)./.test(x) && (!d.freq.size || freq(x) >= ([...x].length === 1 ? 20000 : 300));
    const sure = [], maybe = [];
    for (const t of terms.slice(0, 6)) {
        const { w, e, back, first } = svChineseOf(cls, t, d);
        const count = new Map();
        for (const l of [w, e, back]) for (const x of new Set(l.map(svStem))) count.set(x, (count.get(x) || 0) + 1);
        const a = [], b = [];
        for (const x of unique(w.concat(e, back))) {
            if (!usable(x)) continue;
            (count.get(svStem(x)) > 1 || first.has(x) || t.indexOf(" ") > 0 ? a : b).push(x);
        }
        // (the English word in its other classes, fight n. 爭吵 for a verb: only with a character in common)
        for (const m of [d.wikt.get(t), d.ec.get(t)]) if (m) for (const [c, l] of m) if (c !== cls) for (const x of l.map(d.trad)) if (usable(x) && b.indexOf(x) < 0) b.push(x);
        sure.push(a); maybe.push(b);
    }
    const out = [];
    const take = (l, ok) => {
        for (let i = 0; i < 12; i++) for (const p of l) {
            const x = p[i];
            if (x && !seen.has(svStem(x)) && out.length < 12 && ok(x)) { seen.add(svStem(x)); out.push(x); }
        }
    };
    take(sure, () => true);
    const chars = new Set(split.concat(out).join("").replace(/[的了人大小不上下一有（）、，]/g, ""));
    take(maybe, x => [...svStem(x)].some(c => chars.has(c)));
    return out;
}

/// the commonest words' Chinese, written for this app by hand: the dictionaries' first word for the English of these
/// was often another of its meanings (mamma "mummy": 木乃伊, kunna "can": 裝罐, låta "sound": 測深). One a line:
/// the word, ":" and its class in Folkets lexikon (none there: empty), a space, the Chinese.
/// (tools/build_swedish.py reads this list from here too)
const SV_OWN = `
den:article 那、那個
den:pn 它、那個
det: 它、那、這
det:pn 它、那、這
du:pn 你
en:rg 一
en:article 一個
en:pn 一個人、人們
en:ab 大約
och:kn 和、與、而且
ha:vb 有、擁有
vi:pn 我們
på:pp 在…上、在
på:ab 上去、開著
föra:vb 帶、運送、引導
han:pn 他
hon:pn 她
med:ab 也、一起
med:pp 和、跟、用
som:kn 像、作為
som:pn 那個…的（關係代名詞）
om:ab 再、重新
om:kn 如果、是否
om:pp 關於、（多久）之後
mig:pn 我
här:ab 這裡
dig: 你
så:ab 這樣、那麼、這麼
så:kn 所以
så:pn 這樣的話
kunna:vb 能、會、可以
kunna: 能、會、可以
kan: 能、會、可以
till:ab 再、另外
till:pp 到、給、對
men:kn 但是
ska:vb 將要、應該、要
ni:pn 你們、您
av:ab 掉、下來、關掉
av:pp 由、被、…的
vilja:vb 想要、願意
ja:in 是、對
nu:ab 現在
nej:in 不、不是
hur:ab 怎麼、多麼
min:pn 我的
mitt: 我的
måste:nn 必須、非做不可的事
måste:vb 必須、得、一定要
honom: 他
göra:vb 做、使
då:ab 那時、那麼
då:kn 當…的時候、因為
kom: 來了
få:vb 得到、可以、讓
man:pn 人、人們、一個人
man:nn 男人、丈夫
oss:pn 我們
ut:ab 出去、往外
ta:vb 拿、取、花（時間）
er:pn 你們、你們的
okej:in 好、可以
eller:kn 或者、還是
hade: 有（過去式）
från: 從
från:pp 從、來自
dem: 他們
dom: 他們
all:pn 所有的、全部
tro:vb 相信、認為
sig:pn 自己
allt: 一切、全部
allt:ab 越來越
henne: 她
upp:ab 上去、起來
sa: 說了
ingen:pn 沒有人、沒有
tack:nn 謝謝
gå:vb 走、去、行得通
in:ab 進去、進來
få:jj 很少、少數
se:vb 看、看見
hej:in 你好、嗨
lite:ab 一點、有點
inget: 沒有、什麼都沒有
bli:vb 變成、成為
hans: 他的
sen: 然後、後來
sen:jj 晚的、遲的
gjorde: 做了
nån:pn 某人、有人
tillbaka:ab 回來、回去
mer:jj 更多
mer:ab 更、再
någon:pn 某人、有人、任何人
något: 某事、什麼、一些
något:ab 有點
över:ab 剩下、結束、過去
över:pp 在…上方、超過、越過
fick: 得到了、可以（過去式）
ditt: 你的
ge:vb 給
väl:ab 吧、好好地
äta:vb 吃
nog:ab 大概、足夠
fan:nn 該死、魔鬼、粉絲
kunde: 能、可以（過去式）
mamma:nn 媽媽
pappa:nn 爸爸
mor:nn 母親
far:nn 父親
mormor:nn 外婆
morfar:nn 外公
farmor:nn 奶奶
farfar:nn 爺爺
moster:nn 阿姨（媽媽的姊妹）
faster:nn 姑姑（爸爸的姊妹）
morbror:nn 舅舅
farbror:nn 叔叔、伯伯
syster:nn 姊妹
bror:nn 兄弟
varit: 是、在（完成式）
ner: 下去、往下
ville: 想要（過去式）
vänta:vb 等、等待
mot:pp 朝、對、反對
borde: 應該
böra:vb 應該
känna:vb 感覺、認識
rät:jj 直的
vid:jj 寬闊的
vid:pp 在…旁邊、在（時間）
några: 一些、幾個
hit:ab 到這裡來
prata:vb 說話、聊天
låta:vb 讓、聽起來
denna:pn 這個
detta: 這個
gjort: 做了（完成式）
blev: 變成了、成為了
bliver: 變成、成為
själv:jj 自己
tog: 拿了、花了（時間）
alltid:ab 總是、一直
vår:pn 我們的
vår:nn 春天
hem:ab 回家
hem:nn 家
dag:nn 天、白天
liv:nn 生命、生活
mena:vb 意思是、認為
verkligen:ab 真的
viss:jj 某個、確定的
va: 什麼、是吧
sin:pn 自己的
sitt: 自己的
tid:nn 時間
gick: 走了、去了
sätt:nn 方式、方法
sätta:vb 放、設置
berätta:vb 告訴、講述
tre:rg 三
många:pn 很多、許多
mången:jj 很多、許多
folk:nn 人們、人民
sluta:vb 停止、結束、別再
precis:jj 精確的
precis:ab 正好、沒錯、剛剛
titta:vb 看
innan:ab 之前
innan:kn 在…之前
innan:pp 在…之前
visste: 知道（過去式）
gilla:vb 喜歡
bättre:jj 更好的
under:pp 在…下面、在…期間
under:nn 奇蹟
förlåta:vb 原諒
förlåt:in 對不起
gång:nn 次、一次、走道
hand:nn 手
händer: 手（複數）、發生
hända:vb 發生
just:ab 正好、剛剛
just: 正好、剛剛
tycka:vb 覺得、認為
första:rg 第一
länge:ab 很久
hör:vb 聽到
höra:vb 聽到、聽說
sett: 看過（完成式）
snäll:jj 好心的、親切的、乖
sak:nn 東西、事情
hitta:vb 找到
fortfarande:ab 仍然、還
peng:nn 錢、硬幣
pengar:nn 錢
god:jj 好的、好吃的
samma:pn 同樣的
ursäkta:vb 原諒、不好意思
vilken:pn 哪個、多麼
vilka: 哪些
vilket:hp 哪個
borta:ab 不在、離開了
må:vb 感覺（身體）、願
mår:vb 感覺（身體）
ur:ab 出來
ur:pp 從…出來
ur:nn 鐘、錶
problem:nn 問題
stanna:vb 停下、留下
försöka:vb 試著、嘗試
fara:vb 去、前往
längre: 更長、更久、（不）再
jävla: 該死的、他媽的
helvete:nn 地獄、該死
väldig:jj 巨大的
väldigt:ab 非常
mycket:ab 很、非常
dit:ab 到那裡
där:ab 那裡
fått: 得到了、收到了
snar:jj 即將的、快的
snart:ab 很快、不久
ute:ab 在外面
köra:vb 開車
deras: 他們的
dess: 它的
verka:vb 似乎、看起來
tro:nn 信仰、信念
jo:in 不，是的（反駁否定的問句）
varje:pn 每個
fram:ab 向前、到達
träffa:vb 見面、遇到、打中
sedan:ab 然後、後來
sedan:kn 自從
sedan:pp 自從
därför:ab 所以、因此
åka:vb 去、搭（車）
vis:jj 有智慧的
lämna:vb 離開、留下、交
genom:pp 通過、透過
gav: 給了
härifrån:ab 從這裡
jobb:nn 工作
stor:jj 大的
annat: 別的、另一個
annan:pn 別的、另一個
minnas:vb 記得
ihop:ab 一起
del:nn 部分
nästa:jj 下一個
fem:rg 五
sex:rg 六
sju:rg 七
ny:jj 新的
människa:nn 人、人類
bil:nn 車、汽車
riktig:jj 真正的、正確的
riktigt:ab 真的、非常
tills:kn 直到
tills:pp 直到
polis:nn 警察
ändå:ab 還是、反正
sagt: 說過（完成式）
sann:jj 真的
fast:jj 固定的、堅固的
fast:kn 雖然、不過
faktisk:jj 實際的
faktiskt:ab 其實、事實上
skita:vb 拉屎、不在乎
rund:jj 圓的
blivit: 變成了（完成式）
klar:jj 清楚的、完成的、準備好的
klart: 當然、清楚
dog: 死了
dö:vb 死
dra:vb 拉、離開
kul:jj 好玩的、有趣的
män: 男人（複數）
gärna:ab 樂意、很想
annars:ab 否則、不然
haft: 有過（完成式）
sån:pn 這樣的
sådan:pn 這樣的
inne:ab 在裡面
lik:jj 像、相似的
lägga:vb 放、平放
hämta:vb 去拿、去接
jobba:vb 工作
båda:pn 兩個都
tur:nn 運氣、輪到、旅行
svår:jj 難的、嚴重的
lugn:jj 平靜的
lugnt: 平靜、沒事
spela:vb 玩、演奏、播放
kännas:vb 感覺起來
älskling:nn 親愛的、寶貝
älska:vb 愛
öppen:jj 開著的、開放的
släppa:vb 放開
hus:nn 房子
lilla: 小的
be:vb 請求、祈禱
röra:vb 碰、動
ibland:ab 有時候
heller:ab 也不
fort:ab 很快
glad:jj 高興的、開心的
gått: 走了、過去了（完成式）
mellan:pp 在…之間
nära:jj 近的、親近的
nära:ab 差點、接近
nära:pp 靠近
vore: 是（假設）、會是
igenom:ab 穿過、從頭到尾
fler:jj 更多的
kände: 感覺到、認識（過去式）
bry:vb 在乎（bry sig om）
bryr: 在乎（bryr sig om）
kille:nn 男生、小伙子
bo:vb 住、居住
bo:nn 巢、窩
fanns: 有、存在（過去式）
finnas:vb 有、存在
ännu:ab 還、仍然、更
trevlig:jj 愉快的、友善的
vilja: 想要
vilja:nn 意志
gott: 好、好吃
gott:nn 好吃的東西
bäst:jj 最好的
chans:nn 機會
varandra:pn 互相、彼此
handla:vb 買東西、行動、關於
natt:nn 夜晚
rum:nn 房間
gammal:jj 老的、舊的
ihåg:ab 記得（komma ihåg）
reda:vb 整理、弄清楚
bakom:pp 在…後面
bakom:ab 在後面
fara:nn 危險
dessa: 這些
par:nn 一對、幾個、情侶
bad: 請求了
bad:nn 洗澡、游泳
alls:ab 完全（不）
egen:jj 自己的
oroa:vb 使擔心
mat:nn 食物、飯
vapen:nn 武器
skull:nn 緣故（för … skull 為了…）
idé:nn 主意、想法
ställe:nn 地方
anta:vb 假設、接受
tagit: 拿了（完成式）
vadå: 什麼、怎麼
jaså:in 是嗎、原來如此
ganska:ab 相當、蠻
följa:vb 跟著、遵守
klocka:nn 鐘、錶、鈴
klockan:nn 幾點、鐘
tidigare: 之前、更早
räcka:vb 足夠、遞
fin:jj 漂亮的、好的
förut:ab 以前、之前
självklar:jj 理所當然的
självklart: 當然
skolan: 學校
skola:nn 學校
iväg:ab 離開、走掉
leta:vb 找、尋找
direkt:jj 直接的
direkt:ab 直接、馬上
utanför:ab 在外面
utanför:pp 在…外面
lär:vb 據說、學
lära:vb 教、學
stoppa:vb 阻止、停住、塞
ben:nn 腿、骨頭
undan:ab 讓開、離開
plan:nn 計劃、飛機、場地
rolig:jj 好玩的、好笑的
flytta:vb 移動、搬家
val:nn 選擇、選舉、鯨魚
skicka:vb 寄、送、傳
förälder:nn 父母（其中一個）
före:pp 在…之前
lita:vb 信任（lita på）
skynda:vb 趕快
alltså:ab 所以、也就是說
uppe:ab 在上面、起床了
ont:jj 痛、不好的
huvud:nn 頭
ursäkt:nn 道歉、藉口
glömma:vb 忘記
medan:kn 當…的時候、而
betala:vb 付錢
herr:nn 先生
fru:nn 太太、妻子
nere:ab 在下面
nere:jj 情緒低落的
igår:ab 昨天
kapten:nn 隊長、船長
roll:nn 角色
arg:jj 生氣的
lugn:nn 平靜
viktig:jj 重要的
sida:nn 邊、面、頁
tjej:nn 女生、女孩
fortsätta:vb 繼續
vacker:jj 美麗的
kompis:nn 朋友、同伴
inom:pp 在…以內
idiot:nn 白痴
full:jj 滿的、喝醉的
jaha: 哦、是喔
tyvärr:ab 可惜、很遺憾
nummer:nn 號碼、數字
mindre:jj 較小的
mindre:ab 較少
enligt:pp 根據
undra:vb 想知道、納悶
titt:nn 看一眼
konstig:jj 奇怪的
OK:in 好、可以
typ:nn 類型
misstag:nn 錯誤
grund:nn 基礎、原因
skydda:vb 保護
absolut:ab 當然、絕對
förklara:vb 解釋、說明
lät: 聽起來、讓（過去式）
svara:vb 回答
nå:vb 到達、達到
nå:in 那麼、好啦
nånsin: 曾經、從來
någonsin:ab 曾經、從來
möjligt: 可能
varsågod:in 請、不客氣
skjuta:vb 射擊、推
sköta:vb 照顧、處理
kort:jj 短的
kort:nn 卡片
person:nn 人
hård:jj 硬的、嚴厲的
höll: 拿著、握住（過去式）
hålla:vb 拿著、握住、保持
otrolig:jj 難以置信的
otroligt: 難以置信、非常
allihop: 大家、全部
tom:jj 空的
skyldig:jj 有罪的、欠（錢）的
träffas:vb 見面
exakt:ab 正是、完全正確
tillräcklig:jj 足夠的
värre:ab 更糟
värre:jj 更糟的
egentligen:ab 其實、到底
fungera:vb 運作、行得通
sakna:vb 想念、缺少
större: 更大的
massa:nn 一大堆、質量
slog: 打了
små:jj 小的（複數）
bruka:vb 通常會、習慣
förrän:kn （直到…）才
trött:jj 累的
grabb:nn 小伙子、男孩
miljon:nn 百萬
förra:jj 上一個、前任的
kär:jj 戀愛中的、親愛的
käft:nn 嘴、嘴巴（粗話）
hälsa:nn 健康
hälsa:vb 打招呼、問候
hemsk:jj 可怕的
hemskt:ab 非常、可怕地
aning:nn 概念、預感
dum:jj 笨的
skada:nn 傷、損害
skada:vb 傷害、弄傷
bevis:nn 證據、證明
barn:nn 孩子、小孩
flicka:nn 女孩
pojke:nn 男孩
hund:nn 狗
katt:nn 貓
leka:vb 玩
säga:vb 說
veta:vb 知道
komma:vb 來
vara:vb 是、在
var: 是、在（過去式）
var:ab 哪裡
vad:pn 什麼
vem:pn 誰
varför:ab 為什麼
när:ab 什麼時候
när:kn 當…的時候
inte:ab 不、沒有
bara:ab 只、只是
också:ab 也
aldrig:ab 從來不
kanske:ab 也許、可能
för:pp 為了、對
för:ab 太
för:kn 因為
att:kn （說明的子句）
att:ie （接不定式）
jag:pn 我
utan:pp 沒有、不用
utan:kn 而是
eftersom:kn 因為
redan:ab 已經
igen:ab 再、又
hjälpa:vb 幫助
hjälp:nn 幫助、救命
tänka:vb 想、打算
bra:jj 好的
bra:ab 很好
dålig:jj 不好的、壞的
liten:jj 小的
hel:jj 整個的
vän:nn 朋友
år:nn 年
öga:nn 眼睛
springa:vb 跑
sova:vb 睡覺
dricka:vb 喝
köpa:vb 買
skulle: 會、應該（過去式）
vill: 想要
min:nn 表情
andra: 別的、第二
såg: 看到了
vad:ab 多麼、什麼
vad:nn 小腿、打賭
vart: 去哪裡
vart:ab 去哪裡
ju:ab 嘛、當然（你也知道）
alla: 所有人、全部
nåt: 某事、什麼
mitt:nn 中間
inga: 沒有
hemma:ab 在家
ens:ab 甚至（inte ens 連…都不）
betyda:vb 意思是、代表
sedd: 看過（完成式）
klara:vb 應付得了、辦到
idag: 今天
mina:nn 地雷、表情
din:pn 你的
ledsen:jj 難過的、抱歉的
ett: 一、一個
vara: 是、在
mycket:jj 很多
nya:jj 新的
förstå:vb 懂、理解
hoppas:vb 希望
hoppa:vb 跳
trycka:vb 按、壓
tryck:nn 壓力
lek:nn 遊戲
håll:nn 方向、距離
kasta:vb 丟、扔
boll:nn 球
heta:vb 叫（名字）
visst: 當然、沒錯
visst:ab 當然、沒錯
rätt:ab 相當、正確地
rätt:nn 權利、菜（一道）
säker:jj 確定的、安全的
säkert:ab 一定、肯定
bort: 離開、走開
bort:ab 離開、走開
kvar:ab 還在、剩下
kolla:vb 看看、檢查
vän:jj 可愛的
illa:ab 不好、嚴重地
helst: 最好、最想
låt:nn 歌
fråga:nn 問題
fråga:vb 問
ligga:vb 躺、位於
stå:vb 站
sitta:vb 坐
visa:vb 給…看、顯示
hos:pp 在…家、在（某人）那裡
tag:nn 一會兒、抓住
dom:nn 判決
era:nn 時代
åt:pp 給、為
än:kn 比
än:ab 還、仍然
`;

/// the Chinese of a word's English meanings, one meaning after another: from the Chinese Wiktionary's English words;
/// a meaning it doesn't have, from ECDICT; and one neither has, from CC-CEDICT the other way round. One English word
/// often means several things (dog: 狗, 壞蛋), so after a dictionary's first word come only those another of them
/// gives too.
function svTranslate(cls, terms, have, d) {
    const out = [];
    const same = x => have.concat(out).some(y => y === x || y.indexOf(x) >= 0 || (x.indexOf(y) >= 0 && [...y].length > 1));
    const per = terms.length === 1 ? 3 : terms.length === 2 ? 2 : 1;
    for (const t of terms.slice(0, 5)) {
        const { w, e, back } = svChineseOf(cls, t, d);
        const main = w.length ? w : e, other = new Set((w.length ? e : []).concat(back).map(svStem));
        let got = main.filter((x, i) => i === 0 || other.has(svStem(x)));
        // (the first one checked too: one that nobody else gives, after one that others do)
        if (got.length > 1 && !other.has(svStem(got[0])) && !w.length) got = got.slice(1).concat(got[0]);
        if (!got.length && d.idx.size) got = svGuessChinese(d.idx, cls, [t], d.freq);
        let n = 0;
        for (const x of got) if (n < per && !same(x)) { out.push(x); n++; }
    }
    return out;
}

/// how common each 華語 word is (rime-essay): word → count
function svEssay(path) {
    const out = new Map();
    if (!path) return out;
    host.readLines(path, l => { const p = l.replace(/\r$/, "").split("\t"); if (p.length === 2) out.set(p[0], parseInt(p[1], 10) || 0); });
    return out;
}

/// (with rime-essay: only words used at least 1000 times there, the more common the better)
function svGuessChinese(idx, cls, terms, freq) {
    const got = [];
    for (const t0 of terms.flatMap(x => x.split(/,\s*/)).slice(0, 2)) {
        const t = t0.replace(/\([^)]*\)/g, "").trim().toLowerCase().replace(/^(to|a|an|the) /, "");
        if (!t) continue;
        let list = idx.get((cls === "vb" ? "v:" : "n:") + t) || [];
        if (freq.size) list = list.filter(x => (freq.get(x[0]) || 0) >= 1000);
        const key = x => x[1] - 4 * Math.log10((freq.get(x[0]) || 0) + 1);
        list = list.slice().sort((x, y) => key(x) - key(y));
        for (const [w] of list.slice(0, 2)) if (got.indexOf(w) < 0) got.push(w);
    }
    return got.slice(0, 3);
}

/// 華語 → English (CC-CEDICT), for looking Swedish words up in Chinese through the English: the 華語 words used at
/// least 300 times in rime-essay (正體 and 簡體), each with its first English meanings
function svChineseEnglish(path, freq) {
    const out = {};
    if (!path || !freq.size) return out;
    host.readLines(path, line0 => {
        const line = line0.replace(/\r$/, "");
        if (!line || line[0] === "#") return;
        const m = /^(\S+) (\S+) \[[^\]]*\] \/(.*)\/$/.exec(line);
        if (!m || (freq.get(m[1]) || 0) < 300) return;
        const en = [];
        for (const d0 of m[3].split("/")) {
            const d = d0.replace(/\([^)]*\)/g, "").trim();
            if (!d || /^(surname|variant of|old variant|see |used in|abbr|cl:|erhua|japanese|taiwan pr|also pr|classifier)/i.test(d)) continue;
            for (const p of d.split(/;\s*/)) { const t = p.trim(); if (t && en.indexOf(t) < 0) en.push(t); }
        }
        if (!en.length) return;
        // (a word read several ways: its meanings put together, the first line's first)
        for (const w of [m[1], m[2]]) {
            const have = out[w] ? out[w].split("; ") : [];
            for (const t of en) if (have.length < 4 && have.indexOf(t) < 0) have.push(t);
            out[w] = have.join("; ");
        }
    });
    return out;
}

function buildSwedish(a) {
    host.progress(0.05, "讀 Folkets lexikon…");
    const path = a.folkets || a.folkets2;
    if (!path) throw new Error("Folkets lexikon wasn't downloaded");
    const xml = host.readText(path);
    const words = svWords(xml);
    host.log("Folkets lexikon: " + words.length + " words");
    // how common: the rank of the word (or of its most common form)
    const rank = new Map();
    if (a.freq) {
        let i = 0;
        host.readLines(a.freq, l => { const w = l.split(" ")[0]; if (w && !rank.has(w)) rank.set(w, ++i); });
    }
    host.progress(0.3, "找詞素…");
    svMorphemes.freq = rank;
    const morph = svMorphemes(words);
    host.progress(0.5, "常用詞…");
    host.progress(0.6, "中文意思…");
    const zh = svChinese(a.zhwikt);
    host.log("Chinese meanings: " + zh.size + " words");
    const enZh = svEnglishIndex(a.cedict);
    const essay = enZh.size ? svEssay(a.essay) : new Map();
    // (the Chinese of the English meanings: which English words are needed first)
    const wanted = new Set(words.flatMap(w => svTerms(w.tr)));
    const tr = { wikt: svWiktEnglish(a.zhwikten), ec: svEcdict(a.ecdict, wanted), idx: enZh, freq: essay, trad: traditionalWith(a.cedict) };
    host.log("English → Chinese: Wiktionary " + tr.wikt.size + ", ECDICT " + tr.ec.size + " words");
    host.progress(0.8, "整理…");
    // one entry for each word and class: its <word>s are its meanings
    const groups = new Map(), order = [];
    for (const w of words) {
        if (w.cls === "prefix" || w.cls === "suffix") continue;
        const h = w.value.replace(/\|/g, "");
        const id = h + "\t" + w.cls;
        if (!groups.has(id)) { groups.set(id, []); order.push(id); }
        groups.get(id).push(w);
    }
    const hand = new Map(SV_OWN.trim().split("\n").map(l => { const i = l.indexOf(" "); return [l.slice(0, i).replace(":", "\t"), l.slice(i + 1).split("、")]; }));
    const entries = [];
    const keys = new Set();
    for (const id of order) {
        const ws = groups.get(id);
        const h = ws[0].value.replace(/\|/g, ""), cls = ws[0].cls, low = h.toLowerCase();
        let k = h + "\t瑞" + cls;
        while (keys.has(k)) k += "＊";
        keys.add(k);
        const d = [], all = [];
        for (const w of ws) {
            if (!w.tr.length && !w.def) continue;
            let t = w.tr.join("; ") || w.def;
            if (w.def && w.tr.length) t += " (" + w.def + ")";
            d.push([t, w.ex.slice(0, 4)]);
            for (const x of w.tr) if (all.indexOf(x) < 0) all.push(x);
        }
        if (!d.length) continue;
        // (a few "forms" in the data are the English word: left out)
        const inf = unique(ws.flatMap(w => w.inf)).filter(x => x !== h && all.indexOf(x) < 0);
        const ms = morph.get(low + "\t" + cls);
        const o = { k, h, s: ms ? ms.map(x => x[0] + ":" + x[1] + (x[2] && x[2] !== low ? ":" + x[2] : "")).join(" ") : "", d, n: all.join("; ") };
        if (SV_CLASS[cls]) o.w = [SV_CLASS[cls]];
        if (inf.length) o.m = inf.slice(0, 12);
        const syn = unique(ws.flatMap(w => w.syn)).filter(x => x !== h);
        if (syn.length) o.j = syn.slice(0, 8);
        // the Chinese meanings: the Chinese Wiktionary's of the Swedish word; then (marked ≈) the Chinese of its English
        // meanings, the ones not said yet; last, what's only a name (berg: 岩石, 山, 小山, then 姓氏)
        const z = zh.get(low);
        let own = [], names = [];
        if (z) {
            const real = Array.from(z.keys()).filter(c => c !== "pm");
            own = cls === "pm" ? z.get("pm") || [] : z.get(cls) || z.get("") || (real.length === 1 ? z.get(real[0]) : []);
            if (cls !== "pm") names = z.get("pm") || [];
        }
        const NAME = /^(一個|一个|常見的?|常见的?|瑞典的?|男性|女性)*(姓氏?|人名|名字|地名)$/;
        const saysName = /name/i.test(all.join(" "));
        own = unique(own.map(tr.trad));
        names = unique((saysName ? [] : own.filter(x => NAME.test(x))).concat(names.map(tr.trad)));
        own = own.filter(x => names.indexOf(x) < 0);
        // (as many as it has English meanings without a Chinese one)
        const terms = svTerms(all);
        const more = svTranslate(cls, terms, own, tr).slice(0, own.length ? Math.max(0, Math.min(terms.length, 5) - own.length) : 6);
        // (＋: more words for the same meanings, shown with 更多)
        const extra = names.length && cls === "pm" ? [] : svMore(cls, terms, own.concat(more, names), tr);
        if (!own.length && !more.length) more.push(...extra.splice(0, 2));
        // (written by hand: only that, and the other words for the same meanings with 更多)
        const mine = hand.get(h + "\t" + cls);
        if (mine) { own = mine; more.length = 0; names = []; for (let i = extra.length - 1; i >= 0; i--) if (mine.indexOf(extra[i]) >= 0) extra.splice(i, 1); }
        const jp = own.concat(more.map(x => "≈" + x), names.slice(0, 2), extra.map(x => "＋" + x));
        if (jp.length) o.jp = jp;
        // (the most common of the word and its forms)
        let r = rank.get(low) || 0;
        for (const f of inf) { const x = rank.get(f.toLowerCase()); if (x && (!r || x < r)) r = x; }
        o._r = r;
        entries.push(o);
    }
    // the common words first (by how common), then the rest in the dictionary's order
    const ranked = entries.filter(e => e._r > 0 && e._r <= 30000).sort((x, y) => x._r - y._r);
    const rest = entries.filter(e => !(e._r > 0 && e._r <= 30000));
    const GROUP = 500;
    ranked.forEach((e, i) => { e.x = e.y = Math.floor(i / GROUP) + 1; });
    const outEntries = ranked.concat(rest).map(e => { delete e._r; return e; });
    const head = { v: 9, lang: "sv", nc: ranked.length, c: [], tags: {} };
    const ce = svChineseEnglish(a.cedict, essay);
    if (Object.keys(ce).length) head.ce = ce;
    host.progress(0.95, "寫入…");
    host.writeText(a.out, dumps(head).slice(0, -1) + ',"e":[\n' + outEntries.map(dumps).join(",\n") + "\n]}");
    host.log("sv.json: " + outEntries.length + " entries, " + ranked.length + " common");
}
