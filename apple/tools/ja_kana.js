// 日語: the keys of the words usually written in kana (JMdict's "uk" on the first meaning) → FangfangCards/ja_kana.txt
//   node tools/ja_kana.js JMdict_e_examp.gz FangfangCards/ja_kana.txt
const fs = require("fs"), zlib = require("zlib"), vm = require("vm"), path = require("path");
const ctx = { host: { log() {}, progress() {} } };
vm.createContext(ctx);
const dir = path.join(__dirname, "../FangfangCards/Install");
for (const f of ["common.js", "japanese.js"]) if (fs.existsSync(path.join(dir, f))) vm.runInContext(fs.readFileSync(path.join(dir, f), "utf8"), ctx);
ctx.xml = zlib.gunzipSync(fs.readFileSync(process.argv[2])).toString();
const keys = new Set(), out = ["# JMdict's words usually written in kana (EDRDG, CC BY-SA 4.0). Made by tools/ja_kana.js"];
for (const [, kanji, kana, senses] of vm.runInContext("buildJmdict(xml, {})", ctx)) {
    let k = (kanji.length ? kanji[0] : kana[0]) + "\t日" + kana[0];
    while (keys.has(k)) k += "＊";
    keys.add(k);
    if (kanji.length && senses[0][2].includes("uk")) out.push(k);
}
fs.writeFileSync(process.argv[3], out.join("\n") + "\n");
