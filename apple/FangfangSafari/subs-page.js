// 方方詞卡 查詞 → 影片字幕, the part that runs in the page itself (YouTube, Viki, Disney+ …): it sees the subtitles the video
// player downloads and hands a copy to the extension, which shows them in its subtitle panel. On YouTube it also
// lists the video's subtitle languages and, when asked, has the player load the one wanted.
// (It reads nothing else and sends nothing anywhere: window.postMessage stays inside the page.)
(() => {
    // (only in the page's own world: in the extension's world the page's downloads can't be seen)
    if (typeof browser !== "undefined" && browser.runtime && browser.runtime.id) return;
    if (window.__ffSubsPage) return;
    window.__ffSubsPage = true;

    const post = (kind, url, text, id) => { try { window.postMessage({ __ffSubs: 1, kind, url, text, id }, "*"); } catch (e) {} };
    // (Netflix's subtitle files have no name: "https://….nflxvideo.net/?o=…"; the video's own pieces are /range/…)
    const looks = url => /timedtext|\.(web)?vtt\b|\.srt\b|\.ttml2?\b|\.dfxp\b|subtitle|caption/i.test(url || "") ||
        (/(^|\.)netflix\.com$/.test(location.hostname) && /nflxvideo\.net\/\?o=/i.test(url || ""));
    // (a stream's list of its parts, e.g. Viki's manifest.mpd or an .m3u8: where the whole subtitle file of each
    // language is, when the player itself only loads it piece by piece)
    const manifest = url => /\.m3u8\b|\.mpd\b/i.test(url || "");

    // a copy of each subtitle file the player downloads
    const fetch0 = window.fetch;
    if (fetch0) window.fetch = function (...a) {
        const p = fetch0.apply(this, a);
        try {
            const url = (a[0] && a[0].url) || String(a[0]);
            if (looks(url)) p.then(r => r.clone().text()).then(t => post("file", url, t)).catch(() => {});
            else if (manifest(url)) p.then(r => r.clone().text()).then(t => post("manifest", url, t)).catch(() => {});
        } catch (e) {}
        return p;
    };
    const open0 = XMLHttpRequest.prototype.open, send0 = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.open = function (m, url, ...rest) {
        try { this.__ffUrl = String(url); } catch (e) {}
        return open0.call(this, m, url, ...rest);
    };
    XMLHttpRequest.prototype.send = function (...a) {
        if (this.__ffUrl && manifest(this.__ffUrl) && !looks(this.__ffUrl)) this.addEventListener("load", () => {
            try {
                const t = this.responseType === "arraybuffer" ? new TextDecoder().decode(this.response) : (this.responseType === "" || this.responseType === "text" ? this.responseText : "");
                if (t) post("manifest", this.__ffUrl, t);
            } catch (e) {}
        });
        if (this.__ffUrl && looks(this.__ffUrl)) this.addEventListener("load", () => {
            try {
                if (this.responseType === "" || this.responseType === "text") post("file", this.__ffUrl, this.responseText);
                else if (this.responseType === "json") post("file", this.__ffUrl, JSON.stringify(this.response));
                else if (this.responseType === "arraybuffer") post("file", this.__ffUrl, new TextDecoder().decode(this.response));
            } catch (e) {}
        });
        return send0.apply(this, a);
    };

    // YouTube: the video's subtitle languages; the player loading one of them
    const player = () => document.getElementById("movie_player") || document.querySelector(".html5-video-player");
    function tracks() {
        const p = player();
        let pr = null;
        try { pr = p && p.getPlayerResponse ? p.getPlayerResponse() : null; } catch (e) {}
        pr = pr || window.ytInitialPlayerResponse;
        const list = (pr && pr.captions && pr.captions.playerCaptionsTracklistRenderer &&
            pr.captions.playerCaptionsTracklistRenderer.captionTracks) || [];
        const vid = pr && pr.videoDetails && pr.videoDetails.videoId;
        // (the languages YouTube can translate the subtitles into: 自動翻譯)
        const trans = ((pr && pr.captions && pr.captions.playerCaptionsTracklistRenderer &&
            pr.captions.playerCaptionsTracklistRenderer.translationLanguages) || []).map(t => ({
            lang: t.languageCode, name: (t.languageName && (t.languageName.simpleText || (t.languageName.runs && t.languageName.runs.map(r => r.text).join("")))) || t.languageCode }));
        // (not in the page's own data: the player's list, once its subtitles are loaded)
        if (!trans.length) try {
            for (const t of (p && p.getOption && p.getOption("captions", "translationLanguages")) || [])
                if (t.languageCode) trans.push({ lang: t.languageCode, name: typeof t.languageName === "string" ? t.languageName : t.languageCode });
        } catch (e) {}
        post("tracks", location.href, JSON.stringify({ vid, trans, tracks: list.map(t => ({
            lang: t.languageCode, kind: t.kind || "", url: t.baseUrl, tr: t.isTranslatable !== false,
            name: (t.name && (t.name.simpleText || (t.name.runs && t.name.runs.map(r => r.text).join("")))) || t.languageCode,
        })) }));
    }
    // (the player's own track object when it has one: then automatic subtitles are switched to as well)
    function use(lang, kind, tl, tlName) {
        const p = player();
        if (!p) return;
        try { if (p.loadModule) p.loadModule("captions"); } catch (e) {}
        let tr = null;
        try {
            const list = (p.getOption && p.getOption("captions", "tracklist")) || [];
            tr = list.find(t => t.languageCode === lang && (t.kind || "") === kind) || list.find(t => t.languageCode === lang) || null;
        } catch (e) {}
        tr = tr ? { ...tr } : (kind ? { languageCode: lang, kind } : { languageCode: lang });
        // (自動翻譯: the same subtitles, translated by YouTube)
        if (tl) tr.translationLanguage = { languageCode: tl, languageName: tlName || tl };
        else delete tr.translationLanguage;
        try { p.setOption("captions", "track", tr); } catch (e) {}
    }
    window.addEventListener("message", e => {
        const d = e.data;
        if (!d || e.source !== window) return;
        if (d.__ffSubsAsk === "tracks") tracks();
        else if (d.__ffSubsAsk === "use" && d.lang) use(d.lang, d.kind || "", d.tl || "", d.tlName || "");
        // (a file the page may load, asked for by the extension: a stream's whole subtitles, its list of parts)
        else if (d.__ffSubsAsk === "get" && d.url && d.id) {
            fetch0.call(window, d.url).then(r => r.ok ? r.text() : "").then(t => post("got", d.url, t, d.id)).catch(() => post("got", d.url, "", d.id));
        }
    });
    post("hello", location.href, "");
})();
