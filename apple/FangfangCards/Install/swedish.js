// 瑞典語: Folkets lexikon (Swedish–English, KTH, CC BY-SA 2.5) → sv.json, with each word's morphemes (詞素) worked
// out here, how common the words are (FrequencyWords, OpenSubtitles 2018, CC BY-SA 4.0) and, when it can be had, the
// Chinese meanings from the Chinese Wiktionary (as extracted by kaikki.org, CC BY-SA). Downloaded and made on the
// device, like the other dictionaries.
//   buildSwedish({folkets: folkets_sv_en_public.xml, folkets2: (the same, from a copy on GitHub) | null,
//                 freq: sv_50k.txt | null, zhwikt: kaikki.org-dictionary-瑞典語.jsonl | null,
//                 svtable, zhtable: English Wiktionary's translation tables (en-sv-, en-cmn-enwiktionary.txt) | null,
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

/// a dictionary's Chinese explanation as its short words: "山，山脈（高的）" → 山, 山脈; none when it's a sentence
function svShort(t) {
    return t.replace(/[（(［\[【][^）)］\]】]*[）)］\]】]/g, "").split(/[，,；;、。／/]/).map(x => x.trim())
        .filter(x => x && [...x].length <= 6 && [...x].every(isHan) && !/的(複數|过去|過去|現在|现在|比較|比较|最高)/.test(x));
}

/// ECDICT's lines for the English words wanted (word,phonetic,definition,translation,…; a cell with commas in quotes)
function svCsv(path, wanted, each) {
    host.readLines(path, line => {
        const k = line.indexOf(",");
        if (k <= 0 || !wanted.has(line.slice(0, k).replace(/^"|"$/g, "").toLowerCase())) return;
        const cells = [];
        let cur = "", q = false;
        for (let i = 0; i < line.length && cells.length < 4; i++) {
            const ch = line[i];
            if (ch === '"') { if (q && line[i + 1] === '"') { cur += '"'; i++; } else q = !q; }
            else if (ch === "," && !q) { cells.push(cur); cur = ""; }
            else cur += ch;
        }
        each(cells);
    });
}

/// an English meaning as the word looked up: "climb (up)" → climb, "to pay" → pay
function svTerm(t) { return t.replace(/\([^)]*\)/g, "").trim().toLowerCase().replace(/^(to|a|an|the) /, "").trim(); }
/// a word's English meanings one by one, each once
function svTerms(all) { return unique(all.flatMap(x => x.replace(/\([^)]*\)/g, "").split(/[,;]\s*/)).map(svTerm).filter(x => x)); }

/// the Chinese each dictionary has for an English word: English Wiktionary's table (w), ECDICT (e), CC-CEDICT the other
/// way round (back; first: the ones that mean it first of all)
function svChineseOf(cls, t, d) {
    const ec = d.weigh.ec.get(t) || new Map();
    const w = Array.from((d.weigh.en.get(t + "\t" + cls) || new Map()).keys()), e = ec.get(cls) || ec.get("*") || [];
    // (CC-CEDICT the other way round: the commoner words first, 表情 before 情色)
    const f = x => 4 * Math.log10((d.freq.get(x[0]) || 0) + 1);
    const list = (d.weigh.back.get(t + "\t" + (cls === "vb")) || []).slice().sort((x, y) => (3 * x[1] - f(x)) - (3 * y[1] - f(y)));
    return { w, e, back: list.map(x => x[0]), first: new Set(list.filter(x => x[1] === 0).map(x => x[0])) };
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
        for (const m of [d.weigh.ec.get(t)]) if (m) for (const [c, l] of m) if (c !== cls) for (const x of l.map(d.trad)) if (usable(x) && b.indexOf(x) < 0) b.push(x);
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
hel:jj 整個的、完整的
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
kasta:vb 丟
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
jag:nn 自我
i:pp 在…裡、在
i:ab 進去
var:pn 每個
min:abbrev 分鐘
vara:nn 商品
UT:abbrev 居留證
bar:jj 光著的、裸露的
bara:kn 只要
får:nn 羊、綿羊
går:nn （i går 昨天）
behöva:vb 需要
efter:ab 後面、之後
efter:kn 在…之後
efter:pp 在…之後、在…後面
hela:nn 整瓶（酒）
såg:nn 鋸子
hit:nn 熱門歌曲
fel:jj 錯的
fel:ab 錯、弄錯
fel:nn 錯誤
döda:vb 殺死
helt:ab 完全
död:nn 死亡
enda:jj 唯一的
väga:vb 秤、重（多少）
vart:vb 變成了
vart:nn 哪裡
kväll:nn 晚上、傍晚
kör:nn 合唱團
först:ab 先、首先
slut:jj 結束了、用完了
slut:nn 結尾、結束
ingenting:pn 什麼都沒有
visa:nn 歌、民謠
sina:vb 乾涸、枯竭
rädd:jj 害怕的
sista:jj 最後的
även:ab 也、甚至
värld:nn 世界
skit:nn 屎、垃圾
minut:nn 分鐘
runt:ab 四處、繞著
runt:pp 圍繞
fall:nn 掉落、情況、案件
fyra:nn 四
nästan:ab 幾乎、差不多
ensam:jj 孤單的、一個人
inne:jj 流行的
lika:ab 一樣、同樣
lägg: 放（命令式）
redo:jj 準備好的
båda:vb 預示
svårt: 難、困難
emot:ab 迎著、反對
tillsammans:ab 一起
öppna:vb 打開
släpp: 放開（命令式）
senare: 後來、稍後
ringa:vb 打電話、響
ringa:jj 微小的
rör:nn 管子
ibland: 在…之中
ifrån: 從、離開
ifrån:ab 離開
igenom: 穿過、通過
fatta:vb 懂、抓住
slå:vb 打
timme:nn 小時
leva:vb 活著、生活
ord:nn 字、詞
dags:nn 是…的時候了
tyst:jj 安靜的
galen:jj 瘋狂的
stan: 城裡
ring:nn 戒指、圓圈
fint:nn 假動作
lätt:jj 簡單的、輕的
lätt:ab 輕鬆地、容易地
jack:nn 插座、插孔
lova:vb 答應、保證
flera:pn 好幾個
försök:nn 嘗試
mest:jj 最多的
mest:ab 最、大部分
sanning:nn 真相、實話
stämma:vb 沒錯、相符
killa:vb 搔癢
perfekt:nn 完成式
lära:nn 學說
hata:vb 恨、討厭
kalla:vb 叫、稱呼
vidare:ab 繼續、進一步
vidare:jj 進一步的
före:nn 路面（雪況）
gälla:vb 適用、關於
ond:jj 邪惡的、壞的
önska:vb 希望、祝願
sent: 晚、遲
kärlek:nn 愛、愛情
kall:jj 冷的
satt: 坐著（過去式）
satt:jj 矮胖的
tja:in 嗯、嗨
skriva:vb 寫
snabb:jj 快的
snabbt: 很快
gifta: 結婚
tänkt:jj 設想的
hjärta:nn 心、心臟
låg: 躺著、位於（過去式）
låg:jj 低的
välkommen:jj 受歡迎的
sköt: 開槍了、推了
lugna:vb 使…冷靜
hårt: 用力、努力
topp:nn 頂端
toppen:jj 太棒了
lycka:nn 幸福、好運
historia:nn 故事、歷史
skrev: 寫了
skrev:nn 胯部
stod: 站著（過去式）
stod:nn 雕像
fix:jj 固定的
fixa:vb 弄好、搞定
kropp:nn 身體
sjuk:jj 生病的
stick:nn 刺、叮咬
gift:nn 毒藥
dåligt:ab 不好、很糟
inför:pp 在…面前
middag:nn 晚餐、中午
oj:in 哎呀、哇
dess:ab 越…（ju … dess）
synd:nn 可惜、罪
förbi:ab 經過、過去
förbi:jj 累壞了、結束了
åtta:nn 八
order:nn 命令、訂單
någonting:pn 某事、什麼
igång:ab 開始、進行中
strax:ab 馬上、等一下
framföra:vb 表演、轉達
skall: 將要、應該
annorlunda:jj 不一樣的
annorlunda:ab 不一樣地
läge:nn 位置、情況
ofta:ab 常常
sam: 游泳（過去式）
dricka:nn 飲料
tjänst:nn 服務、幫忙、職務
chef:nn 老闆、主管
jord:nn 地球、泥土
början:nn 開始
la: 放了
olika:ab 不同地
arbete:nn 工作
resa:vb 旅行
skickad:jj 適合的
eget: 自己的
egna: 自己的
sticka:vb 走掉、刺、編織
råda:vb 建議、盛行
funka:vb 行得通、運作
tvungen:jj 被迫的、必須
krig:nn 戰爭
överallt:ab 到處
smart:jj 聰明的
herre:nn 先生、主人
beklaga:vb 遺憾、抱歉
ställa:vb 放、擺
allvar:nn 認真、嚴肅
svar:nn 答案、回答
slåss:vb 打架
LANDET: 鄉下
största: 最大的
förr:ab 以前
nånting: 某事、什麼
vinna:vb 贏
körde: 開了（車）
satte: 放了、設了
fantastisk:jj 很棒的
fantastiskt:ab 太棒了、非常
trots:nn 倔強、反抗
omkring:ab 四處、大約
omkring:pp 在…周圍
förlora:vb 輸、失去
information:nn 資訊
passa:vb 適合、小心、照顧
äntligen:ab 終於
stark:jj 強壯的
nånstans: 某個地方
skaffa:vb 弄到、取得
rätta:nn 法庭
rätta:vb 改正
allvarligt: 認真地、嚴重
röra:nn 混亂、一團糟
kallas: 被叫做
max:abbrev 最多
fart:nn 速度
istället: 代替、反而
rakt: 直直地
allting:pn 一切
gett: 給了（完成式）
fred:nn 和平
svart:jj 黑的
bära:vb 搬、抱、穿戴
lycklig:jj 幸福的、開心的
koll:nn 檢查、掌握
jösses:in 天啊
levande:jj 活的
arbeta:vb 工作
Pågår: 進行中
fallen:jj 有天分的
tacka:nn 母羊、金屬錠
tacka:vb 感謝
mördare:nn 殺人兇手
javisst:in 當然
beslut:nn 決定
flesta: 大多數
raring:nn 親愛的、小可愛
mark:nn 地面、土地
vänster:jj 左邊的
tidig:jj 早的
tidigt: 早、很早
vaken:jj 醒著的
film:nn 電影、影片
jättebra:jj 超棒的
snygg:jj 好看的、帥的
knappt:ab 幾乎不、勉強
sluten:jj 封閉的
försvann: 不見了、消失了
möte:nn 會議、見面
eld:nn 火
snacka:vb 聊天
underbar:jj 美妙的
känt: 感覺到、認識（完成式）
tredje:rg 第三
dam:nn 女士
bok:nn 書
djur:nn 動物
både:kn 既…又…
skön:jj 舒服的、美好的
ordna:vb 安排、整理
duktig:jj 能幹的、厲害的
dela:vb 分享、分開
delar: 部分（複數）
farligt: 危險
träff:nn 約會、命中
höger:nn 右邊
höger:jj 右邊的
spel:nn 遊戲
mål:nn 目標、進球、餐
låtsas om:vb 裝作知道
känsla:nn 感覺
ändra:vb 改變
led:nn 關節、路線
leda:vb 帶領、通往
sov: 睡了
sticka:nn 織針、木刺
hög:jj 高的
högt: 高、大聲
stopp:in 停
fullt: 滿滿地
stal: 偷了
ända:ab 一直（到）
ända:nn 屁股、末端
grej:nn 東西、事情
meter:nn 公尺
dröm:nn 夢
drömma:vb 做夢
sönder:jj 壞掉
hungrig:jj 餓的
o:abbrev 和
ljög: 說謊了
steg: 上升了
stiga:vb 上升、踏
förstöra:vb 弄壞、破壞
slags: 某種
fly:vb 逃跑
hellre: 寧願
uppdrag:nn 任務
speciellt: 特別、尤其
vackert: 很美
värd:jj 值得
skog:nn 森林
lösa:vb 解決
bild:nn 圖片、照片
sist:ab 最後
upptagen:jj 忙的
säkerhet:nn 安全
äkta:jj 真的、真正的
hette: 名叫（過去式）
drog: 拉了、離開了
drog:nn 毒品、藥物
lärd:jj 有學問的
hög:nn 一堆
varenda:pn 每一個
brott:nn 犯罪、斷裂
bar: 抱著、穿著（過去式）
byta:vb 換
valde: 選了
vann: 贏了
nick:nn 點頭
åk:nn 滑行（一趟）
orden:nn 勳章、騎士團
fröken:nn 小姐、老師
make:nn 丈夫
spår:nn 痕跡、軌道
stör:nn 鱘魚、竿子
störa:vb 打擾
hänga:vb 掛
ljus:jj 明亮的、淺色的
ljus:nn 光、蠟燭
hinna:vb 來得及
närmare:jj 更近的
närmare:ab 更靠近
förstått: 懂了（完成式）
velat: 想要（完成式）
vanlig:jj 普通的、平常的
vanligt: 平常、常見
drink:nn 飲料、調酒
detsamma:pn 一樣、你也是
överens:ab 意見一致
å:in 哦
å:pp 在
å:nn 小河
någonstans:ab 某個地方
akta:vb 小心、注意
ombord:ab 在船上、上船
själ:nn 靈魂
lägenhet:nn 公寓
försiktigt: 小心地
kontroll:nn 控制、檢查
utmärka:vb 突出、標示
uppskatta:vb 感激、欣賞、估計
gill:jj 有效的
tanke:nn 想法
bygga:vb 蓋、建造
dött: 死了（完成式）
liksom:ab 就是、好像
liksom:kn 就像
utom:pp 除了
sällskap:nn 陪伴、同伴
förresten:ab 對了、順便說
minst:jj 最小的
minst:ab 至少
unge:nn 小孩、幼獸
ren:jj 乾淨的、純的
rena:vb 淨化
tal:nn 演講、數字
stack: 走掉了、刺了
inse:vb 明白、意識到
kunnat: 能（完成式）
offer:nn 受害者、祭品
skepp:nn 船
lyckas:vb 成功
van:jj 習慣的
lista:nn 清單
ren:nn 馴鹿
hopp:nn 希望、跳躍
skapa:vb 創造
kyrka:nn 教堂
prova:vb 試試
bredvid:pp 在…旁邊
tecken:nn 記號、手勢
förstod: 懂了
äldre: 比較老的
insåg: 明白了
makt:nn 權力、力量
räkna:vb 數、計算
skäl:nn 理由
hemlighet:nn 祕密
båt:nn 船
sade: 說了
lag:nn 法律、隊伍
oavsett:pp 不管
kraft:nn 力量
bjuda:vb 請客、邀請
falla:vb 掉下、跌倒
föll: 掉下了、跌倒了
hav:nn 海
innebära:vb 意味著
stilla:jj 安靜的、不動的
stilla:ab 不動、靜靜地
stilla:vb 緩和、止住
tjäna:vb 賺（錢）、服務
bero:vb 取決於（bero på）
tråkig:jj 無聊的
kosta:vb 花（錢）
himmel:nn 天空、天堂
högre: 更高的、更大聲
hjälte:nn 英雄
antingen:kn 或者（antingen … eller）
djup:jj 深的
djupt:ab 很深
överraskning:nn 驚喜
våg:nn 波浪、秤
bit:nn 一塊、一段
bita:vb 咬
hamna:vb 落到、結果到了
tank:nn 油箱、坦克
tanka:vb 加油
upprörd:jj 生氣的、難過的
grupp:nn 團體、一組
engelsk:jj 英國的、英語的
engelska:nn 英語
förstås:ab 當然
band:vb 綁了
band:nn 樂團、帶子
binda:vb 綁
mening:nn 意思、句子
bryta:vb 折斷、打破
bröt: 折斷了、打破了
företag:nn 公司
fånga:vb 抓住
fånga:nn （ta till fånga 俘虜）
endast:ab 只
sprang: 跑了
blå:jj 藍色的
röd:jj 紅色的
tagen:jj 感動的
normalt:ab 通常
baby:nn 寶寶
laga:jj 合法的
laga:vb 煮（飯）、修理
vända:vb 轉身、翻
knulla:vb 性交（粗話）
monster:nn 怪物
led:jj 厭煩的、邪惡的
poäng:nn 分數、重點
hjärna:nn 大腦
varm:jj 溫暖的、熱的
ära:vb 尊敬
dar: 天（複數）
smärt:jj 苗條的
smärta:nn 疼痛
smärta:vb 使痛苦
rent:ab 簡直、乾淨地
lagd:jj 傾向於…的
lagt: 放了（完成式）
nåd:nn 恩典、慈悲
backa:vb 倒車、後退
springa:nn 縫隙
skrivit: 寫了（完成式）
definitivt:ab 絕對、肯定
papper:nn 紙
ordning:nn 秩序、順序
kämpa:vb 奮鬥、努力
samtidigt:ab 同時
använd: 用過的、使用（命令式）
ihjäl:ab （弄）死
ärligt: 老實說
tappa:vb 弄掉、掉
dyka:vb 潛水、跳水
dök: 潛入了、出現了
öde:jj 荒涼的
regel:nn 規則
pris:nn 價格、獎
kusin:nn 堂（表）兄弟姊妹
amerikansk:jj 美國的
knappast:ab 幾乎不
fann: 找到了
härlig:jj 美好的
hot:nn 威脅
hål:nn 洞
skjuten: 中槍的
häftig:jj 很酷的、激烈的
häftigt: 好酷
gäng:nn 一群、幫派
styrka:nn 力量
styrka:vb 證實
sko:vb 釘馬蹄鐵
framme:ab 到了、在前面
möta:vb 遇見、迎接
kört: 開過（完成式）、沒救了
jäkla: 該死的
slag:nn 打擊、種類、戰役
inblandad:jj 牽涉的
bila:vb 開車旅行
ordentlig:jj 整齊的、像樣的
ordentligt: 好好地
snabbare: 更快
vända:nn 一趟、轉彎
presentera:vb 介紹
regering:nn 政府
rik:jj 有錢的、豐富的
amerika:pm 美國、美洲
bestämd:jj 確定的、堅決的
bestämt:ab 堅決地
guld:nn 金、黃金
minne:nn 記憶、回憶
förhållande:nn 關係、情況
bett: 請求了（完成式）
bett:nn 咬、咬傷
stycke:nn 一塊、段落
slippa:vb 不必、免於
driva:vb 經營、漂流
frisk:jj 健康的
vägg:nn 牆壁
bröllop:nn 婚禮
ena:pn 其中一個
ena:vb 統一
hals:nn 脖子、喉嚨
city:nn 市中心
desto:ab 越…（ju … desto）
tand:nn 牙齒
tända:vb 點燃、開（燈）
färdig:jj 完成的、好了
kött:nn 肉
lov:nn 假期、許可
karl:nn 男人
levde: 活著（過去式）
tusan:in 該死
bak:ab 後面
bak:nn 屁股、烘焙
gifte:nn 婚姻
mobil:nn 手機
matt:jj 虛弱的、無光澤的
sålde: 賣了
mun:nn 嘴
strunta:vb 不管（strunta i）
fria:vb 求婚
rya:nn 長毛地毯
hantera:vb 處理
cool:jj 酷的
syssla:vb 忙於
tåg:nn 火車
skott:nn 槍聲、射門
umgås:vb 來往、相處
strid:jj 湍急的
strid:nn 戰鬥
strida:vb 戰鬥
medicin:nn 藥、醫學
noga:jj 仔細的
noga:ab 仔細地
vak:nn 冰洞
sakta:ab 慢慢地
sakta:vb 放慢
skola: 應該、將要
skola:vb 訓練
red: 騎了
rida:vb 騎（馬）
match:nn 比賽
fira:vb 慶祝
likna:vb 像
koppla:vb 連接、放鬆（koppla av）
text:nn 文字、歌詞
träda:vb 踏、走
trä:vb 穿（線）
bjöd: 請了、邀請了
helg:nn 週末
skrämma:vb 嚇
klä:vb 穿衣服、適合
flod:nn 河
anse:vb 認為
station:nn 車站
omedelbar:jj 立即的
omedelbart:ab 馬上
privat:jj 私人的
loss:ab 鬆開
taxi:nn 計程車
glada: 開心的
jobbig:jj 麻煩的、累人的
jobbigt: 很煩、累人
väska:nn 包包
halva:nn 一半
fars:nn 鬧劇
lura:vb 騙
synas:vb 看得見
vetat: 知道（完成式）
sheriff:nn 警長
bråttom:ab 趕時間
sötnos:nn 小可愛
hindra:vb 阻止
sådana: 這樣的
gråta:vb 哭
skalle:nn 頭、頭骨
present:nn 禮物
rom:nn 蘭姆酒、魚卵
Närmar: 靠近
mil:nn 十公里（瑞典哩）
bank:nn 銀行
skuld:nn 債、過錯
stöda:vb 支持
misstänkt:jj 可疑的、有嫌疑的
tillfälle:nn 機會、時機
nämna:vb 提到
jäklar: 可惡
ed:nn 誓言
samla:vb 收集、聚集
tillbaks:ab 回來、回去
troligen:ab 可能、大概
påminna:vb 提醒
kontakta:vb 聯絡
fötter: 腳（複數）
ifall:kn 如果、萬一
klass:nn 班級、等級
kuk:nn 陰莖（粗話）
drack: 喝了
don:nn 工具、用具
stång:nn 桿子
stänger: 關（stänga）
skär:jj 粉紅色的
skära:vb 切、割
vis:nn 方式
tuff:jj 酷的、強悍的
orka:vb 有力氣（做）
tyckas:vb 似乎
tillgång:nn 資產、使用權
hållit: 拿著、保持（完成式）
rädsla:nn 恐懼
duga:vb 夠好、可以
begär:nn 渴望
nöje:nn 樂趣、娛樂
mörk:jj 黑暗的
öppet: 開著、公開地
sådär:ab 還好、那樣
and:nn 鴨子
plocka:vb 摘、撿
lisa:nn 慰藉
föreställa:vb 想像、代表
majestät:nn 陛下
försvara:vb 保衛
styr:nn 控制
styra:vb 控制、駕駛
arm:jj 可憐的
hemlig:jj 祕密的
arbetet:nn 工作
domare:nn 裁判、法官
st:abbrev 個、件
smaka:vb 嚐、有…的味道
fälla:nn 陷阱
fälla:vb 弄倒、砍倒
stil:nn 風格
städa:vb 打掃
pass:nn 護照、班次
klient:nn 客戶
flög: 飛了
fokusera:vb 專注
tysta:vb 使安靜
drottning:nn 女王、王后
relation:nn 關係
el:abbrev 電
bröst:nn 胸、乳房
hann: 來得及（過去式）
sjuka:nn 病
rättvis:jj 公平的
spara:vb 存、節省
råk:nn 冰縫
råka:vb 碰巧、不小心
franska:nn 法語
packa:vb 打包
kniv:nn 刀子
fylla:vb 裝滿、滿（幾歲）
fylla:nn 酒醉
döende: 垂死的
källare:nn 地下室
skrika:vb 尖叫、大叫
mästare:nn 冠軍、大師
färg:nn 顏色、油漆
påstå:vb 聲稱
vilse:jj 迷路的
vakt:nn 警衛
valt: 選了（完成式）
operation:nn 手術、行動
mage:nn 肚子
märka:vb 注意到、標記
nått: 到達了（完成式）
alternativ:nn 選擇
tyska:nn 德語
vind:nn 風、閣樓
inuti:pp 在…裡面
still: 不動
bilderna: 圖片、照片
ryka:vb 冒煙
rykte:nn 謠言、名聲
röka:vb 抽菸
förbannad:jj 氣炸的、該死的
klänning:nn 洋裝
bråka:vb 吵架、鬧
kall:nn 天職
stig:nn 小路
tomt:nn 土地（一塊）
långsamt: 慢慢地
vitt:ab 廣泛地
skära:nn 鐮刀
m:abbrev 公尺
program:nn 節目、程式
legat: 躺著、位於（完成式）
scen:nn 舞台、場景
bud:nn 出價、訊息、快遞
slagit: 打了（完成式）
låda:nn 箱子、抽屜
snarare:ab 倒不如說、更確切地說
for: 去了（過去式）
syn:nn 視力、景象
rosa:jj 粉紅色的
paus:nn 休息、暫停
upptäcka:vb 發現
stryk:nn 挨打
stryka:vb 撫摸、熨、刪掉
lade: 放了
imponerande:jj 令人佩服的
druckit: 喝了（完成式）
uppför:pp 往上
uppföra:vb 表現、建造
söta:vb 加甜
gisslan:nn 人質
ligg:nn 性伴侶、一夜情
elva:nn 十一
vunnit: 贏了（完成式）
lust:nn 興致、想（做）
knäpp:jj 瘋瘋的、怪的
knäpp:nn 喀噠聲
knäppa:vb 扣上、按
press:nn 壓力、媒體
mera: 更多
tydlig:jj 清楚的
bög:nn 男同性戀（粗話）
rock:nn 大衣、搖滾
snut:nn 警察（俗）
ytterligare:ab 更進一步、再
ledig:jj 有空的、放假的
suttit: 坐著（完成式）
fruktansvärt: 可怕、非常
starkt: 強烈地
yngre: 更年輕的
svärd:nn 劍
totalt: 完全、總共
hörn:nn 角落
mirakel:nn 奇蹟
krossa:vb 壓碎、打碎
sur:jj 酸的、生氣的
längst: 最遠、最久
radio:nn 收音機、廣播
kvinnorna: 女人們
märke:nn 記號、牌子
favorit:nn 最愛
snygga:vb 整理打扮
labb:nn 實驗室
elak:jj 壞心的、惡劣的
rättvist: 公平
jävlas:vb 找碴
äcklig:jj 噁心的
undersöka:vb 調查、檢查
kula:nn 球、子彈
mänsklig:jj 人的、人性的
meddela:vb 通知
ende: 唯一的
glädje:nn 快樂、喜悅
humör:nn 心情
befinna:vb 處在（befinna sig）
linda:nn 襁褓
skämmas:vb 感到丟臉
flyg:nn 飛機、航空
utredning:nn 調查
räknas:vb 算數
ana:vb 預感、猜到
tapp:nn 塞子
detalj:nn 細節
besatt:jj 著迷的、被附身的
besätta:vb 佔領、填補
träna:vb 訓練、運動
skjuts:nn 搭便車、載一程
livs:nn 食品
kar:nn 浴缸
våran:pn 我們的
tålamod:nn 耐心
släkt:nn 親戚
gubbe:nn 老頭、老爺爺
rad:nn 排、行
tyskarna: 德國人
lysande:jj 發亮的、出色的
resultat:nn 結果
gräs:nn 草
sistone:nn 最近（på sistone）
verklighet:nn 現實
drag:nn 特徵、一口、（下棋）一步
ro:nn 平靜
ro:vb 划船
bråk:nn 吵架、麻煩
berg:nn 山
sinne:nn 感官、心
levt: 活過（完成式）
strunt:nn 廢話、垃圾
lida:vb 受苦
lider: 受苦
klok:jj 聰明的、有智慧的
kostym:nn 西裝、戲服
falsk:jj 假的
behandla:vb 對待、治療
godis:nn 糖果
sjö:nn 湖
anfall:nn 攻擊、發作
rymd:nn 太空
beroende:jj 上癮的、依賴的
beroende:nn 上癮、依賴
högst: 最高、最多
rysk:jj 俄羅斯的
ryska:nn 俄語
svek: 背叛了
svika:vb 背叛、讓人失望
staten:nn 國家、政府
delta:nn 三角洲
bröd:nn 麵包
dock:ab 不過、然而
lyft:nn 舉起、提升
lyfta:vb 舉起、起飛
försvunnen:jj 失蹤的
pinsam:jj 尷尬的
pinsamt: 好尷尬
frid:nn 平靜、安寧
prov:nn 考試、測試
sväng:nn 轉彎
svänga:vb 轉彎、搖擺
kommissarie:nn 警長
Internet:nn 網路
stämma:nn 聲音、聲部
trivas:vb 過得舒服自在
övertyga:vb 說服
tystnad:nn 安靜、沉默
het:jj 熱的
sprit:nn 酒精、烈酒
talang:nn 才華
driva:nn 雪堆
otrogen:jj 不忠的
filma:vb 拍片
ordförande:nn 主席
restaurang:nn 餐廳
kvarter:nn 街區
erbjudande:nn 提議、優惠
inre:jj 內部的
inre:nn 內心、內部
grät: 哭了
itu:ab 裂成兩半
skönhet:nn 美麗、美人
bas:nn 基礎、貝斯
seger:nn 勝利
syfte:nn 目的
ful:jj 醜的
rök: 抽菸（命令式）
rök:nn 煙
ex:abbrev 例、例如
bortom:pp 在…的那一邊
lyda:vb 聽話、服從
baksida:nn 背面
black:nn （en black om foten）累贅
paket:nn 包裹、一包
stulit: 偷了（完成式）
sorg:nn 悲傷、哀悼
schyst: 公平、夠意思
led: 受苦了
förhör:nn 審問
förhöra:vb 審問
skar: 切了、割了
sena:nn 筋、肌腱
avgöra:vb 決定
skaka:vb 搖、發抖
försvunnit: 不見了（完成式）
hyra:vb 租
enbart:ab 只、僅僅
examen:nn 考試、學位
trick:nn 把戲、訣竅
spränga:vb 炸
utföra:vb 執行、做
söner: 兒子（複數）
insida:nn 裡面、內側
svartsjuk:jj 吃醋的、嫉妒的
bränna:vb 燒
gård:nn 院子、農場
täcka:vb 蓋住
seriös:jj 認真的
frysa:vb 覺得冷、結冰、冷凍
nåväl:in 好吧
lur:nn 小睡、耳機、話筒
strålande:jj 燦爛的、極好的
oskuld:nn 處女（男）、清白
medveten:jj 意識到的
fantasi:nn 想像力、幻想
döma:vb 判決、評斷
såld:jj 賣掉的
sålt: 賣了（完成式）
stinka:vb 發臭
innehålla:vb 包含
föda:vb 生（小孩）
föda:nn 食物
slogs: 打架了、戰鬥了
höghet:nn 殿下、高貴
ställd:jj 不知所措的
fingra:vb 用手指摸弄
inbrott:nn 闖空門
dyr:jj 貴的
klippa:nn 岩石、懸崖
klippa:vb 剪
tyda:vb 解讀
g:abbrev 公克
ordnad:jj 整齊的
allra:ab （allra bäst 最最…）
foton:nn 照片
kliv:nn 大步
kliva:vb 跨、踏
hitåt:ab 往這邊
brutit: 折斷了、打破了（完成式）
däck:nn 甲板、輪胎
spelare:nn 選手、玩家
ost:nn 起司、乳酪
förälskad:jj 愛上的
vika:vb 摺
vikt:nn 重量
raka:vb 刮（鬍子）
raka:nn 耙子
katten:nn （för katten 該死）
linje:nn 線、路線
förbereda:vb 準備
natur:nn 大自然
arsel: 屁股（粗話）
arsle:nn 混蛋、屁股
jakt:nn 打獵、追捕
avsnitt:nn 一集、段落
läskig:jj 可怕的
läskigt: 好可怕
skum:jj 可疑的、昏暗的
grav:jj 嚴重的
björn:nn 熊
hurså:ab 為什麼這樣問
nacke:nn 後頸
mors:in 嗨
dåre:nn 瘋子
rån:nn 搶劫、威化餅
satsa:vb 下注、投入
bete:nn 誘餌
ström:nn 水流、電流
post:nn 郵件、郵局
ton:nn 音調、噸
ingå:vb 包含在內
imponerad: 佩服的
barnbarn:nn 孫子女
cell:nn 細胞、牢房
slänga:vb 丟
andras: 別人的
nä: 不
förtroende:nn 信任
kontanter:nn 現金
klättra:vb 爬
hiss:nn 電梯
tåla:vb 忍受
stilig:jj 帥氣的
grann:jj 華麗的
hinna:nn 薄膜
tjänare:in 嗨、你好
stått: 站著（完成式）
förstärkning:nn 增援、加強
sända:vb 播出、寄送
främling:nn 陌生人
hemifrån:ab 從家裡
ledtråd:nn 線索
orsaka:vb 造成
bäbis:nn 寶寶
längta:vb 想念、渴望
vild:jj 野生的、狂野的
blunda:vb 閉上眼睛
artikel:nn 文章、商品
tomte:nn 聖誕老人、小精靈
yta:nn 表面、面積
rymma:vb 逃走、容納
politik:nn 政治、政策
måla:vb 畫畫、塗油漆
torka:vb 擦乾、弄乾
ande:nn 精靈、靈魂
trasig:jj 壞掉的、破的
spänn:nn 克朗（俗）
spänna:vb 拉緊、扣上
ladda:vb 充電、裝彈
slita:vb 扯、努力工作
hall:nn 玄關、大廳
klädd: 穿著…的
vittna:vb 作證
dygn:nn 一天一夜（24小時）
sjutton:rg 十七
föremål:nn 物品
åter:ab 再次、回來
video:nn 影片、錄影機
japan:nn 日本人
jodå: 是啊、當然
spanska:nn 西班牙語
sorglig:jj 令人難過的
sorgligt: 很悲傷
främmande:jj 陌生的
gripen:jj 感動的、被捕的
förste: 第一個
tips:nn 建議、提示
pröva:vb 試試
skatt:nn 稅、寶藏、寶貝
sök:vb 找、搜尋（命令式）
kvart:nn 一刻鐘、四分之一
värst:ab 最糟
värst: 最糟的
stormen:nn 暴風雨
apa:nn 猴子
as:nn 死屍、混蛋
skilja:vb 分開、區別
skiljer sig: 不同、離婚
koppling:nn 連結、離合器
lokal:jj 當地的
lätta:vb 減輕、起飛
förhoppningsvis:ab 希望如此、但願
vakta:vb 看守
säsong:nn 季、季節
handling:nn 行動、劇情
norr:ab 在北邊
medel:nn 方法、藥劑、資金
fördel:nn 優點、好處
besvär:nn 麻煩
usel:jj 很爛的、糟糕的
inbjudan:nn 邀請
olja:vb 上油
beställa:vb 點（餐）、訂購
halvt: 一半、半
f:abbrev 出生於
söderut:ab 往南
norrut:ab 往北
rensa:vb 清理
maj:nn 五月
tillbringa:vb 度過（時間）
art:nn 種類、物種
mötas:vb 見面、相遇
dragit: 拉了、離開了（完成式）
Godmorgon: 早安
godnatt:nn 晚安
grann:nn 一點點
korkad:jj 笨的
rörelse:nn 動作、運動
bana:nn 跑道、軌道
närvarande:jj 在場的、目前的
bekymmer:nn 擔心、煩惱
knipa:nn 困境
knipa:vb 夾、捏
skoj:nn 好玩、玩笑
skoj:jj 好玩的
gråt:nn 哭聲
jättekul: 超好玩
tant:nn 阿姨、老太太
landa:vb 降落
fång:nn 一大把
fången: 被關的、囚犯
anmäla:vb 報案、報名
behandling:nn 治療、對待
bluff:nn 騙局、虛張聲勢
utför:ab 往下
bada:vb 游泳、洗澡
stöta:vb 撞、碰
beväpnad: 有武器的
fartyg:nn 船
avdelning:nn 部門
VD:abbrev 執行長
kamrat:nn 朋友、同伴
såra:vb 傷害
blåsa:nn 水泡、膀胱
blåsa:vb 吹、颳風
puss:nn 親一下
skrivbord:nn 書桌
Italien: 義大利
kina: 中國
kock:nn 廚師
tull:nn 海關
gunga:nn 鞦韆
montera:vb 組裝
ertappa:vb 當場抓到
syfta:vb 指的是、目的是
fortgå:vb 繼續
bet: 咬了
jour:nn 值班
finkänslig:jj 體貼的
spänner: 拉緊
livsfarlig:jj 有生命危險的
knuffas:vb 推擠
underlätta:vb 使…更容易
planet:nn 行星
bord:nn 桌子
kommission:nn 委員會、佣金
omvårdnad:nn 照顧、護理
soptipp:nn 垃圾場
förrätt:nn 前菜
bransch:nn 行業
föreståndare:nn 主管、負責人
gruppera:vb 分組
hävda:vb 聲稱、主張
enskild:jj 個別的、私人的
basera:vb 以…為基礎
baserad: 以…為基礎的
indikation:nn 跡象、指示
skolår:nn 學年
lätthet:nn 輕鬆、容易
motorstopp:nn （車）拋錨、熄火
vett:nn 理智、常識
mestadels:ab 大多、大部分
konventionell:jj 傳統的、常規的
återstå:vb 剩下、還有
återstod:nn 剩餘的部分
återstod: 剩下了
mums:in 好吃！
framförallt: 尤其、最重要的是
förarga:vb 惹惱
naturbegåvning:nn 天才、天生的人才
`;

// The Chinese of a Swedish word, chosen by weighing everything known about each candidate (the same as
// tools/sv_meanings.py; see there). Candidates: English Wiktionary's translation tables, where a Swedish and a Chinese
// word stand under the same MEANING of an English one (mummy "mother": mamma, 媽媽), and the Chinese of the word's
// English meanings in the same tables, in ECDICT and in CC-CEDICT the other way round. The weights were learned from
// 3,153 Swedish words whose Chinese people wrote in the Chinese Wiktionary.
const SV_WEIGHTS = {wsense: -0.2731, wsenseN: 0.8185, wfirst: 1.1715, en1: 0.0007, ec1: 1.0971, ecother: 0.5699, back1: 0.8087, nterm: 0.8528, nsrc: 0.4087, t1: 0.1624, tpos: 1.2704, freq: 0.5238, len1: -0.1097, len2: 0.1732, len34: -0.0868, long: -0.9355, onlyback: -1.0568, vb1: -0.0984, jj1: -0.9898, share: 2.7113};
const SV_POS = { n: "nn", v: "vb", adj: "jj", adv: "ab", prep: "pp", conj: "kn", interj: "in", pron: "pn", num: "rg", determiner: "pn",
    prop: "pm", article: "pn", "cardinal num": "rg", "ordinal num": "ro", particle: "ab" };
const SV_EC = { n: "nn", v: "vb", vt: "vb", vi: "vb", a: "jj", adj: "jj", ad: "ab", adv: "ab", prep: "pp", conj: "kn", pron: "pn",
    int: "in", num: "rg", art: "pn" };
const SV_ANY = ["", "pn", "rg", "ps", "hp", "article", "abbrev"];
const SV_HAN = /^[\u3400-\u9fff]+$/;
const SV_TW = { "爲": "為", "裏": "裡", "着": "著", "麪": "麵", "衆": "眾", "羣": "群", "啓": "啟", "牀": "床", "綫": "線", "鈎": "鉤", "喫": "吃" };
const svTw = x => Array.from(x).map(c => SV_TW[c] || c).join("");
const svNoNotes = x => x.replace(/[（(\[][^）)\]]*[）)\]]+/g, "");
function svTidy(x) {
    x = svTw(svNoNotes(x).replace(/^[ 。，、.…]+|[ 。，、.…]+$/g, ""));
    const c = Array.from(x);
    return c.length > 2 && (c[c.length - 1] === "的" || c[c.length - 1] === "地") ? c.slice(0, -1).join("") : x;
}
/// a word's English meanings one by one, each once
function svEnglish(n) {
    const out = [];
    // (notes in notes: the inner ones first)
    for (let u; (u = n.replace(/\([^()]*\)|\[[^\[\]]*\]/g, "")) !== n;) n = u;
    for (let x of n.split(/[,;]\s*/)) {
        x = x.trim().toLowerCase().replace(/^(to|a|an|the|be) /, "");
        if (x && out.indexOf(x) < 0) out.push(x);
    }
    return out;
}
function svTable(path, each) {
    if (!path) return;
    host.readLines(path, l => {
        l = l.replace(/\r$/, "");
        const c = l.indexOf(" :: ");
        if (l[0] === "#" || c < 0) return;
        const m = /^(.*?) \{([^}]*)\}\s*(.*)$/.exec(l.slice(0, c));
        if (!m) return;
        const p = m[2].split(",")[0].trim();
        each(m[1].toLowerCase(), SV_POS[p] || p, m[3].replace(/ SEE:.*/, "").trim(), l.slice(c + 4));
    });
}
function svWeigh(a, freq, trad, wanted) {
    const sense = new Map(), zh = new Map(), order = new Map(), en = new Map(), ec = new Map(), back = new Map();
    svTable(a.svtable, (w, p, g, b) => {
        for (let t of b.split(/,(?![^(\[]*[)\]])/)) {
            t = t.replace(/\{[^}]*\}|\([^)]*\)|\[[^\]]*\]|\/[^\/]*\//g, "").trim().toLowerCase();
            if (!t) continue;
            const l = sense.get(t) || []; sense.set(t, l);
            if (!l.some(x => x[0] === w && x[1] === p && x[2] === g)) l.push([w, p, g]);
        }
    });
    svTable(a.zhtable, (w, p, g, b) => {
        const out = [];
        for (let t of b.replace(/\/[^\/]*\/|\[[^\]]*\]|\([^)]*\)|\{[^}]*\}/g, "").split(/[,;]/)) {
            t = t.replace(/ /g, "");
            if (SV_HAN.test(t) && Array.from(t).length <= 6) { t = trad(t); if (out.indexOf(t) < 0) out.push(t); }
        }
        if (!out.length) return;
        zh.set(w + "\t" + p + "\t" + g, out);
        const k = w + "\t" + p, o = order.get(k) || [], d = en.get(k) || new Map();
        order.set(k, o); en.set(k, d);
        o.push(g);
        out.forEach((t, i) => { if (!d.has(t)) d.set(t, [o.length - 1, i]); });
    });
    if (a.ecdict) svCsv(a.ecdict, wanted, r => {
        const w = (r[0] || "").toLowerCase();
        if (!r[3]) return;
        const d = new Map();
        // ("[經] 保管箱", a trade's word: only when there's no other)
        const ls = r[3].replace(/\\n/g, "\n").split("\n"), main = ls.filter(l => l[0] !== "[");
        for (const l of main.length ? main : ls.map(x => x.replace(/^\[[^\]]*\]\s*/, ""))) {
            const m = /^\s*([a-z]+)\.\s*(.*)/.exec(l), c = m ? SV_EC[m[1]] || "*" : "*";
            for (let x of svNoNotes(m ? m[2] : l).split(/[、，,；;\/。]/)) {
                x = svTidy(x);
                if (!SV_HAN.test(x) || Array.from(x).length > 6) continue;
                x = trad(x);
                const o = d.get(c) || []; d.set(c, o);
                if (o.indexOf(x) < 0) o.push(x);
            }
        }
        // (admiral, not Admiral the name)
        if (d.size && (r[0] === w || !ec.has(w))) ec.set(w, d);
    });
    if (a.cedict) host.readLines(a.cedict, l => {
        const m = /^(\S+) (\S+) \[[^\]]*\] \/(.*)\//.exec(l);
        if (!m || l[0] === "#" || (freq.get(m[1]) || 0) < 50) return;
        m[3].split("/").forEach((g, i) => g.replace(/\([^)]*\)/g, "").split(/;\s*/).forEach((x, j) => {
            x = x.trim().toLowerCase();
            const v = x.startsWith("to ");
            x = x.replace(/^(to|a|an|the) /, "");
            if (!wanted.has(x) || /^(surname|variant|see )/.test(x)) return;
            const k = x + "\t" + v, o = back.get(k) || []; back.set(k, o);
            o.push([m[1], i + j]);
        }));
    });
    function candidates(h, cls, terms) {
        const T = new Set(terms), F = new Map(), src = new Map(), by = new Map();
        const add = (x, f, v, s, t, top) => {
            x = svTidy(x);
            if (!SV_HAN.test(x) || Array.from(x).length > 6) return;
            let d = F.get(x);
            if (!d) { d = {}; for (const k in SV_WEIGHTS) d[k] = 0; F.set(x, d); src.set(x, new Set()); by.set(x, new Set()); }
            d[f] = top ? Math.max(d[f], v) : d[f] + v;
            src.get(x).add(s);
            if (t != null) by.get(x).add(t);
        };
        for (const [ew, p, g] of sense.get(h.toLowerCase()) || []) {
            const z = zh.get(ew + "\t" + p + "\t" + g);
            if (!z || !(p === cls || (SV_ANY.includes(cls) && p !== "nn" && p !== "vb") || (cls === "pm" && p === "nn"))) continue;
            const w = T.has(ew) ? 1 : 0.35, rk = order.get(ew + "\t" + p).indexOf(g);
            z.forEach((x, i) => {
                add(x, "wsense", w / (1 + 0.3 * i), "w", T.has(ew) ? ew : null);
                add(x, "wsenseN", 1, "w");
                add(x, "wfirst", w / (1 + rk + i), "w", null, true);
            });
        }
        const some = terms.slice(0, 6);
        some.forEach((t, i) => {
            const dec = 1 / (1 + i);
            const z = en.get(t + "\t" + cls) || (cls === "" || cls === "pm" ? en.get(t + "\tnn") : null);
            if (z) for (const [x, [r, j]] of z) add(x, "en1", dec / (1 + r + 0.3 * j), "e", t);
            const d = ec.get(t) || new Map(), own = d.get(cls);
            (own || d.get("*") || []).slice(0, 12).forEach((x, j) => add(x, own ? "ec1" : "ecother", dec / (1 + j), "c", t));
            if (!own) for (const l of d.values()) l.slice(0, 4).forEach((x, j) => add(x, "ecother", 0.5 * dec / (1 + j), "c", t));
            for (const [x, j] of back.get(t + "\t" + (cls === "vb")) || []) add(x, "back1", dec / (1 + j), "b", t);
        });
        const xs = Array.from(F.keys()), chars = new Map(xs.map(x => [x, new Set(x)]));
        const all = xs.reduce((n, x) => n + src.get(x).size, 0), tot = Math.max(1, some.length);
        for (const x of xs) {
            const f = F.get(x), n = Array.from(x).length, b = by.get(x), s = src.get(x);
            f.nterm = b.size / tot; f.nsrc = s.size;
            f.t1 = terms.length && b.has(terms[0]) ? 1 : 0;
            const at = terms.findIndex(t => b.has(t));
            f.tpos = (at < 0 ? 6 : at) / 6;
            f.freq = Math.log10((freq.get(x) || 0) + (cls === "jj" ? freq.get(x + "的") || 0 : 0) + 1);
            f.len1 = +(n === 1); f.len2 = +(n === 2); f.len34 = +(n === 3 || n === 4); f.long = +(n > 4);
            f.onlyback = +(s.size === 1 && s.has("b"));
            f.vb1 = +(cls === "vb" && n === 1); f.jj1 = +(cls === "jj" && n === 1);
            let sh = 0;
            for (const y of xs) if (y !== x && Array.from(chars.get(x)).some(c => chars.get(y).has(c))) sh += src.get(y).size;
            f.share = sh / Math.max(1, all - s.size);
        }
        return F;
    }
    /// its Chinese, the likeliest first: only the ones about as likely as the first
    function best(h, cls, terms, most) {
        const l = Array.from(candidates(h, cls, terms)).map(([x, f], i) => { let v = 0; for (const k in SV_WEIGHTS) v += SV_WEIGHTS[k] * f[k]; return [v, i, x]; });
        l.sort((p, q) => q[0] - p[0] || p[1] - q[1]);
        return l.filter(x => x[0] >= l[0][0] - 1.6).slice(0, most || 3).map(x => x[2]);
    }
    return { best, en, ec, back };
}

/// how common each 華語 word is (rime-essay): word → count
function svEssay(path) {
    const out = new Map();
    if (!path) return out;
    host.readLines(path, l => { const p = l.replace(/\r$/, "").split("\t"); if (p.length === 2) out.set(p[0], parseInt(p[1], 10) || 0); });
    return out;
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

/// a few common words none of the dictionaries have (or only another meaning of), written for this app: the word, ":"
/// and its class, a space, the English, " = ", the Chinese
/// (tools/build_swedish.py reads this list from here too)
const SV_EXTRA = `
hejdå:in goodbye, bye = 再見、拜拜
norra:jj northern, north = 北部的、北方的
född:jj born = 出生的
såja:in there, there; that's it = 好了好了、就是這樣
såhär:ab like this = 像這樣、這樣
hörru:in hey, listen = 喂、我說啊
hördu:in hey, listen = 喂、你聽著
hörni:in hey you all, listen = 喂、你們聽著
jadå:in oh yes, sure = 是啊、當然
nejdå:in oh no, not at all = 沒有啦、不會啊
nähä:in I see (so it isn't so), oh = 喔、是喔
jajamän:in yes indeed = 當然、沒錯
hoppla:in whoops = 哎呀
kvitt:ab even, quits = 扯平、互不相欠
närmsta:jj nearest, closest = 最近的
närmre:ab closer, nearer = 更近
oftare:ab more often = 更常
trofé:nn trophy = 獎盃、戰利品
mysko:jj strange, odd = 怪怪的、奇怪的
ägo:nn possession = 擁有、所有
flippa:vb flip out, freak out = 抓狂、發瘋
chilla:vb chill, relax = 放鬆、休息
dejta:vb date = 約會
googla:vb google = 上網搜尋
flörta:vb flirt = 調情
strula:vb be trouble, mess about = 出問題、搞砸
fightas:vb fight = 打架
gps:nn GPS = 衛星導航
dna:nn DNA = 去氧核糖核酸、基因
selfie:nn selfie = 自拍
podcast:nn podcast = 播客
vibb:nn vibe = 感覺、氣氛
zigenare:nn gypsy = 吉普賽人
koreansk:jj Korean = 韓國的
mexikansk:jj Mexican = 墨西哥的
tibetansk:jj Tibetan = 西藏的
`;

/// words that aren't entries of Folkets lexikon: the compounds and derivations it gives with their English inside other
/// entries (årsabonnemang "annual subscription" under abonnemang), then the ones the English Wiktionary's translation
/// tables have (nymåne "new moon", vampyr, imorgon). Only for looking up: they aren't study cards
/// (path: the tables, turned round: "new moon {n} (phase of moon) :: nymåne {c}, nymånad {c}")
function svAdded(xml, path, words) {
    const have = new Set(), cls = new Map();
    const low = x => x.replace(/\|/g, "").toLowerCase();
    for (const w of words) {
        const h = low(w.value);
        have.add(h);
        // (a noun first of all: start|knapp is a button, though knapp is an adjective too)
        if (!cls.has(h) || w.cls === "nn" || (w.cls === "jj" && cls.get(h) !== "nn")) cls.set(h, w.cls);
        for (const f of w.inf) have.add(low(f));
    }
    const WORD = /^[a-zåäöéèüàáæøA-ZÅÄÖÉ][a-zåäöéèüàáæøA-ZÅÄÖÉ|'-]*[a-zåäöéèüàáæøA-ZÅÄÖÉ]$/;
    const NOUN = /(ning|het|tion|sion|itet|skap|else|are|ism|ist|nad|eri|ans|ens|ik|dom|ör)$/, ADJ = /(ig|isk|bar|sam|lös|full|ande|ende|aktig|mässig|ell|iv|ad|fri)$/;
    // (the class: its last part's; else its ending's; a definite form given: a noun)
    function classOf(v, inf) {
        const h = low(v), parts = v.toLowerCase().split("|");
        if (parts.length > 1 && cls.has(parts[parts.length - 1])) return cls.get(parts[parts.length - 1]);
        if (inf && /(en|et|n|t)$/.test(low(inf)) && low(inf).length > h.length) return "nn";
        for (let n = 1; n <= h.length - 4; n++) { const c = cls.get(h.slice(n)); if (c === "nn" || c === "jj" || c === "vb") return h.slice(n).length >= 4 ? c : ""; }
        return NOUN.test(h) ? "nn" : ADJ.test(h) ? "jj" : /era$/.test(h) ? "vb" : "";
    }
    const out = [], at = new Map();
    const EXTRA = /^(\S+):(\w+) (.*) = (.*)$/;
    for (const l of SV_EXTRA.trim().split("\n")) {
        const m = EXTRA.exec(l);
        if (!m || have.has(m[1])) continue;
        have.add(m[1]);
        out.push({ value: m[1], cls: m[2], comment: "", tr: m[3].split(/, (?![^(]*\))/), ex: [], inf: [], syn: [], def: "", added: true, zh: m[4].split("、") });
    }
    for (const m of xml.matchAll(/<(compound|derivation)\s+([^>]*?)>\s*<translation\s+([^>]*?)\/?>/g)) {
        if (/\/$/.test(m[2])) continue;
        const v = svXmlAttr(m[2]), en = (svXmlAttr(m[3]).value || "").trim();
        if (!v.value || !en || !WORD.test(v.value) || have.has(low(v.value))) continue;
        const h = low(v.value), o = at.get(h);
        if (o) { if (o.tr.indexOf(en) < 0 && o.tr.length < 4) o.tr.push(en); continue; }
        const inf = v.inflection && WORD.test(v.inflection) ? [v.inflection.replace(/\|/g, "")] : [];
        const w = { value: v.value, cls: classOf(v.value, inf[0]), comment: "", tr: [en], ex: [], inf, syn: [], def: "", added: true };
        at.set(h, w); out.push(w);
    }
    for (const h of at.keys()) have.add(h);
    const table = new Map();
    svTable(path, (en, pos, note, sv) => {
        if (en.split(" ").length > 5 || /^[-']|-$/.test(en)) return;
        const c = SV_CLASS[pos] ? pos : pos === "prop" ? "pm" : pos === "noun" ? "nn" : pos === "verb" ? "vb" : "";
        // (the words given, a comma between them; not one inside brackets)
        for (let x of sv.replace(/\([^()]*\)|\[[^\[\]]*\]|\/[^\/]*\//g, "").split(/[,;]\s*/)) {
            x = x.replace(/\{[^}]*\}/g, "").trim();
            if (!WORD.test(x) || x.indexOf("|") >= 0 || have.has(x.toLowerCase())) continue;
            // (a sign or a letter's name; the same as the English word and a name: not needed)
            if (x.length < 2 || (c === "pm" && x.toLowerCase() === en)) continue;
            const id = x.toLowerCase() + "\t" + c;
            let w = table.get(id);
            if (!w) { w = { value: x, cls: c, comment: "", tr: [], ex: [], inf: [], syn: [], def: "", added: true, notes: [] }; table.set(id, w); }
            if (w.tr.indexOf(en) < 0 && w.tr.length < 5) { w.tr.push(en); const n = note.replace(/^\((.*)\)$/, "$1"); w.notes.push(n.length <= 70 ? n : ""); }
        }
    });
    for (const w of table.values()) out.push(w);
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
    // (worked out from the dictionary's words alone, the same way: they don't change how those are taken apart)
    const nouns = new Set(words.filter(w => w.cls === "nn").map(w => w.value.replace(/\|/g, "").toLowerCase())), isNoun = x => nouns.has(x);
    const added = svAdded(xml, a.svtable, words);
    for (const w of added) {
        const plain = w.value.replace(/\|/g, ""), low = plain.toLowerCase();
        if (morph.has(low + "\t" + w.cls) || /[\s\-.,']/.test(low)) continue;
        const s = svMorphemes.tidy(svMorphemes.analyze(low, new Set([w.cls])).ms, low, w.cls);
        let at = 0;
        const l = s.map(x => { const t = plain.substr(at, x[0].length); at += x[0].length; return [t, x[1], x[2] && x[2] !== x[0].toLowerCase() ? x[2] : ""]; });
        let ps = l.length > 1 && at === plain.length ? l : null;
        // (ny|måne, el|sladd: a noun with one of the two-letter words that start many)
        if (!ps && w.cls === "nn" && /^(ny|by|öl|is|te|el|tå)/.test(low) && low.length >= 6 && isNoun(low.slice(2))) ps = [[plain.slice(0, 2), "r", ""], [plain.slice(2), "r", ""]];
        morph.set(low + "\t" + w.cls, ps);
    }
    words.push(...added);
    host.log("Added words: " + added.length);
    host.progress(0.5, "常用詞…");
    host.progress(0.6, "中文意思…");
    const zh = svChinese(a.zhwikt);
    host.log("Chinese meanings: " + zh.size + " words");
    const essay = a.cedict ? svEssay(a.essay) : new Map();
    // (the Chinese of the English meanings: which English words are needed first)
    const wanted = new Set(words.flatMap(w => svEnglish(w.tr.join("; ") || w.def).concat(svTerms(w.tr))));
    const plain = traditionalWith(a.cedict), trad = x => svTw(plain(x));
    const tr = { freq: essay, trad, weigh: svWeigh(a, essay, trad, wanted) };
    host.log("English → Chinese: Wiktionary " + tr.weigh.en.size + ", ECDICT " + tr.weigh.ec.size + " words");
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
    const hand = new Map(SV_OWN.trim().split("\n").map(l => { const i = l.indexOf(" ", l.indexOf(":")); return [l.slice(0, i).replace(":", "\t"), l.slice(i + 1).split("、")]; }));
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
            // (the tables': each meaning with what tells it apart)
            if (w.notes) {
                w.tr.forEach((x, i) => d.push([x + (w.notes[i] ? " (" + w.notes[i] + ")" : ""), []]));
                for (const x of w.tr) if (all.indexOf(x) < 0) all.push(x);
                continue;
            }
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
        const said = x => own.some(y => y.indexOf(x) >= 0 || (x.indexOf(y) >= 0 && Array.from(y).length > 1));
        const more = tr.weigh.best(h, cls, svEnglish(all.join("; ") || d[0][0]), own.length ? 3 : 4).filter(x => !said(x))
            .slice(0, own.length ? Math.max(0, Math.min(terms.length, 5) - own.length) : 4);
        // (＋: more words for the same meanings, shown with 更多)
        const extra = names.length && cls === "pm" ? [] : svMore(cls, terms, own.concat(more, names), tr);
        if (!own.length && !more.length) more.push(...extra.splice(0, 2));
        // (written by hand: only that, and the other words for the same meanings with 更多)
        const mine = ws[0].zh || hand.get(h + "\t" + cls);
        if (mine) { own = mine; more.length = 0; names = [];
            // (of the other words, the ones with a character in common: 老媽, not 木乃伊)
            const cs = new Set(svNoNotes(mine.join("")).replace(/[的了…]/g, ""));
            for (let i = extra.length - 1; i >= 0; i--) if (mine.indexOf(extra[i]) >= 0 || !Array.from(extra[i]).some(c => cs.has(c))) extra.splice(i, 1); }
        const jp = own.concat(more.map(x => "≈" + x), names.slice(0, 2), extra.map(x => "＋" + x));
        if (jp.length) o.jp = jp;
        // (the most common of the word and its forms)
        let r = rank.get(low) || 0;
        for (const f of inf) { const x = rank.get(f.toLowerCase()); if (x && (!r || x < r)) r = x; }
        o._r = ws[0].added ? 0 : r;
        entries.push(o);
    }
    // (a form with an entry of its own, flöt "flowed": the Chinese of its word, flyta)
    const base = new Map();
    for (const e of entries) if (e.w && e.jp && e.jp[0][0] !== "＋") for (const x of e.m || []) if (!base.has(x.toLowerCase())) base.set(x.toLowerCase(), e);
    for (const e of entries) {
        const b = !e.w && !hand.has(e.h + "\t") && base.get(e.h.toLowerCase());
        if (b) e.jp = b.jp.filter(x => x[0] !== "＋").slice(0, 3).map(x => x[0] === "≈" ? x : "≈" + x).concat(b.jp.filter(x => x[0] === "＋"));
    }
    // the common words first (by how common), then the rest in the dictionary's order
    const ranked = entries.filter(e => e._r > 0 && e._r <= 30000).sort((x, y) => x._r - y._r);
    const rest = entries.filter(e => !(e._r > 0 && e._r <= 30000));
    const GROUP = 500;
    ranked.forEach((e, i) => { e.x = e.y = Math.floor(i / GROUP) + 1; });
    const outEntries = ranked.concat(rest).map(e => { delete e._r; return e; });
    const head = { v: 11, lang: "sv", nc: ranked.length, c: [], tags: {} };
    const ce = svChineseEnglish(a.cedict, essay);
    if (Object.keys(ce).length) head.ce = ce;
    host.progress(0.95, "寫入…");
    host.writeText(a.out, dumps(head).slice(0, -1) + ',"e":[\n' + outEntries.map(dumps).join(",\n") + "\n]}");
    host.log("sv.json: " + outEntries.length + " entries, " + ranked.length + " common");
}
