// 方方詞卡 查詞: 字體. Two settings: prefs.face, the add-on's own text (subtitles, card, lists: family "ffA", first in
// its styles), and prefs.pageFace, all the text of the websites (family "ffP", put before each element's own fonts).
// A font is in many small parts (f-<font>-<n>.woff2, tools/build_addon_fonts.py): only the ones with characters that
// are on the page are read, and they're given to the page as data, so a site's own rules can't stop them.
(() => {
    if (globalThis.FFFont) return;
    const store = globalThis.browser && browser.storage && browser.storage.local;
    if (!store || !globalThis.FontFace) return;
    const FACES = ["iansui", "wenkai", "huninn"];
    // (all of a website's text: Safari's only)
    const PAGES = !browser.runtime.getURL("").startsWith("moz-extension:");
    const EXT = location.protocol.endsWith("-extension:");      // (the add-on's own pages: all their text is ffA)

    // ── the parts ──
    const bufs = new Map();                                     // "font/n" → its data and characters
    const part = (font, n) => {
        const k = font + "/" + n;
        if (!bufs.has(k)) bufs.set(k, browser.runtime.sendMessage({ op: "fontPart", font, n }).then(r => {
            if (!r || !r.ok) throw new Error("font");
            const bin = atob(r.data), b = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) b[i] = bin.charCodeAt(i);
            return { b: b.buffer, range: r.range };
        }).catch(e => { bufs.delete(k); throw e; }));
        return bufs.get(k);
    };
    const face = (name, p) => {
        try { return new FontFace(name, p.b, { unicodeRange: p.range }); } catch (e) {
            // (Firefox: made on the page's side, if it doesn't take the add-on's own data)
            if (typeof cloneInto !== "function" || !window.wrappedJSObject) throw e;
            return new window.wrappedJSObject.FontFace(name, cloneInto(p.b, window), cloneInto({ unicodeRange: p.range }, window));
        }
    };
    const changed = new Set();
    /// one family: a font under a name of its own, its parts read as characters need them
    function family(name) {
        let font = "", asked = new Set(), have = new Set(), faces = [], want = new Set(), timer = 0;
        async function flush() {
            timer = 0;
            const f = font, chars = [...want]; want = new Set();
            if (!f || !chars.length) return;
            try {
                const r = await browser.runtime.sendMessage({ op: "fontParts", font: f, chars: chars.join("") });
                const ns = ((r && r.parts) || []).filter(n => !have.has(n));
                if (f !== font || !ns.length) return;
                ns.forEach(n => have.add(n));
                const got = await Promise.all(ns.map(async n => {
                    try {
                        const p = await part(f, n);
                        const x = face(name, p);
                        await x.load();
                        return x;
                    } catch (e) { return null; }
                }));
                if (f !== font) return;
                // (all at once: the page is laid out again once, not for every part)
                for (const x of got) if (x) { document.fonts.add(x); faces.push(x); }
                for (const fn of changed) try { fn(); } catch (e) {}
            } catch (e) {}
        }
        return {
            get font() { return font; },
            set(f) {
                f = FACES.includes(f) ? f : "";
                if (f === font) return false;
                for (const x of faces) document.fonts.delete(x);
                font = f; asked = new Set(); have = new Set(); faces = []; want = new Set();
                return true;
            },
            need(text) {
                if (!font || !text) return;
                for (const ch of text) if (!asked.has(ch)) { asked.add(ch); if (ch > " ") want.add(ch); }
                if (want.size && !timer) timer = setTimeout(flush, 20);
            }
        };
    }
    const A = family("ffA"), P = family("ffP");

    // ── the text of the page ──
    const OWN = '[id^="ff-"], fangfang-lookup', SKIP = /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|HEAD|TITLE|META|LINK|OPTION|IFRAME|OBJECT)$/;
    const FIELD = /^(INPUT|TEXTAREA|SELECT|BUTTON)$/;
    const ICON = /(^|[\s_-])(icons?|symbols?|glyphicon|fa|fas|far|fab|fal|material)([\s_-]|$)/i, HAN = /[\u2e80-\u9fff\uf900-\ufaff]|[\ud840-\ud8bf]/;
    const own = new WeakSet();                                  // (the card's and the lists' own roots)
    const roots = new Set();                                     // (the page's open shadow roots)
    const was = new WeakMap();                                  // element → its own inline font-family, as it was
    const shadow = el => { try { return el.openOrClosedShadowRoot || el.shadowRoot || null; } catch (e) { return null; } };
    const isOwn = (el, root) => EXT || own.has(root) || !!(el && el.closest && el.closest(OWN));

    function put(els) {
        const todo = [];
        for (const el of els) {
            if (was.has(el) && /ffP/.test(el.style.fontFamily)) continue;
            if (!el.style || el.isContentEditable || (el.closest && el.closest(".katex, .MathJax, mjx-container, math"))) continue;     // (what's being written keeps its font: it can be sent)
            const fam = getComputedStyle(el).fontFamily || "sans-serif";
            if (/ffP/.test(fam)) continue;                      // (its parent's)
            const first = fam.split(",")[0];
            if (/icon|symbol|awesome|glyph/i.test(first)) continue;
            if (ICON.test(String(el.getAttribute("class") || "")) && !HAN.test(el.textContent)) continue;
            // (code stays in its own letters, so its columns stay straight: only its 漢字 change)
            todo.push([el, /mono|courier|menlo|consol|code/i.test(first) ? fam + ', "ffP"' : '"ffP", ' + fam]);
        }
        for (const [el, v] of todo) {
            if (!was.has(el)) was.set(el, [el.style.getPropertyValue("font-family"), el.style.getPropertyPriority("font-family")]);
            el.style.setProperty("font-family", v, "important");
        }
    }
    function back(el) {
        const o = was.get(el);
        if (!o) return;
        was.delete(el);
        if (o[0]) el.style.setProperty("font-family", o[0], o[1]); else el.style.removeProperty("font-family");
        if (!el.getAttribute("style")) el.removeAttribute("style");
    }
    function undo() {
        for (const root of [document, ...roots]) {
            const w = document.createTreeWalker(root, 1);
            for (let n = w.nextNode(); n; n = w.nextNode()) back(n);
        }
    }
    /// everything under a node: fn(element, its text, is it the add-on's own)
    function walk(node, fn) {
        const root = node.getRootNode ? node.getRootNode() : document;
        const start = node.nodeType === 1 ? node : node.parentElement;
        if (node.nodeType === 3) { if (start && node.data.trim() && !SKIP.test(start.tagName)) fn(start, node.data, isOwn(start, root)); return; }
        const inOwn = isOwn(start, root);
        const w = document.createTreeWalker(node, 5, { acceptNode: n => n.nodeType === 1 && SKIP.test(n.tagName) ? 2 : 1 });
        let ownEl = null;
        for (let n = w.currentNode; n; n = w.nextNode()) {
            if (n.nodeType === 1) {
                if (!inOwn && !(ownEl && ownEl.contains(n))) ownEl = n.matches(OWN) ? n : null;
                const s = shadow(n);
                if (s) { watch(s); walk(s, fn); }
                if (FIELD.test(n.tagName)) fn(n, (n.value || "") + (n.placeholder || ""), inOwn || !!ownEl);
            } else if (n.nodeType === 3 && n.data.trim() && n.parentElement) fn(n.parentElement, n.data, inOwn || !!ownEl);
        }
    }
    function read(nodes) {
        const els = new Set();
        for (const n of nodes) {
            if (!n.isConnected) continue;
            walk(n, (el, text, mine) => {
                if (mine) A.need(text);
                else if (P.font) { P.need(text); els.add(el); }
            });
        }
        if (els.size) put(els);
    }
    let queue = new Set(), timer = 0;
    const later = n => {
        queue.add(n);
        if (!timer) timer = setTimeout(() => { timer = 0; const q = queue; queue = new Set(); read(q); }, 30);
    };
    const seen = new MutationObserver(ms => {
        for (const m of ms) {
            if (m.type === "characterData") later(m.target);
            else for (const n of m.addedNodes) if (n.nodeType === 1 || n.nodeType === 3) later(n);
        }
    });
    const LOOK = { childList: true, subtree: true, characterData: true };
    function watch(root) { if (!roots.has(root)) { roots.add(root); if (on) seen.observe(root, LOOK); } }
    const whole = () => { if (document.documentElement) read([document.documentElement]); for (const r of kept) read([...r.childNodes]); };
    const kept = new Set();
    let on = false;

    /// the site's styles came later than its text: looked at again (an icon's own font is only known then)
    let againTimer = 0;
    function again() {
        if (!P.font || againTimer) return;
        againTimer = setTimeout(() => {
            againTimer = 0;
            if (!P.font || !document.documentElement) return;
            undo();
            whole();
        }, 120);
    }
    document.addEventListener("DOMContentLoaded", again);
    window.addEventListener("load", again);
    document.addEventListener("load", e => { if (e.target && e.target.tagName === "LINK") again(); }, true);
    document.addEventListener("input", e => {
        const t = (e.composedPath && e.composedPath()[0]) || e.target;
        if (on && t && FIELD.test(t.tagName || "")) (isOwn(t, t.getRootNode()) ? A : P).need(t.value);
    }, true);

    function use(p) {
        const a = A.set((p && p.face) || ""), was0 = P.font, b = PAGES && !EXT && P.set((p && p.pageFace) || "");
        if (!a && !b) return;
        const now = !!(A.font || P.font);
        if (!now) { seen.disconnect(); on = false; }
        else if (!on) { on = true; seen.observe(document, LOOK); for (const r of [...kept, ...roots]) seen.observe(r, LOOK); }
        if (was0 && !P.font && document.documentElement) undo();
        if (now) whole();
        for (const fn of changed) try { fn(); } catch (e) {}
    }
    store.get(["ffPrefs"]).then(r => use(r.ffPrefs)).catch(() => {});
    browser.storage.onChanged.addListener((ch, area) => { if (area === "local" && ch.ffPrefs) use(ch.ffPrefs.newValue); });

    const shown = new Map();
    globalThis.FFFont = {
        PAGES,
        /// the add-on's own closed root (its card, a question over the video)
        own(root) { own.add(root); kept.add(root); if (on) { seen.observe(root, LOOK); read([...root.childNodes]); } },
        gone(root) { kept.delete(root); },
        /// told when the letters changed (what was measured has to be measured again)
        changed(fn) { changed.add(fn); },
        /// a text in one of the fonts, whichever is chosen (the choices in 設定)
        show(el, font) {
            if (!shown.has(font)) shown.set(font, family("ffV" + font));
            const f = shown.get(font);
            f.set(font);
            f.need(el.textContent);
            el.style.fontFamily = `"ffV${font}", -apple-system, sans-serif`;
        }
    };
})();
