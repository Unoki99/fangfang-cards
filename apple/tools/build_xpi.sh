#!/bin/bash
# The add-on for Firefox (.xpi) from FangfangSafari:  bash build_xpi.sh OUT.xpi
# (without nativeMessaging: that is only for Safari's copy of what's stored, and Firefox would ask about it)
set -e
OUT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; A="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"
mkdir -p "$T/x/install"
cp "$A"/FangfangSafari/*.js "$A"/FangfangSafari/*.html "$A"/FangfangSafari/*.png "$A"/FangfangSafari/f-* "$T/x/"
python3 - "$A/FangfangSafari/manifest.json" "$T/x/manifest.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf8"))
m["permissions"] = [p for p in m["permissions"] if p != "nativeMessaging"]
json.dump(m, open(sys.argv[2], "w", encoding="utf8"), ensure_ascii=False, indent=4)
PY
for l in cantonese common english hakka mandarin swedish taigi; do cp "$A/FangfangCards/Install/$l.js" "$T/x/install/"; done
cp "$A/FangfangCards/Install/twown.json" "$T/x/install/"
cp "$A/tools/tw_en_addon.tsv" "$T/x/install/tw_en.tsv"
cp "$A/FangfangCards/sv_zh.txt" "$T/x/install/"
(cd "$T/x" && zip -qr -X "$T/out.xpi" .)
mv -f "$T/out.xpi" "$OUT"
