#!/usr/bin/env python3
"""The add-on's fonts (FangfangSafari/f-*.woff2 and f-*.json), made from the app's own in FangfangCards/Fonts:
    pip install fonttools brotli wordfreq jieba opencc-python-reimplemented
    python3 apple/tools/build_addon_fonts.py
Each font is cut into small parts, the most common characters first, so a page only gets the parts it needs.
f-<font>.json: which characters each part has. 芫荽 and 文楷 have no å ä ö é ǎ …: those are put together here from their
own letters (a word with one of them would otherwise be in two fonts). The parts are named after the add-on, not after
the fonts they're made from (see f-LICENSE.txt)."""
import json, math, os, glob, unicodedata, collections, copy
from fontTools.ttLib import TTFont
from fontTools import subset
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.boundsPen import BoundsPen

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "FangfangCards", "Fonts")
OUT = os.path.join(HERE, "..", "FangfangSafari")
FONTS = ["iansui", "wenkai", "huninn"]

def order():
    """the characters by how common they are, 正體 first"""
    import wordfreq
    from opencc import OpenCC
    cc = OpenCC("s2tw")
    n = collections.Counter()
    for w, f in list(wordfreq.get_frequency_dict("zh", "large").items())[:150000]:
        for ch in cc.convert(w): n[ch] += f
        for ch in w: n[ch] += f * 0.25
    return n

MARK = {0x300: "grave", 0x301: "acute", 0x302: "circ", 0x303: "tilde", 0x304: "macron", 0x308: "dots", 0x30a: "ring",
        0x30c: "caron", 0x327: "cedilla", 0x306: None}

def add_letters(t):
    cmap = t.getBestCmap(); gs = t.getGlyphSet(); glyf = t["glyf"]; hmtx = t["hmtx"]
    em = t["head"].unitsPerEm
    def box(name):
        p = BoundsPen(gs); gs[name].draw(p); return p.bounds
    b = box(cmap[ord("l")]); stem = max(em * .045, min(em * .075, (b[2] - b[0])))
    w = stem * .92
    xh = box(cmap[ord("x")])[3]
    def contours(name):
        r = DecomposingRecordingPen(gs); gs[name].draw(r)
        out, cur = [], []
        for op in r.value:
            cur.append(op)
            if op[0] in ("closePath", "endPath"): out.append(cur); cur = []
        return out
    def ybounds(c):
        ys = [p[1] for op in c for p in op[1] if p]
        return min(ys), max(ys)
    def play(cs, pen):
        for c in cs:
            for op, a in c: getattr(pen, op)(*a)
    def circle(pen, x, y, r, rev=False):
        k = r * math.tan(math.pi / 8)
        pts = [(x - r, y), (x - r, y + k), (x - r * .7071, y + r * .7071), (x - k, y + r), (x, y + r), (x + k, y + r), (x + r * .7071, y + r * .7071),
               (x + r, y + k), (x + r, y), (x + r, y - k), (x + r * .7071, y - r * .7071), (x + k, y - r), (x, y - r), (x - k, y - r), (x - r * .7071, y - r * .7071), (x - r, y - k)]
        if rev: pts = [pts[0]] + pts[1:][::-1]
        pen.moveTo(pts[0])
        for i in range(1, 16, 2): pen.qCurveTo(pts[i], pts[(i + 1) % 16])
        pen.closePath()
    def line(pen, a, z, r):
        """a stroke with round ends"""
        dx, dy = z[0] - a[0], z[1] - a[1]; l = math.hypot(dx, dy); nx, ny = -dy / l * r, dx / l * r
        q = [(a[0] + nx, a[1] + ny), (z[0] + nx, z[1] + ny), (z[0] - nx, z[1] - ny), (a[0] - nx, a[1] - ny)]
        pen.moveTo(q[0]); [pen.lineTo(p) for p in q[1:]]; pen.closePath()
        circle(pen, a[0], a[1], r); circle(pen, z[0], z[1], r)
    new = {}
    def put(cp, pen, adv):
        nm = "ff%04X" % cp
        new[cp] = (nm, pen.glyph(), adv)
    for cp in list(range(0xc0, 0x180)) + list(range(0x1cd, 0x1dd)) + [0x1f8, 0x1f9]:
        if cp in cmap: continue
        d = unicodedata.normalize("NFD", chr(cp))
        if len(d) not in (2, 3) or ord(d[0]) not in cmap or any(MARK.get(ord(m)) is None for m in d[1:]): continue
        src = cmap[ord(d[0])]; cs = contours(src)
        if d[0] in "ij" and ord(d[1]) != 0x327 and len(cs) > 1:
            top = max(cs, key=lambda c: ybounds(c)[0])
            cs = [c for c in cs if c is not top]
        xs = [p[0] for c in cs for op in c for p in op[1] if p]; ys = [p[1] for c in cs for op in c for p in op[1] if p]
        cx = (min(xs) + max(xs)) / 2; y = max(ys) + em * .07
        pen = TTGlyphPen(None); play(cs, pen)
        r = w / 2; h = em * .10; half = em * .085
        for m in d[1:]:
            k = MARK[ord(m)]
            if k == "dots":
                rr = w * .68; g = em * .095
                circle(pen, cx - g, y + rr, rr); circle(pen, cx + g, y + rr, rr); y += 2 * rr + em * .04
            elif k == "ring":
                ro = em * .078; ri = ro - w * .72
                circle(pen, cx, y + ro - em * .015, ro); circle(pen, cx, y + ro - em * .015, ri, True); y += 2 * ro
            elif k == "macron": line(pen, (cx - half, y + h * .45), (cx + half, y + h * .45), r); y += h * .8
            elif k == "acute": line(pen, (cx - half * .35, y + r), (cx + half * .55, y + h + r), r); y += h
            elif k == "grave": line(pen, (cx + half * .35, y + r), (cx - half * .55, y + h + r), r); y += h
            elif k == "caron": line(pen, (cx - half, y + h + r), (cx, y + r), r); line(pen, (cx, y + r), (cx + half, y + h + r), r); y += h
            elif k == "circ": line(pen, (cx - half, y + r), (cx, y + h + r), r); line(pen, (cx, y + h + r), (cx + half, y + r), r); y += h
            elif k == "tilde":
                line(pen, (cx - half * 1.1, y + h * .3), (cx - half * .4, y + h * .75), r * .9); line(pen, (cx - half * .4, y + h * .75), (cx + half * .4, y + h * .35), r * .9)
                line(pen, (cx + half * .4, y + h * .35), (cx + half * 1.1, y + h * .8), r * .9); y += h
            elif k == "cedilla":
                cb = box(cmap[ord(",")]); low = min(ys)
                play(contours(cmap[ord(",")]), TransformPen(pen, (.8, 0, 0, .8, cx - (cb[0] + cb[2]) * .4, low - em * .02 - cb[3] * .8)))
        put(cp, pen, hmtx[src][0])
    # ø Ø, æ Æ (œ Œ)
    for cp, ch in ((0xf8, "o"), (0xd8, "O")):
        if cp in cmap: continue
        s = cmap[ord(ch)]; x0, y0, x1, y1 = box(s); pen = TTGlyphPen(None); play(contours(s), pen)
        line(pen, (x0 + (x1 - x0) * .08, y0 - em * .01), (x1 - (x1 - x0) * .08, y1 + em * .01), w * .42); put(cp, pen, hmtx[s][0])
    for cp, a, z in ((0xe6, "a", "e"), (0xc6, "A", "E"), (0x153, "o", "e"), (0x152, "O", "E")):
        if cp in cmap: continue
        A, Z = cmap[ord(a)], cmap[ord(z)]; ab, zb = box(A), box(Z)
        shift = ab[2] - zb[0] - w * .9; pen = TTGlyphPen(None); play(contours(A), pen)
        play(contours(Z), TransformPen(pen, (1, 0, 0, 1, shift, 0))); put(cp, pen, int(shift + hmtx[Z][0]))
    # ’ (the comma, raised), – (a longer hyphen)
    if 0x2019 not in cmap:
        c = cmap[ord(",")]; cb = box(c); top = box(cmap[ord("l")])[3]; pen = TTGlyphPen(None)
        play(contours(c), TransformPen(pen, (1, 0, 0, 1, 0, top - cb[3]))); put(0x2019, pen, hmtx[c][0])
    if 0x2013 not in cmap:
        c = cmap[ord("-")]; cb = box(c); pen = TTGlyphPen(None); f = 1.5
        play(contours(c), TransformPen(pen, (f, 0, 0, 1, 0, 0))); put(0x2013, pen, int(hmtx[c][0] * f))
    go = t.getGlyphOrder()[:]
    for cp, (nm, g, adv) in new.items():
        go.append(nm)
        glyf.glyphs[nm] = g; g.recalcBounds(glyf)
        hmtx[nm] = (int(adv), g.xMin if g.numberOfContours else 0)
        for st in t["cmap"].tables:
            if st.isUnicode() and st.format in (4, 12): st.cmap[cp] = nm
    for st in t["cmap"].tables:
        if st.isUnicode() and st.format in (4, 12): st.cmap.setdefault(0xa0, cmap[0x20])
    t.setGlyphOrder(go); glyf.glyphOrder = go
    if hasattr(t, "_reverseGlyphOrderDict"): t._reverseGlyphOrderDict = {n: i for i, n in enumerate(go)}
    return len(new)

def main():
    freq = order()
    for f in glob.glob(os.path.join(OUT, "f-*.woff2")): os.remove(f)
    for name in FONTS:
        t = TTFont(os.path.join(SRC, name + ".ttf"))
        for k in ("DSIG", "GlyphOrder", "BASE", "bsln", "prop", "vhea", "vmtx", "meta"):
            if k in t and k != "GlyphOrder": del t[k]
        made = add_letters(t)
        em = t["head"].unitsPerEm
        # (the lines of a page stay about as high as they were)
        t["hhea"].ascent = t["OS/2"].sTypoAscender = t["OS/2"].usWinAscent = int(em * .92)
        t["hhea"].descent = t["OS/2"].sTypoDescender = -int(em * .24); t["OS/2"].usWinDescent = int(em * .24)
        t["hhea"].lineGap = t["OS/2"].sTypoLineGap = 0
        t["OS/2"].xAvgCharWidth = int(em * .5)      # (a site's text fields get their width from it)
        nm = t["name"]; keep = {i: nm.getDebugName(i) for i in (0, 13, 14)}
        nm.names = []
        for i, s in list(keep.items()) + [(1, "Fangfang Lookup"), (2, "Regular"), (4, "Fangfang Lookup"), (6, "FangfangLookup")]:
            if s: nm.setName(s, i, 3, 1, 0x409)
        tmp = os.path.join("/tmp", "ff-" + name + ".ttf"); t.save(tmp)
        have = set(TTFont(tmp).getBestCmap())
        latin = [c for c in sorted(have) if 0x20 <= c < 0x2b0 or 0x300 <= c < 0x370 or 0x1e00 <= c < 0x1f00 or c in (0x2019, 0x2013)]
        read = [c for c in sorted(have) if 0x2b0 <= c < 0x300 or 0x3100 <= c <= 0x312f or 0x31a0 <= c <= 0x31bf]
        kana = [c for c in sorted(have) if 0x3000 <= c < 0x3100 or 0xff00 <= c < 0xffef]
        used = set(latin) | set(read) | set(kana)
        han = [c for c in have - used if 0x3400 <= c <= 0x9fff or 0xf900 <= c <= 0xfaff or 0x20000 <= c <= 0x3ffff]
        han.sort(key=lambda c: (-freq.get(chr(c), 0), c))
        parts = [latin, read, kana]; i = 0
        while i < len(han):
            n = 150 if i < 3000 else 300
            parts.append(sorted(han[i:i + n])); i += n
        size = 0
        for i, cps in enumerate(parts):
            o = subset.Options(); o.flavor = "woff2"; o.hinting = False; o.layout_features = ["ccmp", "mark", "mkmk", "kern"]
            o.name_IDs = ["*"]; o.notdef_outline = False; o.glyph_names = False
            ft = TTFont(tmp); s = subset.Subsetter(o); s.populate(unicodes=cps); s.subset(ft)
            p = os.path.join(OUT, f"f-{name}-{i}.woff2"); subset.save_font(ft, p, o); size += os.path.getsize(p)
        json.dump(["".join(map(chr, p)) for p in parts], open(os.path.join(OUT, f"f-{name}.json"), "w", encoding="utf8"), ensure_ascii=False)
        print(name, "letters made", made, "characters", len(have), "parts", len(parts), "%.1f MB" % (size / 1e6))
main()
