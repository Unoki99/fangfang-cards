// 華語 split into words: the same way as the app (ZhSegment.swift, ZhSegment.kt). The words most likely together:
// each word costs by how common it is (its place in the dictionary, 0 the most common), so 是正確的 is 是 正確 的 and
// not 是正 確 的 (是正 is a rare, old word). Then numbers stay together (一三一, 三分之一), a word written with a
// variant character is found (台灣 → 臺灣), and a run of loose "sound" characters is one foreign name (歐巴馬, 莎士比亞).
// Measured on 華語 text split by hand (中研院's, and the Universal Dependencies' 華語 one): see apple/tools/zh_segment.md.
"use strict";

const FFZhSeg = (() => {
    // a variant character, and how the dictionary writes it (only where that finds real words more than it misleads)
    const VAR_PAIRS = "台臺份分沈沉佈布佔占裏裡週周舖鋪樑梁砲炮祇只嚐嘗曬晒畫劃勳勛癡痴饑飢歎嘆鉅巨勾鉤盪蕩閑閒僱雇粘黏箇個歛斂游遊拚拼藉借燄焰喫吃砂沙伕夫鍊鏈呆待醣糖搥捶唸念鎌鐮";
    // how much a character is used for writing foreign sounds rather than in words (learned from CC-CEDICT's
    // transliterated names against ordinary text): "score:characters"
    const SOUND = "4.6:婭珞 4.4:賚 4.3:喀帕 4.2:忒斡腓茱 4.0:涅茲 3.9:迪 3.8:俾厄塔奎尼斯爾瑪瓦赫迦 3.7:亞曼洛狄盎盧薩陝霍 3.6:圭埃姆弗戈托拉汀諾 3.5:亨伯勒坎坦敖斐桑潘穆莎阿韋 3.4:伊噶孜巴庇撒納肋萊蒂錫 3.3:凱呂瑟緬耶茨鄂魯 3.2:克堡娜滬芭蘭貝賈邁 3.1:奧妮德摩朗杜琳莉鮑 3.0:勃卡島森沃罕羅菲 2.9:丹佩烏里 2.8:丁吉旺欽泰特珊紐艾達遜雅頓馬 2.7:倫喇塞孟布廷徽敦沁波祿芬蒲邦 2.6:威昆柏漠灶莫蘇蜀麥 2.5:俄傑努捷昂杭瓊甸疆米維 2.4:佐利奈寺庫扎林柯梅浦蒙雷 2.3:哈墨奴宋慕旗普柴禪翰隆魏黎龐 2.2:夫屯干格沙河猶翁贊辛 2.1:印古堪契岡彼朱汗瑞瓜福索臘麗 2.0:博卜哥嘉川彌族津浩狐盆芝茅西賓 1.9:乃察歐氏漢甘荷貢 1.8:伐佛凡哲廉恩戴松蓮錦 1.7:丘匹唐喬士安密寧耳蓋賴陶默 1.6:列加坡夏尚徹木班脈齊 1.5:君圖培奉康拿根棉登語谷郎 1.4:偉帖昌榮洪溫田盟葉赤騰 1.3:仁基富尤希席惠拜海烈縣肯豪陵 1.2:京依奇揚旦李梁派申皮群胡舒龍 1.1:南宗市查省科莊震額 1.0:勞土孔孫山愛朝港滿灣珠盛竹美藏賽鐵 0.9:北屏州慶比江若華 0.8:什底搜洞湖聖 0.7:內園帝提約路門黑 0.6:台右呼固城季左智義臺費釋雄黨 0.5:區半史毛法王畢立絲脫靈青 0.4:切多支施獎秋菜 0.3:令地寶座文易東留良英衛農那飛 0.2:劇度廣樓毒治獨略謝 0.1:剛思日明曲病草萬連金香";
    const NUM = "〇零一二三四五六七八九十百千萬億兩廿卅幾";
    const C = 30, K = -2, LATE = 1, VP = 2, NUMCOST = 2, UNKNOWN = 6, MAXL = 12;
    const RARE = 20000, NAME_AVG = 1.5;

    const VAR = new Map();
    { const a = Array.from(VAR_PAIRS); for (let i = 0; i + 1 < a.length; i += 2) VAR.set(a[i], a[i + 1]); }
    const SND = new Map();
    for (const part of SOUND.split(" ")) {
        const k = part.indexOf(":");
        const v = parseFloat(part.slice(0, k));
        for (const ch of part.slice(k + 1)) SND.set(ch, v);
    }
    const NUMS = new Set(Array.from(NUM));
    const isHan = ch => {
        const c = ch.codePointAt(0);
        return (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0xF900 && c <= 0xFAFF) ||
            (c >= 0x20000 && c <= 0x3FFFF) || c === 0x3007;
    };
    /** the word's form in the dictionary with the variant characters, or null when it has none */
    function varForm(w) {
        let out = "", any = false;
        for (const ch of w) { const s = VAR.get(ch); if (s) { out += s; any = true; } else out += ch; }
        return any ? out : null;
    }

    /**
     * chars: the text's characters (Array.from). rank(w): where the word is in the dictionary (0 the most common),
     * or null when it isn't a word. nc: how many words are common (past it, the rare ones); n: how many words.
     * Returns [{s, e, kind, w}]: kind "word" (w: the form to look up: as written, or with the variant), "num",
     * "name", or "other" (a character that isn't 漢字, or one the dictionary doesn't have).
     */
    function split(chars, rank, nc, n) {
        const len = chars.length;
        const best = new Array(len + 1).fill(Infinity), back = new Array(len + 1).fill(0), how = new Array(len + 1).fill(null);
        best[0] = 0;
        const look = w => {
            const r = rank(w);
            if (r != null) return [r, w, false];
            const v = varForm(w);
            if (v) { const r2 = rank(v); if (r2 != null) return [r2, v, true]; }
            return null;
        };
        const set = (e, c, i, h) => { if (c < best[e]) { best[e] = c; back[e] = i; how[e] = h; } };
        for (let i = 0; i < len; i++) {
            const b = best[i];
            if (b === Infinity) continue;
            if (!isHan(chars[i])) { set(i + 1, b, i, ["other"]); continue; }
            let found = false, w = "";
            for (let L = 1; L <= MAXL && i + L <= len; L++) {
                const ch = chars[i + L - 1];
                if (!isHan(ch)) break;
                w += ch;
                const f = look(w);
                if (!f) continue;
                found = true;
                let c = Math.log(f[0] + C) + K;
                if (f[0] >= nc) c += LATE;
                if (f[2]) c += VP;
                set(i + L, b + c, i, ["word", f[1]]);
            }
            // a number: two or more numeral characters together (and 三分之一)
            if (NUMS.has(chars[i])) {
                let j = i;
                while (j < len && NUMS.has(chars[j])) j++;
                for (let e = i + 2; e <= j; e++) set(e, b + NUMCOST, i, ["num"]);
                if (chars[j] === "分" && chars[j + 1] === "之" && j + 2 < len && NUMS.has(chars[j + 2])) {
                    let k = j + 2;
                    while (k < len && NUMS.has(chars[k])) k++;
                    set(k, b + NUMCOST, i, ["num"]);
                }
            }
            if (!found) set(i + 1, b + Math.log(n + C) + K + UNKNOWN, i, ["other"]);
        }
        const toks = [];
        for (let j = len; j > 0;) {
            const i = back[j], h = how[j];
            toks.push({ s: i, e: j, kind: h[0], w: h[0] === "word" ? h[1] : null });
            j = i;
        }
        toks.reverse();
        // foreign names: runs of loose pieces (one character, or a rare word) all of "sound" characters
        const loose = t => {
            if (t.kind === "num") return false;
            for (let k = t.s; k < t.e; k++) if (!isHan(chars[k]) || !SND.has(chars[k])) return false;
            if (t.e - t.s === 1) return true;
            if (t.kind !== "word") return false;
            const f = look(t.w);
            return !!f && f[0] >= RARE;
        };
        const out = [];
        for (let i = 0; i < toks.length;) {
            let j = i;
            while (j < toks.length && loose(toks[j])) j++;
            if (j - i >= 2) {
                const s = toks[i].s, e = toks[j - 1].e;
                let sum = 0;
                for (let k = s; k < e; k++) sum += SND.get(chars[k]);
                if (sum / (e - s) >= NAME_AVG) { out.push({ s, e, kind: "name", w: null }); i = j; continue; }
            }
            out.push(toks[i]); i++;
        }
        return out;
    }
    return { split, isHan, varForm };
})();
// (also for the add-on's background, a module: there this file's names aren't shared by themselves)
globalThis.FFZhSeg = FFZhSeg;
