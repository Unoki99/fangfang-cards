#!/bin/bash
# 方方詞卡: builds the app's word data (FangfangCards/dict.json and cards.json) from the
# Ministry of Education's 臺灣台語常用詞辭典 file (kautian.ods). The data isn't stored in this
# repository: the dictionary's license (CC BY-ND 3.0 TW) doesn't allow sharing changed versions,
# so everyone builds their own copy from the original file.
#   bash build-data.sh                 (downloads kautian.ods: from this project's copy in unoki99/fangfang-data, else the MOE website)
#   bash build-data.sh ~/Downloads/kautian.ods
#   bash build-data.sh zh              (only the 華語 data, FangfangCards/zh.json)
#   bash build-data.sh ime             (only the input method codes, FangfangCards/inputcodes.json)
#   bash build-data.sh yue             (only the 粵語 data, FangfangCards/yue.json)
#   bash build-data.sh yue ~/Downloads/kaikki.org-dictionary-Chinese.jsonl   (with that Wiktionary file)
#   bash build-data.sh hak             (only the 客語 data, FangfangCards/hak.json)
#   bash build-data.sh twen            (only the 台語 words' English from Wiktionary, FangfangCards/tw_en.json)
#   bash build-data.sh sc              (only the 華語 words' 四川話 readings from Wiktionary, FangfangCards/zh_sc.json)
#   bash build-data.sh sv              (only the 瑞典語 data, FangfangCards/sv.json: Folkets lexikon, for the Safari pop-up)
#   bash build-data.sh en              (only the 英語 data, FangfangCards/en.json: ECDICT, for the Safari pop-up)
#   bash build-data.sh grammar         (only the 華語 語法檢查 data, FangfangCards/zh_grammar.sqlite: jieba's words, CC-CEDICT,
#                                       Tatoeba and Chinese Wikipedia, about 3 GB downloaded once and 20–40 minutes)
#   bash build-data.sh grammar small   (the same without Wikipedia: a few minutes, the checker knows much less)
#   bash build-data.sh safari          (only the words inside the Safari extension, FangfangSafari/d-*.json)
#   Downloaded files are kept (~/Library/Caches/FangfangCards/sources) and used again next time; FANGFANG_REFRESH=1 downloads them again.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ODS="$1"
ONLY_ZH=""
# the dictionaries' original files: first from the unchanged copies in this project's GitHub repository
# (unoki99/fangfang-data, the same as the app uses), then from where they're published
MIRROR="${FANGFANG_MIRROR:-https://raw.githubusercontent.com/unoki99/fangfang-data/main}"
# (維基詞典's Chinese pages, for 粵語, 台語's English and 四川話: tools/wikt_lines.py reads this project's copy in
# fangfang-data/common, downloaded once into the temporary folder for all three, else kaikki.org)
export FANGFANG_MIRROR="$MIRROR"
# every file downloaded is kept here, so the next build uses it again instead of downloading it again
# (FANGFANG_REFRESH=1 bash build-data.sh … downloads them again, e.g. for a newer version of a dictionary)
if [ -n "$FANGFANG_CACHE" ]; then CACHE="$FANGFANG_CACHE"
elif [ "$(uname)" = "Darwin" ]; then CACHE="$HOME/Library/Caches/FangfangCards/sources"
else CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/fangfang-cards/sources"; fi
mkdir -p "$CACHE"
export FANGFANG_WIKT_CACHE="$CACHE/wiktionary-zh.jsonl.gz"
[ -n "$FANGFANG_REFRESH" ] && rm -f "$FANGFANG_WIKT_CACHE"
# (the name a file is kept under: the place it's from, so two files called the same aren't mixed up)
cached() { echo "$CACHE/$(printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_' | tail -c 180)"; }
# grab <dest> <url>: a file with no copy in fangfang-data, kept like fetch's
grab() {
  local c; c="$(cached "$2")"
  if [ -z "$FANGFANG_REFRESH" ] && [ -s "$c" ]; then cp "$c" "$1"; return 0; fi
  curl -fsSL -o "$1" "$2" || return 1
  cp "$1" "$c" 2>/dev/null || true
}
# fetch <file> <path in fangfang-data, or -> <the original's address> [big]
# (each file says where it came from: fangfang-data, or the place it's published, or neither)
fetch() {
  local dest="$1" m="$2" url="$3" opt="-fsSL" name c
  name="$(basename "$dest")"
  # (downloaded before: the copy kept)
  if [ "$m" = "-" ]; then c="$(cached "$url")"; else c="$(cached "$m")"; fi
  if [ -z "$FANGFANG_REFRESH" ] && [ -s "$c" ]; then cp "$c" "$dest"; echo "  $name  ← 之前下載的（$CACHE）"; return 0; fi
  _fetch "$@" || return 1
  cp "$dest" "$c" 2>/dev/null || true
}
_fetch() {
  local dest="$1" m="$2" url="$3" opt="-fsSL" name
  name="$(basename "$dest")"
  [ "$4" = "big" ] && opt="-fL --progress-bar"
  if [ "$m" != "-" ]; then
    local q
    q=$(/usr/bin/env python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$m")
    if curl $opt -o "$dest" "$MIRROR/$q" 2>/dev/null; then echo "  $name  ← fangfang-data（$MIRROR/$m）"; return 0; fi
    rm -f "$dest"
  fi
  if curl $opt -o "$dest" "$url"; then
    echo "  $name  ← 原本發布的地方（$([ "$m" != "-" ] && echo "fangfang-data 沒有這個檔案，")$url）"; return 0
  fi
  echo "  $name  ✗ 下載不到（試過：$([ "$m" != "-" ] && echo "fangfang-data、")$url）"
  return 1
}
[ "$ODS" = "zh" ] && { ONLY_ZH=1; ODS=""; }
# 輸入法拆碼: 倉頡 and 五筆 from Rime (LGPL-3.0); 無蝦米 only from your own table (tools/*.cin)
build_ime() {
  echo "下載倉頡、五筆碼表（Rime）…"
  fetch "$TMP/cj.yaml" zh/cj.yaml "https://raw.githubusercontent.com/rime/rime-cangjie/master/cangjie5.base.dict.yaml"
  fetch "$TMP/cjx.yaml" zh/cjx.yaml "https://raw.githubusercontent.com/rime/rime-cangjie/master/cangjie5.extended.dict.yaml"
  fetch "$TMP/wb.yaml" zh/wb.yaml "https://raw.githubusercontent.com/rime/rime-wubi/master/wubi86.dict.yaml"
  [ -f "$TMP/cedict_ts.u8" ] || fetch "$TMP/cedict_ts.u8" common/cedict_ts.u8 "https://raw.githubusercontent.com/cschiller/zhongwen/main/data/cedict_ts.u8" || true
  LIU=$(ls "$HERE"/tools/*.cin 2>/dev/null | head -1)
  /usr/bin/env python3 "$HERE/tools/build_inputcodes.py" "$TMP/cj.yaml" "$TMP/cjx.yaml" "$TMP/wb.yaml" "$HERE/FangfangCards/inputcodes.json" \
    "${LIU:--}" $([ -f "$TMP/cedict_ts.u8" ] && echo "$TMP/cedict_ts.u8") > /dev/null
}
if [ "$ODS" = "ime" ]; then build_ime; echo "✓ 完成：FangfangCards/inputcodes.json"; exit 0; fi
# 粵語: CC-CEDICT + CC-Canto (CC BY-SA), rime-cantonese (CC BY), 開放粵語字典 (CC BY), and Wiktionary's Chinese
# entries as extracted by kaikki.org (CC BY-SA): meanings, example sentences, the 華語 words, recordings
build_yue() {
  D="$TMP/yue"; mkdir -p "$D"
  G="https://raw.githubusercontent.com"
  echo "下載粵語資料（CC-CEDICT、CC-Canto、rime-cantonese、開放粵語字典）…"
  fetch "$D/cedict_ts.u8" common/cedict_ts.u8 "$G/cschiller/zhongwen/main/data/cedict_ts.u8"
  fetch "$D/CC-CANTO.txt" yue/CC-CANTO.txt "$G/aaronhktan/jyut-dict/main/src/dictionaries/cedict/data/CC-CANTO.txt"
  fetch "$D/READINGS.txt" yue/READINGS.txt "$G/aaronhktan/jyut-dict/main/src/dictionaries/cedict/data/READINGS.txt"
  for f in jyut6ping3.words.dict.yaml jyut6ping3.chars.dict.yaml essay-cantonese.txt; do
    fetch "$D/$f" "yue/$f" "$G/rime/rime-cantonese/main/$f"
  done
  fetch "$D/yyzd.txt" yue/yyzd.txt "$G/kfcd/yyzd/master/dist/tsv/%E7%B9%81%E9%AB%94/%E7%B2%B5%E8%AA%9E%E5%AD%97%E5%85%B8_%28%E7%B2%B5%E6%8B%BC%29.txt"
  # Wiktionary: the file given, or kaikki.org's in Downloads / on the Desktop, else this project's copy (fangfang-data),
  # else kaikki.org (tools/wikt_lines.py)
  K="${1:-}"
  for c in "$HOME/Downloads/kaikki.org-dictionary-Chinese.jsonl" "$HOME/Desktop/kaikki.org-dictionary-Chinese.jsonl"; do
    [ -z "$K" ] && [ -f "$c" ] && K="$c"
  done
  if [ -z "$K" ]; then echo "下載維基詞典的中文資料（這個專案在 GitHub 上的副本，下載不到才從 kaikki.org）…"; K="-"; fi
  echo "整理粵語資料中…（大概一兩分鐘）"
  /usr/bin/env python3 "$HERE/tools/build_cantonese.py" "$D" "$HERE/FangfangCards/yue.json" "$K"
  # (the same Wiktionary file: the 台語 words' English too)
  if [ -f "$HERE/FangfangCards/dict.json" ]; then
    echo "整理台語詞的英文解釋（維基詞典）…"
    /usr/bin/env python3 "$HERE/tools/build_tw_english.py" "$HERE/FangfangCards/dict.json" "$HERE/FangfangCards/tw_en.json" "$K" || true
  fi
  # (and the 華語 words' 四川話 readings)
  if [ -f "$HERE/FangfangCards/zh.json" ]; then
    echo "整理華語詞的四川話讀音（維基詞典）…"
    /usr/bin/env python3 "$HERE/tools/build_sichuan.py" "$HERE/FangfangCards/zh.json" "$HERE/FangfangCards/zh_sc.json" "$K" || true
  fi
}
# 台語: English for the 教育部 dictionary's words, from Wiktionary (a file of its own; dict.json isn't changed)
build_twen() {
  [ -f "$HERE/FangfangCards/dict.json" ] || { echo "✗ 先要有台語詞典資料（dict.json）。"; return 1; }
  K="${1:-}"
  for c in "$HOME/Downloads/kaikki.org-dictionary-Chinese.jsonl" "$HOME/Desktop/kaikki.org-dictionary-Chinese.jsonl"; do
    [ -z "$K" ] && [ -f "$c" ] && K="$c"
  done
  if [ -z "$K" ]; then echo "下載維基詞典的中文資料（這個專案在 GitHub 上的副本，下載不到才從 kaikki.org）…"; K="-"; fi
  echo "整理台語詞的英文解釋（維基詞典）…"
  /usr/bin/env python3 "$HERE/tools/build_tw_english.py" "$HERE/FangfangCards/dict.json" "$HERE/FangfangCards/tw_en.json" "$K"
}
if [ "$ODS" = "twen" ]; then build_twen "$2"; echo "✓ 完成：FangfangCards/tw_en.json"; exit 0; fi
# 華語 → 四川話: the 四川話 (成都) readings of the 華語 dictionary's words, from Wiktionary (a file of its own)
build_sc() {
  [ -f "$HERE/FangfangCards/zh.json" ] || { echo "✗ 先要有華語詞典資料（zh.json）。"; return 1; }
  K="${1:-}"
  for c in "$HOME/Downloads/kaikki.org-dictionary-Chinese.jsonl" "$HOME/Desktop/kaikki.org-dictionary-Chinese.jsonl"; do
    [ -z "$K" ] && [ -f "$c" ] && K="$c"
  done
  if [ -z "$K" ]; then echo "下載維基詞典的中文資料（這個專案在 GitHub 上的副本，下載不到才從 kaikki.org）…"; K="-"; fi
  echo "整理華語詞的四川話讀音（維基詞典）…"
  /usr/bin/env python3 "$HERE/tools/build_sichuan.py" "$HERE/FangfangCards/zh.json" "$HERE/FangfangCards/zh_sc.json" "$K"
}
if [ "$ODS" = "sc" ]; then build_sc "$2"; echo "✓ 完成：FangfangCards/zh_sc.json"; exit 0; fi
if [ "$ODS" = "safari" ]; then
  /usr/bin/env python3 "$HERE/tools/build_safari.py" "$HERE/FangfangCards/" "$HERE/FangfangSafari/" && echo "✓ 完成：FangfangSafari/d-*.json"
  exit 0
fi
if [ "$ODS" = "yue" ]; then build_yue "$2"; echo "✓ 完成：FangfangCards/yue.json"; exit 0; fi
# 客語: 教育部《臺灣客語辭典》, one file per accent (CC BY-ND 3.0 TW, like the 台語 dictionary: built here, not shared)
build_hak() {
  D="$TMP/hak"; mkdir -p "$D"
  echo "下載教育部《臺灣客語辭典》資料（四縣、海陸、大埔、饒平、詔安、南四縣）…"
  B="https://hakkadict.moe.edu.tw/static/resource/%E5%AE%A2%E8%AA%9E%E8%B3%87%E6%BA%90%E4%B8%8B%E8%BC%89/%E6%9C%AC%E8%BE%AD%E5%85%B8%E7%9A%84%E6%96%87%E5%AD%97"
  for a in 四縣 海陸 大埔 饒平 詔安 南四縣; do
    # (the file name, percent-encoded: …腔詞條詞目文字.ods)
    U=$(/usr/bin/env python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1] + "腔詞條詞目文字.ods"))' "$a")
    fetch "$D/${a}腔詞條詞目文字.ods" "hak/${a}腔詞條詞目文字.ods" "$B/$U" || { [ "$a" = "四縣" ] && { echo "✗ 下載不到四縣腔的資料。"; return 1; }; echo "  （下載不到${a}腔，先跳過）"; }
  done
  [ -f "$TMP/essay.txt" ] || fetch "$TMP/essay.txt" common/essay.txt "https://raw.githubusercontent.com/rime/rime-essay/master/essay.txt" || true
  [ -f "$TMP/cedict_ts.u8" ] || fetch "$TMP/cedict_ts.u8" common/cedict_ts.u8 "https://raw.githubusercontent.com/cschiller/zhongwen/main/data/cedict_ts.u8" || true
  echo "整理客語資料中…"
  /usr/bin/env python3 "$HERE/tools/build_hakka.py" "$D" "$HERE/FangfangCards/hak.json" \
    "$([ -f "$TMP/essay.txt" ] && echo "$TMP/essay.txt" || echo -)" "$([ -f "$TMP/cedict_ts.u8" ] && echo "$TMP/cedict_ts.u8" || echo -)" > /dev/null
}
if [ "$ODS" = "hak" ]; then build_hak; echo "✓ 完成：FangfangCards/hak.json"; exit 0; fi
# 瑞典語: Folkets lexikon (KTH, CC BY-SA 2.5), FrequencyWords (CC BY-SA 4.0), the Chinese Wiktionary's Swedish words
# (kaikki.org, CC BY-SA): the same as the app makes with Install/swedish.js
build_sv() {
  D="$TMP/sv"; mkdir -p "$D"
  echo "下載 Folkets lexikon…"
  fetch "$D/folkets.xml" sv/folkets.xml "https://raw.githubusercontent.com/antonlisq/convert-dict/main/folkets_sv_en_public.xml" \
    || grab "$D/folkets.xml" "http://folkets-lexikon.csc.kth.se/folkets/folkets_sv_en_public.xml" \
    || { echo "✗ 下載不到 Folkets lexikon。"; return 1; }
  fetch "$D/sv_50k.txt" sv/sv_50k.txt "https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/sv/sv_50k.txt" || rm -f "$D/sv_50k.txt"
  echo "下載維基詞典的瑞典語詞（中文解釋，約 60 MB）…"
  fetch "$D/zh.jsonl" sv/zhwikt-sv.jsonl "https://kaikki.org/zhwiktionary/%E7%91%9E%E5%85%B8%E8%AA%9E/kaikki.org-dictionary-%E7%91%9E%E5%85%B8%E8%AA%9E.jsonl" big || rm -f "$D/zh.jsonl"
  # (CC-CEDICT, for 華語 meanings guessed from the English ones)
  [ -f "$TMP/cedict_ts.u8" ] || fetch "$TMP/cedict_ts.u8" common/cedict_ts.u8 "https://raw.githubusercontent.com/cschiller/zhongwen/main/data/cedict_ts.u8" || true
  [ -f "$TMP/essay.txt" ] || fetch "$TMP/essay.txt" common/essay.txt "https://raw.githubusercontent.com/rime/rime-essay/master/essay.txt" || true
  echo "整理瑞典語資料中…"
  /usr/bin/env python3 "$HERE/tools/build_swedish.py" "$D/folkets.xml" "$([ -f "$D/sv_50k.txt" ] && echo "$D/sv_50k.txt" || echo -)" \
    "$([ -f "$D/zh.jsonl" ] && echo "$D/zh.jsonl" || echo -)" "$HERE/FangfangCards/sv.json" "$([ -f "$TMP/cedict_ts.u8" ] && echo "$TMP/cedict_ts.u8" || echo -)" \
    "$([ -f "$TMP/essay.txt" ] && echo "$TMP/essay.txt" || echo -)"
}
if [ "$ODS" = "sv" ]; then build_sv; echo "✓ 完成：FangfangCards/sv.json"; exit 0; fi
# 英語: ECDICT (MIT), CMUdict (BSD), Folkets lexikon the other way round (CC BY-SA 2.5), FrequencyWords (CC BY-SA 4.0),
# CC-CEDICT's pairs for 正體 (CC BY-SA): the same as the app makes with Install/english.js
build_en() {
  D="$TMP/en"; mkdir -p "$D"
  echo "下載 ECDICT（約 65 MB）…"
  fetch "$D/ecdict.csv" en/ecdict.csv "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv" big \
    || { echo "✗ 下載不到 ECDICT。"; return 1; }
  fetch "$D/cmudict.dict" en/cmudict.dict "https://raw.githubusercontent.com/cmusphinx/cmudict/master/cmudict.dict" || rm -f "$D/cmudict.dict"
  fetch "$D/folkets.xml" sv/folkets.xml "https://raw.githubusercontent.com/antonlisq/convert-dict/main/folkets_sv_en_public.xml" || rm -f "$D/folkets.xml"
  fetch "$D/sv_50k.txt" sv/sv_50k.txt "https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/sv/sv_50k.txt" || rm -f "$D/sv_50k.txt"
  [ -f "$TMP/cedict_ts.u8" ] || fetch "$TMP/cedict_ts.u8" common/cedict_ts.u8 "https://raw.githubusercontent.com/cschiller/zhongwen/main/data/cedict_ts.u8" || true
  echo "整理英語資料中…"
  opt() { [ -f "$1" ] && echo "$1" || echo -; }
  /usr/bin/env python3 "$HERE/tools/build_english.py" "$D/ecdict.csv" "$(opt "$D/cmudict.dict")" "$(opt "$D/folkets.xml")" \
    "$(opt "$D/sv_50k.txt")" "$(opt "$TMP/cedict_ts.u8")" "$HERE/FangfangCards/en.json"
}
if [ "$ODS" = "en" ]; then build_en; echo "✓ 完成：FangfangCards/en.json"; exit 0; fi
# 華語 語法檢查: how often each word follows each other one, counted in Tatoeba's Mandarin sentences (CC BY 2.0 FR)
# and Chinese Wikipedia (CC BY-SA 4.0), with jieba's words (MIT) and CC-CEDICT (CC BY-SA 4.0); the app's offline
# grammar checker (轉換 → 語法) compares what you write with them
build_grammar() {
  D="$CACHE/grammar"; mkdir -p "$D"
  echo "下載語法檢查的資料（詞表、CC-CEDICT、Tatoeba）…"
  [ -s "$D/dict.txt.big" ] && [ -z "$FANGFANG_REFRESH" ] || grab "$D/dict.txt.big" "https://raw.githubusercontent.com/fxsjy/jieba/master/extra_dict/dict.txt.big" || { echo "✗ 下載不到 jieba 的詞表。"; return 1; }
  [ -s "$D/cedict_ts.u8" ] && [ -z "$FANGFANG_REFRESH" ] || fetch "$D/cedict_ts.u8" common/cedict_ts.u8 "https://raw.githubusercontent.com/cschiller/zhongwen/main/data/cedict_ts.u8" || { echo "✗ 下載不到 CC-CEDICT。"; return 1; }
  [ -s "$D/cmn_sentences.tsv.bz2" ] && [ -z "$FANGFANG_REFRESH" ] || grab "$D/cmn_sentences.tsv.bz2" "https://downloads.tatoeba.org/exports/per_language/cmn/cmn_sentences.tsv.bz2" || echo "  （下載不到 Tatoeba 的句子，先跳過）"
  WIKI=""
  if [ "$1" != "small" ]; then
    W="$D/zhwiki-latest-pages-articles.xml.bz2"
    if [ ! -s "$W" ] || [ -n "$FANGFANG_REFRESH" ]; then
      echo "下載中文維基百科（大概 3 GB，只下載一次，留在 $D）…"
      curl -fL --progress-bar -o "$W.part" "https://dumps.wikimedia.org/zhwiki/latest/zhwiki-latest-pages-articles.xml.bz2" && mv "$W.part" "$W" \
        || { rm -f "$W.part"; echo "  （下載不到維基百科，只用 Tatoeba 的句子）"; }
    fi
    [ -s "$W" ] && WIKI="--wiki $W"
  fi
  echo "數句子裡的詞（要一段時間；維基百科大概 20–40 分鐘）…"
  /usr/bin/env python3 "$HERE/tools/build_zh_grammar.py" "$HERE/FangfangCards/zh_grammar.sqlite" \
    --jieba "$D/dict.txt.big" --cedict "$D/cedict_ts.u8" \
    $([ -s "$D/cmn_sentences.tsv.bz2" ] && echo "--tatoeba $D/cmn_sentences.tsv.bz2") $WIKI
}
if [ "$ODS" = "grammar" ]; then build_grammar "$2"; echo "✓ 完成：FangfangCards/zh_grammar.sqlite"; exit 0; fi
if [ -n "$ONLY_ZH" ]; then :; elif [ -z "$ODS" ]; then
  ODS="$TMP/kautian.ods"
  echo "下載教育部《臺灣台語常用詞辭典》資料（kautian.ods）…"
  fetch "$ODS" tw/kautian.ods "https://sutian.moe.edu.tw/media/senn/ods/kautian.ods" big
fi
[ -n "$ONLY_ZH" ] || [ -f "$ODS" ] || { echo "✗ 找不到 $ODS"; exit 1; }
echo "下載 rime-essay 字頻表…"
fetch "$TMP/essay.txt" common/essay.txt "https://raw.githubusercontent.com/rime/rime-essay/master/essay.txt"
cd "$HERE/tools"
if [ -z "$ONLY_ZH" ]; then
echo "整理資料中…（大概 1 分鐘）"
/usr/bin/env python3 ods2csv.py "$ODS" "$TMP/sheets.json" > /dev/null
/usr/bin/env python3 build_moe.py "$TMP/sheets.json" own.json "$TMP/data2.json" > /dev/null
/usr/bin/env python3 to_app_data.py "$TMP/data2.json" "$TMP/essay.txt" "$HERE/FangfangCards/dict.json" > /dev/null
/usr/bin/env python3 build_cards.py "$HERE/FangfangCards/dict.json" "$TMP/essay.txt" "$HERE/FangfangCards/cards.json" > /dev/null
fi
# 華語: 中華文化總會《兩岸常用詞典》 (CC BY-NC-ND), as prepared by the g0v 萌典 project
echo "下載《兩岸常用詞典》（萌典整理的資料）…"
fetch "$TMP/dict-csld.json" zh/dict-csld.json "https://raw.githubusercontent.com/g0v/moedict-data-csld/master/dict-csld.json" big
echo "下載 CC-CEDICT（英文解釋）…"
fetch "$TMP/cedict_ts.u8" common/cedict_ts.u8 "https://raw.githubusercontent.com/cschiller/zhongwen/main/data/cedict_ts.u8" || rm -f "$TMP/cedict_ts.u8"
echo "下載 HSK 3.0 詞表…"
fetch "$TMP/hsk30.csv" zh/hsk30.csv "https://raw.githubusercontent.com/ivankra/hsk30/master/hsk30-expanded.csv" || rm -f "$TMP/hsk30.csv"
echo "下載 TOCFL 詞表…"
# (the list has moved before: try each place it has been)
# (a file there can be a link to another one, e.g. expanded/tocfl.csv → tocfl-202307.csv: GitHub then gives the
# name of the file it points to, which is followed)
for u in expanded/tocfl.csv tocfl.csv expanded/tbcl.csv tbcl.csv; do
  grab "$TMP/tocfl.csv" "https://raw.githubusercontent.com/ivankra/tocfl/master/$u" || { rm -f "$TMP/tocfl.csv"; continue; }
  if [ "$(wc -c < "$TMP/tocfl.csv")" -lt 300 ] && grep -qE '^[A-Za-z0-9_./-]+\.csv$' "$TMP/tocfl.csv"; then
    T="$(tr -d '\r\n' < "$TMP/tocfl.csv")"; D="$(dirname "$u")"; [ "$D" = "." ] && D="" || D="$D/"
    grab "$TMP/tocfl.csv" "https://raw.githubusercontent.com/ivankra/tocfl/master/$D$T" || { rm -f "$TMP/tocfl.csv"; continue; }
  fi
  break
done
[ -f "$TMP/tocfl.csv" ] || echo "  ⚠ 下載不到 TOCFL 詞表：華語的 TOCFL 只會有漢字卡，沒有詞的等級。"
echo "下載《重編國語辭典修訂本》（漢字卡的字義）和漢字表…"
fetch "$TMP/dict-revised.json.xz" zh/dict-revised.json.xz "https://raw.githubusercontent.com/g0v/moedict-data/master/dict-revised.json.xz" big || rm -f "$TMP/dict-revised.json.xz"
fetch "$TMP/hsk30-chars.csv" zh/hsk30-chars.csv "https://raw.githubusercontent.com/ivankra/hsk30/master/hsk30-chars.csv" || rm -f "$TMP/hsk30-chars.csv"
grab "$TMP/tbcl-chars.csv" "https://raw.githubusercontent.com/ivankra/tocfl/master/tbcl-chars.csv" || rm -f "$TMP/tbcl-chars.csv"
# what each character is made of (部首組合: finding a character by several radicals)
fetch "$TMP/ids.txt" zh/ids.txt "https://raw.githubusercontent.com/cjkvi/cjkvi-ids/master/ids.txt" || rm -f "$TMP/ids.txt"
echo "整理華語資料中…（大概一分鐘）"
/usr/bin/env python3 build_mandarin.py "$TMP/dict-csld.json" "$TMP/essay.txt" "$HERE/FangfangCards/zh.json" \
  "$([ -f "$TMP/cedict_ts.u8" ] && echo "$TMP/cedict_ts.u8" || echo -)" \
  "$([ -f "$TMP/hsk30.csv" ] && echo "$TMP/hsk30.csv" || echo -)" \
  "$([ -f "$TMP/tocfl.csv" ] && echo "$TMP/tocfl.csv" || echo -)" \
  "$([ -f "$TMP/dict-revised.json.xz" ] && echo "$TMP/dict-revised.json.xz" || echo -)" \
  "$([ -f "$TMP/hsk30-chars.csv" ] && echo "$TMP/hsk30-chars.csv" || echo -)" \
  "$([ -f "$TMP/tbcl-chars.csv" ] && echo "$TMP/tbcl-chars.csv" || echo -)" \
  "$([ -f "$TMP/ids.txt" ] && echo "$TMP/ids.txt" || echo -)" > /dev/null
build_ime
if [ -n "$ONLY_ZH" ]; then echo "✓ 完成：FangfangCards/zh.json、FangfangCards/inputcodes.json"; exit 0; fi
echo "✓ 完成：FangfangCards/dict.json、FangfangCards/cards.json、FangfangCards/zh.json"
