// 方方詞卡 查詞: what the settings page (options.html) and the toolbar window (popup.html) share: the settings'
// defaults, saving them, and sending the chosen words (and the minutes watched) to the app.
const FF_DEFAULTS = { pcLink: false, pageAnno: false, on: true, zhPlace: 0, zhRom: 1, twRom: 1, twPlace: -1, colours: true, en: false, zh: true, tw: false,
    yue: false, hak: false, hakAcc: 0, hakRom: 0, sv: false, svGuess: true, eng: false, engRom: 0, engEn: true, engZh: true, engSv: false, font: 1, face: "", pageFace: "", ring: false, tint: false, pos: "word", w: 0, h: 0,
    subs: true, subsPause: true, subsHideVideo: true, subsFlow: false, subsFlowStyle: "scroll", subsSwell: false, subsLight: true, subsSwapNext: true, subsOffset: 0, subsFlowH: 0, subsY: 0, subs2: "", subsColours: true, subsBar: true, subsBarFlow: "", subsBarSide: "", subsFont: 1, subsRd: true, subsGl: true, subsRdSize: 0.56, subsGlSize: 0.5, subsEnZh: true, subsLang: "auto", subsTrad: true, subsDefs: false, subsBg: "dark", subsMark: "new", subsRare: 3000, onlyNew: false,
    keys: true, keyNew: "a", keySave: "s", keyKnown: "d", keyFam: "f", keys2: true, uiLang: "zh" };
const FF_SIZES = [[0.85, "小"], [1, "中"], [1.15, "大"], [1.3, "更大"], [1.5, "很大"], [1.8, "特大"], [2.2, "超大"], [2.7, "最大"]];
const ffStore = browser.storage.local;
/// 介面語言: the add-on's own words in 中文 or English (ui-en.js); set from the settings when they're loaded
let ffUILang = "zh";
function ffT(s) { return ffUILang === "en" && typeof FF_EN === "object" && Object.prototype.hasOwnProperty.call(FF_EN, s) ? FF_EN[s] : s; }

async function ffLoad() {
    // (what Safari lost when the app was installed again: brought back first, see background.js)
    await Promise.race([browser.runtime.sendMessage({ op: "kept" }).catch(() => {}), new Promise(ok => setTimeout(ok, 3000))]);
    const r = await ffStore.get(["ffPrefs", "ffQueue", "ffWatch", "ffKnown", "ffSeen"]).catch(() => ({}));
    const prefs = { ...FF_DEFAULTS, ...(r.ffPrefs || {}) };
    if (prefs.corner === true && !(r.ffPrefs || {}).pos) prefs.pos = "tl";
    delete prefs.corner;
    // (the keys as they were before: the same as content.js's fixPrefs)
    const p0 = r.ffPrefs;
    if (p0 && !p0.keys2) {
        const o = [p0.keyKnown || "a", p0.keyNew || "s", p0.keySave || "d"];
        [prefs.keyKnown, prefs.keyNew, prefs.keySave] = o.join("") === "asd" ? ["d", "a", "s"] : o;
        prefs.keys2 = true;
    }
    ffOneLang(prefs, FF_LANGS.find(l => (r.ffPrefs || {})[l]));
    ffUILang = prefs.uiLang === "en" ? "en" : "zh";
    document.documentElement.lang = ffUILang === "en" ? "en" : "zh-Hant";
    let places = [], ready = true;
    try { const p = await browser.runtime.sendMessage({ op: "places" }); if (p && p.ok) { places = p.places; ready = p.ready !== false; } } catch (e) {}
    return { prefs, queue: r.ffQueue || [], watch: r.ffWatch || {}, known: r.ffKnown || null, seen: r.ffSeen || {}, places, ready };
}
/// the words you know, as the app packs them (base64url of raw-deflated JSON) → stored for the add-on
async function ffTakeKnown(b64) {
    const b = b64.trim().replace(/^fangfang-known[:=]/, "").replace(/-/g, "+").replace(/_/g, "/");
    const bin = Uint8Array.from(atob(b + "===".slice((b.length + 3) % 4)), c => c.charCodeAt(0));
    const txt = await new Response(new Blob([bin]).stream().pipeThrough(new DecompressionStream("deflate-raw"))).text();
    const o = JSON.parse(txt);
    o.at = Date.now();
    await ffKnownFor(o);
    return o;
}
// ── 使用者: the same users as the app's (a name and one of its eight colours). Each has their own settings and
// words here: the one using the add-on has theirs in the usual keys, the others' are put away in "ffU:<id>".
// Their words go to the app with their id (p=…), and the app takes them in for that user.
const FF_USER_KEYS = ["ffPrefs", "ffQueue", "ffSaved", "ffKnown", "ffWatch", "ffKnownLocal", "ffGrouped", "ffSeen", "ffSeenAll", "ffVidWords", "ffWatchLang", "ffWatchTot", "ffMine"];
const FF_COLOURS = ["#fedf65", "#6fdb7e", "#6da8fc", "#fe8bc5", "#fba74c", "#fd6969", "#c29afe", "#4ed7c3"];
const FF_COLOUR_NAMES = ["黃", "綠", "藍", "粉紅", "橘", "紅", "紫", "青綠"];
async function ffUsers() {
    const r = await ffStore.get(["ffUsers", "ffUser"]).catch(() => ({}));
    const all = r.ffUsers || [];
    const list = all.filter(u => !u.gone);
    const cur = list.find(u => u.id === r.ffUser) || null;
    return { all, list, cur };
}
/// the backup files of the user using the add-on (the first user's: the old names)
function ffUserPrefix(u) { return !u || u.id === "main" ? "方方詞卡-" : "方方詞卡@" + u.id + "-"; }
/// another user: this one's things put away, theirs brought back
async function ffUserSwitch(id) {
    const { cur } = await ffUsers();
    if (cur && cur.id === id) return;
    if (cur) {
        const live = await ffStore.get(FF_USER_KEYS).catch(() => ({}));
        await ffStore.set({ ["ffU:" + cur.id]: live });
    }
    const theirs = (await ffStore.get(["ffU:" + id]).catch(() => ({})))["ffU:" + id] || {};
    await ffStore.remove(FF_USER_KEYS.filter(k => !(k in theirs))).catch(() => {});
    await ffStore.set(Object.assign({}, theirs, { ffUser: id }));
    await ffStore.remove("ffU:" + id).catch(() => {});
}
/// a new user, used from now on (the first one keeps what's here already)
async function ffUserCreate(name, color) {
    const { all, list, cur } = await ffUsers();
    const now = Date.now() / 1000;
    if (!cur) {
        const known = list.find(u => u.id === "main");
        if (!known) {
            const rest = all.filter(u => u.id !== "main");
            rest.push({ id: "main", name, color, at: now });
            await ffStore.set({ ffUsers: rest, ffUser: "main" });
            return;
        }
        await ffStore.set({ ffUser: "main" });
    }
    let id;
    do { id = Math.random().toString(16).slice(2, 8); } while (all.some(u => u.id === id));
    all.push({ id, name, color, at: now });
    await ffStore.set({ ffUsers: all });
    await ffUserSwitch(id);
}
/// the first time: one of the users known (from the app or the backup folder) chosen
async function ffUserChoose(id) {
    const { cur } = await ffUsers();
    if (!cur) { await ffStore.set({ ffUser: "main" }); if (id === "main") return; }
    await ffUserSwitch(id);
}
async function ffUserUpdate(id, name, color) {
    const { all } = await ffUsers();
    const u = all.find(x => x.id === id);
    if (!u) return;
    if (name) u.name = name;
    u.color = color; u.at = Date.now() / 1000;
    await ffStore.set({ ffUsers: all });
}
async function ffUserDelete(id) {
    const { all, cur } = await ffUsers();
    if (cur && cur.id === id) return;
    const u = all.find(x => x.id === id);
    if (!u) return;
    u.gone = true; u.at = Date.now() / 1000;
    await ffStore.set({ ffUsers: all });
    await ffStore.remove("ffU:" + id).catch(() => {});
}
/// users from the app or the backup folder ([{id, name, color, at, gone}]): each as it was changed last
async function ffUsersMerge(theirs) {
    const { all, cur } = await ffUsers();
    let changed = false;
    for (const p of theirs || []) {
        if (!p || !p.id) continue;
        const u = all.find(x => x.id === p.id);
        if (!u) { all.push(p); changed = true; }
        else if ((p.at || 0) > (u.at || 0) && !(p.gone && cur && cur.id === p.id)) { Object.assign(u, p); changed = true; }
    }
    if (changed) await ffStore.set({ ffUsers: all });
}
/// the user's circle: their colour and the first letter of their name
function ffUserCircle(u, size) {
    const c = document.createElement("span");
    c.textContent = u ? [...(u.name || "")][0] || "" : "";
    c.style.cssText = "display:inline-grid;place-items:center;flex:none;border-radius:50%;font-weight:700;color:rgba(0,0,0,.75);" +
        "width:" + size + "px;height:" + size + "px;font-size:" + Math.round(size * 0.5) + "px;background:" + FF_COLOURS[(u && u.color) || 0];
    return c;
}
/// a user's name and colour (done(name, colour))
function ffUserForm(name, color, okText, done) {
    const f = document.createElement("div");
    f.style.cssText = "display:flex;flex-direction:column;align-items:center;gap:12px;padding:10px 0";
    let col = color;
    const prev = document.createElement("div");
    const inp = document.createElement("input");
    inp.value = name; inp.placeholder = ffT("名字");
    inp.style.cssText = "font:inherit;font-size:16px;padding:8px 10px;border-radius:10px;border:1px solid #2e3039;background:#23242c;color:#eef0f6;text-align:center;width:220px";
    const dots = document.createElement("div");
    dots.style.cssText = "display:grid;grid-template-columns:repeat(4,40px);gap:10px";
    const ok = document.createElement("button");
    ok.textContent = okText; ok.className = "act main";
    const draw = () => {
        prev.replaceChildren(ffUserCircle({ name: inp.value, color: col }, 60));
        dots.replaceChildren(...FF_COLOURS.map((c, i) => {
            const b = document.createElement("button");
            b.title = ffT(FF_COLOUR_NAMES[i]);
            b.style.cssText = "width:36px;height:36px;border-radius:50%;cursor:pointer;background:" + c +
                ";border:3px solid " + (i === col ? "#eef0f6" : "transparent");
            b.addEventListener("click", () => { col = i; draw(); });
            return b;
        }));
        ok.disabled = !inp.value.trim();
    };
    inp.addEventListener("input", draw);
    ok.addEventListener("click", () => { if (inp.value.trim()) done(inp.value.trim(), col); });
    draw();
    f.append(prev, inp, dots, ok);
    return f;
}
/// the users, for the toolbar window and the settings page: tap one to switch, + for a new one, hold (or right
/// click) one to change its name and colour. No user yet: only making the first (or choosing one known).
/// → false when there's no user yet (the rest of the page isn't shown)
async function ffUserBar(box) {
    const { list, cur } = await ffUsers();
    const reload = () => location.reload();
    if (!cur) {
        if (list.length) {
            const row = document.createElement("div");
            row.style.cssText = "display:flex;gap:12px;justify-content:center;flex-wrap:wrap;padding-top:6px";
            for (const u of list) {
                const b = document.createElement("button");
                b.style.cssText = "display:flex;flex-direction:column;align-items:center;gap:4px;background:none;border:none;color:#eef0f6;cursor:pointer;font:inherit;font-size:12px";
                b.append(ffUserCircle(u, 44), document.createTextNode(u.name));
                b.addEventListener("click", async () => { await ffUserChoose(u.id); reload(); });
                row.appendChild(b);
            }
            box.appendChild(row);
        }
        box.appendChild(ffUserForm("", list.length % FF_COLOURS.length, ffT("開始"), async (n, c) => { await ffUserCreate(n, c); reload(); }));
        return false;
    }
    const row = document.createElement("div");
    row.style.cssText = "display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:10px";
    const edit = document.createElement("div");
    for (const u of list) {
        const b = document.createElement("button");
        const on = u.id === cur.id;
        b.title = u.name;
        b.style.cssText = "padding:2px;border-radius:50%;background:none;cursor:pointer;border:2.5px solid " + (on ? FF_COLOURS[u.color || 0] : "transparent");
        b.appendChild(ffUserCircle(u, 30));
        b.addEventListener("click", async () => { if (!on) { await ffUserSwitch(u.id); reload(); } });
        const editIt = e => {
            e.preventDefault();
            edit.replaceChildren(ffUserForm(u.name, u.color || 0, ffT("好"), async (n, c) => { await ffUserUpdate(u.id, n, c); reload(); }));
            if (!on) {
                const del = document.createElement("button");
                del.textContent = ffT("刪除"); del.className = "act";
                del.addEventListener("click", async () => { await ffUserDelete(u.id); reload(); });
                edit.appendChild(del);
            }
        };
        b.addEventListener("contextmenu", editIt);
        let hold = null;
        b.addEventListener("touchstart", e => { hold = setTimeout(() => editIt(e), 600); }, { passive: true });
        b.addEventListener("touchend", () => clearTimeout(hold));
        row.appendChild(b);
    }
    const add = document.createElement("button");
    add.textContent = "+"; add.className = "act";
    add.style.cssText = "width:36px;height:36px;border-radius:50%;padding:0;font-size:20px";
    add.addEventListener("click", () => {
        edit.replaceChildren(ffUserForm("", list.length % FF_COLOURS.length, ffT("新增"), async (n, c) => { await ffUserCreate(n, c); reload(); }));
    });
    row.appendChild(add);
    row.appendChild(document.createTextNode(cur.name));
    box.append(row, edit);
    return true;
}
/// the words you know from the app (o, with its user as o.p = [id, name, colour]): kept for that user
async function ffKnownFor(o) {
    const p = Array.isArray(o.p) ? o.p : null;
    delete o.p;
    if (p && p[0]) {
        await ffUsersMerge([{ id: p[0], name: p[1] || p[0], color: +p[2] || 0, at: 0 }]);
        const { cur, all } = await ffUsers();
        // (the app's name and colour for its user)
        const u = all.find(x => x.id === p[0]);
        if (u) { u.name = p[1] || u.name; u.color = +p[2] || 0; u.gone = false; await ffStore.set({ ffUsers: all }); }
        if (!cur) await ffStore.set({ ffUser: p[0] });
        else if (cur.id !== p[0]) {
            const k = "ffU:" + p[0];
            const s = (await ffStore.get([k]).catch(() => ({})))[k] || {};
            s.ffKnown = o;
            await ffStore.set({ [k]: s });
            return;
        }
    }
    await ffStore.set({ ffKnown: o });
}

/// one language at a time (華語, 台語, 粵語, 客語, 瑞典語 or 英語): the first one on, or 華語; `pick`: that one
const FF_LANGS = ["zh", "tw", "yue", "hak", "sv", "eng"];
function ffOneLang(prefs, pick) {
    const on = pick || FF_LANGS.find(l => prefs[l]) || "zh";
    for (const l of FF_LANGS) prefs[l] = l === on;
    return on;
}
function ffSave(prefs) { return ffStore.set({ ffPrefs: prefs }).catch(() => {}); }

/// the newest videos' word lists that fit in a link (a very long one may not open the app): [these, all of them with
/// these first: the ones that waited are taken before them next time]
function ffVidFit(lists) {
    const now = {}, rest = {};
    let n = 0;
    for (const id of Object.keys(lists).reverse()) {
        const l = JSON.stringify(lists[id]).length;
        if (n && n + l > 250000) rest[id] = lists[id]; else { now[id] = lists[id]; n += l; }
    }
    // (in the order they were, the newest last)
    const back = o => Object.fromEntries(Object.entries(o).reverse());
    return [now, Object.assign(back(now), back(rest))];
}

/// the words chosen (加到不熟 / 收藏) and the minutes watched with the subtitle panel, to the app
async function ffSend(queue, watch, seen) {
    const pack = o => btoa((b => { let t = ""; for (let i = 0; i < b.length; i += 8192) t += String.fromCharCode(...b.subarray(i, i + 8192)); return t; })(new TextEncoder().encode(JSON.stringify(o)))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    const op = w => w === "saved" ? "s" : (w === "known" ? "k" : w === "familiar" ? "f" : (w === "group" ? "g" : "u"));
    // (影片詞組: each word's group as a fourth, the groups' names and addresses in gr)
    const groups = {};
    for (const x of queue) if (x.g) groups[x.g] = [x.gn || x.g, x.gu || ""];
    const ops = queue.map(ffOp(op));
    // (each video's words you didn't know, for the app's 每天的影片 → the video → its words)
    const [vw, vwLater] = ffVidFit((await ffStore.get(["ffVidWords"]).catch(() => ({}))).ffVidWords || {});
    // (the time watched, each day's whole: sent every time, never cleared)
    const wt = (await ffStore.get(["ffWatchTot"]).catch(() => ({}))).ffWatchTot || {};
    const wl = (await ffStore.get(["ffWatchLang"]).catch(() => ({}))).ffWatchLang || {};
    // (使用者: whose words these are)
    const me = (await ffUsers()).cur;
    const who = me ? "&p=" + encodeURIComponent(me.id) + "&pn=" + encodeURIComponent(me.name) + "&pc=" + (me.color || 0) : "";
    const url = ffAppURL("ops=" + pack(ops) + who + (Object.keys(watch || {}).length ? "&w=" + pack(watch) : "") + (Object.keys(wl).length ? "&wl=" + pack(wl) : "") +
        (Object.keys(wt).length > 1 ? "&wt=" + pack(wt) : "") +
        (Object.keys(groups).length ? "&gr=" + pack(groups) : "") +
        (seen && Object.keys(seen).length ? "&vk=" + pack(seen) : "") +
        (Object.keys(vw).length ? "&vw=" + pack(vw) : ""));
    try { await browser.tabs.update({ url }); } catch (e) { window.open(url); }
    await ffKeepMine(queue);
    await ffStore.set({ ffQueue: [], ffWatch: {}, ffSeen: {}, ffVidWords: vwLater, ffWatchLang: {} }).catch(() => {});
    return url;
}

/// a word for the app's link: [key, what, the sentence, its 影片詞組, the sentence in the second language (a
/// subtitle line's English, say)], as short as it can be
function ffOp(op) {
    return x => {
        const tr = x.x ? (x.tr || "") : "";
        if (tr) return [x.k, op(x.w), x.x || "", x.g || "", tr];
        return x.g ? [x.k, op(x.w), x.x || "", x.g] : (x.x ? [x.k, op(x.w), x.x] : [x.k, op(x.w)]);
    };
}

/// the app's link: fangfangcards://safari?… (iPhone, iPad, Mac); on Android (Firefox) the same as an intent:// link,
/// the way Android browsers hand a link to an app
function ffAppURL(query) {
    return /Android/i.test(navigator.userAgent)
        ? "intent://safari?" + query + "#Intent;scheme=fangfangcards;end"
        : "fangfangcards://safari?" + query;
}

function ffEl(tag, text, cls) {
    const e = document.createElement(tag);
    if (text != null) e.textContent = text;
    if (cls) e.className = cls;
    return e;
}

/// a switch (role="switch") bound to prefs[key]
function ffSwitch(prefs, key, onChange) {
    const sw = ffEl("button", null, "switch");
    sw.setAttribute("role", "switch");
    const set = () => { sw.classList.toggle("on", !!prefs[key]); sw.setAttribute("aria-checked", prefs[key] ? "true" : "false"); };
    set();
    sw.addEventListener("click", () => { prefs[key] = !prefs[key]; ffSave(prefs); set(); if (onChange) onChange(); });
    return sw;
}

/// a row of choices (like the app's segmented pickers) bound to prefs[key]
function ffChoice(prefs, key, options, onChange) {
    const g = ffEl("div", null, "seg");
    const draw = () => {
        g.replaceChildren();
        for (const [v, t] of options) {
            const b = ffEl("button", ffT(t), String(prefs[key]) === String(v) ? "on" : "");
            b.addEventListener("click", () => { prefs[key] = v; ffSave(prefs); draw(); if (onChange) onChange(); });
            g.appendChild(b);
        }
    };
    draw();
    return g;
}

/// which language an app key is of: after the tab 粵 / 客 / 日 / 瑞, 注音 (華語), or letters (台語) (as content.js)
function ffKeyLang(k) {
    const t = (k || "").split("\t")[1] || "";
    const c = t.charAt(0), cp = t.codePointAt(0) || 0;
    if (c === "粵") return "yue";
    if (c === "客") return "hak";
    if (c === "日") return "ja";
    if (c === "瑞") return "sv";
    if (c === "英") return "eng";
    if ((cp >= 0x3100 && cp <= 0x312F) || (cp >= 0x31A0 && cp <= 0x31BF) || c === "˙" || c === "字") return "zh";
    return "tw";
}

/// every word marked in this add-on (認識, 不熟, 收藏), with when, kept for its file in the sync folder also after
/// the words have gone to the app (ffMine: s key → [1 認識 / 2 不熟 / 3 熟悉, seconds], v key → seconds 收藏)
async function ffKeepMine(queue) {
    const r = await ffStore.get(["ffMine"]).catch(() => ({}));
    const m = r.ffMine || { s: {}, v: {} };
    // (and each word's sentences, the newest 5; a subtitle line's second-language line and its video, by sentence)
    m.f = m.f || {}; m.fi = m.fi || {}; m.gi = m.gi || {};
    for (const x of queue || []) {
        const t = (x.t || Date.now()) / 1000;
        const sx = (x.x || "").trim();
        if (sx && x.w !== "known" && x.w !== "group") {
            const l = (m.f[x.k] || []).filter(y => y !== sx);
            l.push(sx);
            m.f[x.k] = l.slice(-5);
            if (x.tr || x.g) m.fi[sx] = [x.tr || "", x.g || ""];
            if (x.g) m.gi[x.g] = [x.gn || x.g, x.gu || "", ""];
        }
        if (x.w === "known" || x.w === "unknown" || x.w === "familiar") { if (!m.s[x.k] || m.s[x.k][1] <= t) m.s[x.k] = [x.w === "known" ? 1 : x.w === "familiar" ? 3 : 2, t]; }
        else if (x.w === "saved") { if (!(m.v[x.k] >= t)) m.v[x.k] = t; }
    }
    // (the lines of sentences no longer kept: let go)
    const kept = new Set(Object.values(m.f).flat());
    for (const sx of Object.keys(m.fi)) if (!kept.has(sx)) delete m.fi[sx];
    await ffStore.set({ ffMine: m }).catch(() => {});
    return m;
}

/// 資料夾同步: every device's backup in the folder (方方詞卡-*.json, the app's iPhone / iPad / Android / Windows ones
/// and this add-on's), each word as it was changed last → the words you know and are learning, kept here as if the
/// app had sent them. → how many of each
async function ffReadFolder(files) {
    const best = new Map();       // key → [status, time]
    let read = 0;
    // (使用者: only the files of the user using the add-on; the users themselves from 方方詞卡-使用者.json)
    const pre = ffUserPrefix((await ffUsers()).cur);
    for (const f of files) {
        if (f.name === "方方詞卡-使用者.json") {
            try { const u = JSON.parse(await f.text()); if (u && u.app === "fangfang-profiles") await ffUsersMerge(u.users); } catch (e) {}
            continue;
        }
        if (!f.name.startsWith(pre) || !f.name.endsWith(".json") || /舊備份/.test(f.webkitRelativePath || "")) continue;
        let o;
        try { o = JSON.parse(await f.text()); } catch (e) { continue; }
        if (!o || o.app !== "fangfang-cards" || !o.status) continue;
        read++;
        const added = o.added || {};
        for (const [k, st] of Object.entries(o.status)) {
            const t = added[k] || 0, b = best.get(k);
            if (!b || t > b[1]) best.set(k, [st, t]);
        }
    }
    // (and the words marked here, by when, the newest winning)
    const mine = await ffKeepMine((await ffStore.get(["ffQueue"]).catch(() => ({}))).ffQueue || []);
    for (const [key, [st, t]] of Object.entries(mine.s)) {
        const b = best.get(key);
        if (!b || t > b[1]) best.set(key, [st, t]);
    }
    const k = {}, u = {}, m = {};
    for (const [key, [st]] of best) {
        if (st !== 1 && st !== 2 && st !== 3) continue;
        const head = key.split("\t")[0];
        if (!head) continue;
        const l = ffKeyLang(key), to = st === 2 ? u : k;
        (to[l] = to[l] || new Set()).add(head);
        // (熟悉: known, and by itself)
        if (st === 3) (m[l] = m[l] || new Set()).add(head);
    }
    const arr = x => Object.fromEntries(Object.entries(x).map(([l, s]) => [l, [...s]]));
    const r = await ffStore.get(["ffKnown"]).catch(() => ({}));
    const o = { v: 1, k: arr(k), u: arr(u), m: arr(m), f: (r.ffKnown && r.ffKnown.f) || [], at: Date.now(), from: "folder" };
    await ffStore.set({ ffKnown: o });
    const n = x => Object.values(x).reduce((a, s) => a + s.size, 0);
    return { files: read, known: n(k), unknown: n(u) };
}

/// this add-on's own file for the folder: the words chosen here (認識, 不熟, 收藏), in the app's backup form, so
/// the apps take them when they sync. Saved as a download: choose the sync folder when the browser asks.
async function ffFolderFile(queue, dir) {
    const f = await ffFolderBuild(queue);
    if (dir) {
        // (straight into the folder, in place of the one before)
        const w = await (await dir.getFileHandle(f.name, { create: true })).createWritable();
        await w.write(f.text); await w.close();
        return f;
    }
    const url = URL.createObjectURL(new Blob([f.text], { type: "application/json" }));
    const a = document.createElement("a");
    a.href = url; a.download = f.name;
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
    return f;
}

/// iPhone / iPad: Safari doesn't download a file made in the add-on's page, so it goes through the share sheet
/// (儲存到「檔案」 → the backup folder; one of the same name is replaced). Called straight from a tap, with the file
/// made beforehand (ffFolderBuild): the share sheet opens only from a tap.
const ffIOS = /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
function ffShareFile(f) {
    const file = new File([f.text], f.name, { type: "application/json" });
    return navigator.share({ files: [file] }).then(() => true, e => (e && e.name === "AbortError") ? false : Promise.reject(e));
}

/// this add-on's file for the folder: { name, text, n words }
async function ffFolderBuild(queue) {
    const r = await ffStore.get(["ffDeviceId"]).catch(() => ({}));
    let id = r.ffDeviceId;
    if (!id) { id = Math.random().toString(16).slice(2, 6).toUpperCase(); await ffStore.set({ ffDeviceId: id }).catch(() => {}); }
    const now = Date.now() / 1000;
    // (every word marked here, also the ones sent to the app already: each device's file has all of its own. The
    // words waiting are read now, not taken from the page: one marked on a video after this page was opened counts)
    const fresh = (await ffStore.get(["ffQueue"]).catch(() => ({}))).ffQueue || queue || [];
    const mine = await ffKeepMine(fresh);
    const status = {}, added = {}, saved = Object.assign({}, mine.v);
    for (const [key, [st, t]] of Object.entries(mine.s)) { status[key] = st; added[key] = t; }
    const browserName = /Firefox/i.test(navigator.userAgent) ? "Firefox" : (/Edg\//.test(navigator.userAgent) ? "Edge" : (/Chrome/i.test(navigator.userAgent) ? "Chrome" : "Safari"));
    // (each video's 懂 % as it was last, and its name)
    const all = (await ffStore.get(["ffSeenAll"]).catch(() => ({}))).ffSeenAll || {};
    const seen = {}, groupInfo = {};
    // (the language as a number, as the app keeps it: 1 華語, 2 台語, 3 粵語, 4 客語, 5 瑞典語, 6 英語, 7 日語)
    const LC = { zh: 1, tw: 2, yue: 3, hak: 4, sv: 5, eng: 6, ja: 7 };
    for (const [id, [name, u, pct, t, lang]] of Object.entries(all)) { seen[id] = LC[lang] ? [pct, t, LC[lang]] : [pct, t]; groupInfo[id] = [name, u, ""]; }
    for (const [id, i] of Object.entries(mine.gi || {})) if (!groupInfo[id]) groupInfo[id] = i;
    // (the sentences the words were saved from, kept used by the fi entries of sentences still kept)
    const found = mine.f || {}, foundInfo = {};
    const keptS = new Set(Object.values(found).flat());
    for (const [s, i] of Object.entries(mine.fi || {})) if (keptS.has(s)) foundInfo[s] = i;
    const obj = { app: "fangfang-cards", version: 1, exported: new Date().toISOString(), from: "add-on", status, added, saved,
        streak: {}, own: {}, ownInfo: {}, senses: {}, week: {}, weekStart: {}, srs: {}, log: {}, groupTime: {}, groupInfo, groupWords: {}, seen, found, foundInfo,
        // (the videos' words not sent to the app yet)
        videoWords: { lists: (await ffStore.get(["ffVidWords"]).catch(() => ({}))).ffVidWords || {}, cleared: {} } };
    const name = ffUserPrefix((await ffUsers()).cur) + "查詞-" + browserName + "-" + id + ".json";
    const text = JSON.stringify(obj, null, 1);
    const n = Object.keys(status).length + Object.keys(saved).length;
    return { name, text, n, now };
}

/// 立刻同步 where the browser can keep a folder (Chrome, Edge on a computer): the folder chosen once (again with
/// pick), then each time: every device's backup read (ffReadFolder) and this add-on's file written into it.
/// → {files, known, unknown, name, n}; null: no folder chosen
async function ffSyncFolder(queue, pick) {
    const db = await new Promise((ok, fail) => {
        const r = indexedDB.open("fangfang-sync", 1);
        r.onupgradeneeded = () => r.result.createObjectStore("h");
        r.onsuccess = () => ok(r.result); r.onerror = () => fail(r.error);
    });
    const io = (mode, f) => new Promise((ok, fail) => {
        const t = db.transaction("h", mode), q = f(t.objectStore("h"));
        q.onsuccess = () => ok(q.result); q.onerror = () => fail(q.error);
    });
    let dir = pick ? null : await io("readonly", st => st.get("dir")).catch(() => null);
    if (!dir) {
        dir = await window.showDirectoryPicker({ id: "fangfang", mode: "readwrite" }).catch(() => null);
        if (!dir) return null;
        await io("readwrite", st => st.put(dir, "dir")).catch(() => {});
    }
    if ((await dir.queryPermission({ mode: "readwrite" })) !== "granted" &&
        (await dir.requestPermission({ mode: "readwrite" })) !== "granted") return null;
    const files = [];
    for await (const [name, h] of dir.entries()) if (h.kind === "file" && /^方方詞卡[-@].*\.json$/.test(name)) files.push(await h.getFile());
    const r = await ffReadFolder(files);
    const w = await ffFolderFile(queue, dir);
    return Object.assign(r, { name: w.name, n: w.n, folder: dir.name });
}

/// 資料夾同步's buttons, for the settings page and the toolbar window: 立刻同步 (and 換資料夾) in sb, 讀資料夾 and
/// 把這裡選的詞存到資料夾 in fb, what happened in said
async function ffSyncControls(d, colour, saidClass) {
    const el = ffEl;
    // (Safari: no picking a whole folder, so its files: 選擇 → 全選 in 檔案)
    const safari = !(await fetch(browser.runtime.getURL("install/common.js")).then(r => r.ok, () => false));
    const pick = el("input");
    pick.type = "file"; pick.multiple = true; pick.style.display = "none";
    if (safari) pick.accept = ".json,application/json"; else pick.webkitdirectory = true;
    const fb = el("div", null, "btns");
    const readB = el("button", ffT("讀資料夾"), "act main");
    readB.style.setProperty("--c", colour);
    const saveB = el("button", ffT("存到資料夾"), "act");
    const said = el("p", "", saidClass);
    readB.addEventListener("click", () => pick.click());
    pick.addEventListener("change", async () => {
        said.textContent = ffT("讀取中…");
        try {
            const r = await ffReadFolder([...pick.files]);
            said.textContent = r.files ? ffT("讀了 ") + r.files + ffT(" 個裝置的備份：認識的詞 ") + r.known + ffT(" 個、不熟的詞 ") + r.unknown + ffT(" 個。")
                : ffT("資料夾中沒有備份");
            // (立刻同步 without a folder the browser keeps: now this add-on's file, saved where you choose; on an
            // iPhone / iPad with one more tap, for the share sheet)
            if (syncAfterRead && ffIOS) {
                ready = await ffFolderBuild(d.queue);
                saving = true;
                syncB.textContent = ffT("存回資料夾");
                said.textContent += ffT("再按「存回資料夾」→「儲存到檔案」→ 選備份資料夾 →「儲存」（問的時候按「取代」）。");
            } else if (syncAfterRead) {
                const w = await ffFolderFile(d.queue);
                said.textContent += ffT("存了 ") + w.n + ffT(" 個詞：") + w.name;
            }
        } catch (e) { said.textContent = ffT("無法讀取資料夾"); }
        syncAfterRead = false;
        pick.value = "";
    });
    // (iPhone / iPad: the file made beforehand, so the tap opens the share sheet straight away)
    let ready = null, saving = false;
    // (made again whenever words are marked in another tab, and when this page is shown again)
    const remake = () => { if (ffIOS) ffFolderBuild(d.queue).then(f => { ready = f; }, () => {}); };
    remake();
    if (browser.storage && browser.storage.onChanged) browser.storage.onChanged.addListener(ch => {
        if (ch.ffQueue || ch.ffSeenAll) remake();      // (not ffMine: making the file writes it)
    });
    document.addEventListener("visibilitychange", () => { if (document.visibilityState === "visible") remake(); });
    const shareNow = () => {
        if (!ready) { said.textContent = ffT("檔案準備中，請再按一次"); return; }
        const f = ready;
        ffShareFile(f).then(ok => {
            said.textContent = ok ? ffT("存了 ") + f.n + ffT(" 個詞：") + f.name : ffT("沒有存。");
        }, () => { said.textContent = ffT("此瀏覽器無法儲存檔案"); });
        ffFolderBuild(d.queue).then(x => { ready = x; }, () => {});
    };
    saveB.addEventListener("click", async () => {
        if (ffIOS) return shareNow();
        const r = await ffFolderFile(d.queue);
        said.textContent = ffT("存了 ") + r.n + ffT(" 個詞：") + r.name;
    });
    fb.append(readB, saveB);
    // 立刻同步: both ways in one go: every device's file read and merged (each word as it was changed last), then this
    // add-on's own file written beside them. Chrome / Edge on a computer: straight with the folder (chosen once).
    // Elsewhere (Safari, Firefox): its files picked, and this add-on's file saved as a download (into that folder:
    // the browser's download place set to it).
    const direct = !safari && typeof window.showDirectoryPicker === "function";
    const sb = el("div", null, "btns");
    const syncB = el("button", ffT("立刻同步"), "act main");
    syncB.style.setProperty("--c", colour);
    let syncAfterRead = false;
    const syncDirect = async pickNew => {
        said.textContent = ffT("同步中…");
        try {
            const r = await ffSyncFolder(d.queue, pickNew);
            said.textContent = !r ? ffT("未選擇資料夾或沒有權限")
                : ffT("同步了「") + r.folder + ffT("」：讀了 ") + r.files + ffT(" 個裝置的備份（認識的詞 ") + r.known + ffT(" 個、不熟的詞 ") + r.unknown + ffT(" 個），存了這裡選的 ") + r.n + ffT(" 個詞。");
        } catch (e) { said.textContent = ffT("同步失敗：無法存取資料夾"); }
    };
    syncB.addEventListener("click", async () => {
        if (direct) return syncDirect(false);
        if (saving) { saving = false; syncB.textContent = ffT("立刻同步"); return shareNow(); }
        syncAfterRead = true;
        pick.click();
    });
    sb.append(syncB, pick);
    if (direct) {
        const other = el("button", ffT("換資料夾"), "act");
        other.addEventListener("click", () => syncDirect(true));
        sb.appendChild(other);
    }
    return { safari, direct, sb, fb, said };
}

/// Safari (the add-on inside the app, its words made on the Mac) rather than Firefox (which installs its dictionaries
/// itself, with the converters in install/). 資料夾同步 is Safari's only
async function ffIsSafari() {
    return !(await fetch(browser.runtime.getURL("install/common.js")).then(r => r.ok, () => false));
}
