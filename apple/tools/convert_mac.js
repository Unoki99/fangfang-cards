// 方方詞卡: runs the app's 瑞典語 converter (FangfangCards/Install/swedish.js) on a Mac without node, with what macOS
// has itself (JavaScript for Automation), so the Safari pop-up's Swedish is made the same way as the app's:
//   osascript -l JavaScript tools/convert_mac.js INSTALL_DIR folkets.xml sv_50k.txt|- zhwikt-sv.jsonl|- sv.json
//             [cedict_ts.u8|- [essay.txt|- [en-sv-enwiktionary.txt|- [en-cmn-enwiktionary.txt|- [ecdict.csv|-]]]]]
// (build-data.sh, build_sv; node tools/convert.js does the same where there's node)
function run(argv) {
    ObjC.import("Foundation");
    const read = p => {
        const s = $.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, null);
        const t = ObjC.unwrap(s);
        if (typeof t !== "string") throw new Error("can't read " + p);
        return t;
    };
    const host = {
        readText: read,
        readLines: (p, fn) => {
            const t = read(p);
            for (let i = 0; i < t.length;) {
                let j = t.indexOf("\n", i);
                if (j < 0) j = t.length;
                fn(t[j - 1] === "\r" && j > i ? t.slice(i, j - 1) : t.slice(i, j));
                i = j + 1;
            }
        },
        writeText: (p, t) => {
            if (!$(t).writeToFileAtomicallyEncodingError($(p), true, $.NSUTF8StringEncoding, null)) throw new Error("can't write " + p);
        },
        log: t => console.log(t),
        progress: () => {},
    };
    const opt = x => (x && x !== "-" ? x : null);
    const [dir, folkets, freq, zhwikt, out, cedict, essay, svtable, zhtable, ecdict] = argv;
    const args = { folkets, freq: opt(freq), zhwikt: opt(zhwikt), out, cedict: opt(cedict), essay: opt(essay), svtable: opt(svtable), zhtable: opt(zhtable), ecdict: opt(ecdict) };
    const code = read(dir + "/common.js") + "\n" + read(dir + "/swedish.js") + "\nbuildSwedish(args);";
    new Function("host", "args", code)(host, args);
    return "";
}
