# Changes waiting for the other versions

Rounds that were done on one platform first. Each item: what changed, where it was done, and what the other
versions still need. When an item has been done everywhere, delete it here.

## Android and desktop: the iPhone / iPad rounds up to 2.21

Brought over in 2.8 (詞典) and 2.22 (練習, 歌詞, 筆記, 語法, the wording, 問號). Left out on purpose: Apple Music, 動態島 and
子母畫面, the lock screen's lyrics, 開發者模式, Apple 智慧, Safari's own parts. Different here: notes and 語法點 are exported as a
web page (saved as PDF from the browser's print). 問號 finds its buttons by the label shown (HelpButton.kt), so a button
whose name isn't in assets/help.json has no card; keep that file the same as apple/FangfangCards/help.json.

## Android and desktop: after 2.22

Everything up to 2.45 was brought over in 2.46 (語法課程, 終極測驗, 聽力測驗, 程度, 成就, 每天的影片, the charts, minutes and videos by
language, grammar marked in the dictionary, the readings, the page tabs, the icon). Different here: 聽力測驗 uses one Chinese
voice on Android (the man's lower), the computer's own men's and women's voices on Windows and the Mac; the grammar marked
in a sentence is underlined in the word's own colour with a faint ground (Compose can't colour an underline by itself);
彩色 ink was already drawn by the app itself, so fast writing needed nothing.

- Minutes of songs and videos (成就's 耳蟲, 點歌王) are counted by the iPhone / iPad's own player only; here they come with
  備份與同步 and from the add-on.

## Round of 2026-11-27 (iPhone / iPad first, then Android and desktop)

Done on iOS, Android and desktop this round; what's left is the **Firefox add-on**. (Items done everywhere were
taken out. Also done everywhere: 一起玩 and 詞龍 over the internet, across iOS, Android and desktop, through the relay
in relay/, which has to be deployed once on your own Cloudflare account; see relay/README.md.)
Android and desktop are one code base (android/app/src/main, Kotlin / Compose; windows/ builds the same code as a
computer program), so each item is ported to both at once.


| Item | iOS | Android | Desktop | Add-on |
|---|---|---|---|---|
| 華語 pinyin search: lü / ǜ read as v (lv finds 綠; lu still finds lü words after the lu ones) | done | done | done | todo |
| 方音 light tone keeps the syllable's own tone mark (˙ㄐㄧㆵ̇˙ㄍㄨㄚˋ) | done | done | done | todo |
| 客語 方音符號: ii ㄭ, m ㆬ, ng ㆭ, 入聲 ㆴㆵㆻ (陰入) / ㆴ̇ㆵ̇ㆻ̇ (陽入) | done (at display; the install table hz still has the old ones) | done | done | todo |
| 常用度: a hollow ring filled by %, the colour from full to empty pink, red, orange, yellow, green, teal, blue, purple (shades between); the 常用度 icons (依常用度列出, 學習紀錄, the steps) are the ring too | done | done | done | todo |
| 常用度 steps (依常用度列出, 新詞 topics) by how full the ring is: 80/60/40/20 % = places 136 / 1050 / 5024 / 18779 (was 1000/3000/8000/20000) | done | done | done | todo |
| 華語 readings: HSK words not in the 兩岸 dictionary get Taiwan readings per character (not where the reading really differs, 比比皆是) | done (Zh.swift fillTaiwan) | done | done | todo (build_safari) |
| Own words (自訂) in 華語, 粵語, 客語, 日語, 瑞典語 (word, reading, meaning, example), CSV export; keys "word\t<reading>#自" in Progress.own | done (no CSV import for these yet) | done | done | todo |
| 方音 option: light tone keeps its own tone mark or only ˙ (設定 → 語言與讀音 → 台語) | done | done | done | todo |
| Add-on (Safari copy): subtitles 轉成簡體; 拼音／注音 button in the subtitle bar; the gear opens a big 字幕設定 page | done (apple/FangfangSafari) | — | — | todo (Firefox build: bump the version and rebuild) |
| 英語 (a 7th language): ECDICT → en.json (Install/english.js, tools/build_english.py the same on the Mac): English, Chinese (正體, CC-CEDICT pairs) and Swedish (Folkets lexikon reversed) meanings, chosen in 設定; British (ECDICT) and American (CMUdict) IPA; forms; Folkets' example sentences; word lists 常用度 (groups of 500), Collins, 考試 (中考 … GRE), Oxford 3000; key "word\t英", orange | done | — (desktop only, like 瑞典語) | done | done (eng: its own shards d-eng-*; build_firefox.sh copies english.js) |
| 英語 and 瑞典語: the Swedish meanings as their own numbered column beside English and Chinese; 一起玩 is 八選一 among words spelt alike, or spelling it (clues: meaning, IPA, letters) | done | — / done (瑞典語) | done | — |
| 我的進度: 選擇 several levels and mark all their words 熟悉 at once (asked on the page) | done | done | done | — |
| Add-on: English words no longer looked up through the Chinese languages (英文查中文 taken out, no d-en-* files); English subtitles' Chinese from the 英語 dictionary | — | — | — | done in apple/FangfangSafari |
| Gemini: a suggested word the dictionary doesn't have can be saved as your own word (＋), its meaning what was searched | done | done | done | — |
| Add-on 2.11: 字隨時間放大 swells whole Chinese words | done | — | — | done (Firefox build: rebuild) |
| App icon: clean black with the app's own glow (2.44) | done | done | done | icon-*.png: todo |

## Asked for, not done yet (any platform)

Kept here so nothing is lost. Roughly from smallest to biggest.

- Own words in 華語 … 瑞典語: CSV import (only export so far).

## Android and desktop: from iOS 2.48 to 2.63

Brought over in 2.64: long searches, English and 簡體 (en_zh.txt, zh_en.txt, zh_sv.txt, ui_hans.txt are the same files: assets
install/, copy them when they change), 熟悉, 華語 meanings in two languages with the sample card, 寫字題 beside its sentences, 合音 in
tone colours, 各地讀音 in English, grammar rounds kept when left. Different here: in the lists a word is marked 熟悉 from its
entry (a row has one action each way). help.json is the iPhone's; ui_en.json has all the iPhone's keys and the ones only
used here.

## Windows' own look (2.65)

Desk.kt: on Windows only (Desk.on), sizes at 84 % (介面大小, Ctrl + / −), pages and lists at most 900 wide in the middle, plain solid
buttons and cards instead of glass, tabs in one low row. The Mac, tablets and phones are as before. There, a
`.fillMaxSize().widthIn(max = …)` still does nothing on a wide screen (`.within(…)` is what works): not changed without asking.

## From iOS 2.66 (todo on Android and desktop)

- 遊戲 → 量詞練習 (華語): MeasureQuiz.swift, measure_zh.txt (own sentences) and measure_dict.txt (which of the dictionary's sentences; no text of theirs); both can be shared as they are, help.json's 量詞練習.
- 查詞's boxes, 台語: the word and its reading on the first line when they fit, 方音 always on the second (EntryBoxLayout.lines).

## From iOS 2.79 (todo on Android and desktop)

- 華語 and 瑞典語 fill each other: zh_sv_more.txt (巴結: fjäska) and sv_zh_more.txt (fjäska: 奉承), made by tools/build_fill.py (run it again when zh_sv.txt or sv_zh.txt changes); under the numbered meanings in entries (MeaningsOverview svAlso, zhAlso), searched both ways, and counted as the same meaning in Swedish practice. Not in the add-on.

## From iOS 2.77 (todo on Android and desktop)

- 瑞典語: Chinese meanings written for the app (sv_zh.txt, licenses/sv-zh-data.txt), used instead of Wiktionary's and the ones guessed from the English: SvChinese.swift (fill, after the dictionary is read; plain in the Chinese search and in SvDrill.alikeInMeaning). 2.78: every word of the dictionary has its Chinese (50,898 in the file and the 1,701 in swedish.js).

## From iOS 2.76 (todo on Android and desktop, with 2.70's Swedish search)

- 查詞, 華語: forms of Swedish adjectives found as the adjective (noggrant as noggrann): sv_adj.txt (tools/build_sv_adj.py), Look.hits' `lead` and its new endings, Found.swedishWord (the meanings with that word first).

## From iOS 2.74 (todo on Android and desktop)

- 自訂 (not 台語's): the language the meaning is written in (中文 / 瑞典文 / 英文) chosen when a word is added, kept as ownInfo's third text ("zh", "sv", "en"; older words: guessed by OwnMeaning.look, Android leaves it as it is when syncing); entries and cards show the meaning under that language. An added word's meaning, language and sentence can be edited (swipe → 編輯).

## From iOS 2.73 (todo on Android and desktop)

- 日語 (JaExtra.swift; data: ja_pitch.txt, ja_kana.txt, ja_meanings.txt from tools/build_ja_extra.py and ja_kana.js): the reading under the word, over the kanji (in entries, on cards, over the sentences' words) or hidden until tapped; the pitch in the reading's shades (bright high, dark low); words usually written in kana in kana; 活用 open, folded or hidden; meanings in 中文 / 瑞典文 / 英文 (two of them, their order), searched too (吃, äta).
- 設定 → 語言與讀音 → 日語: the sample card (可愛い) and those settings.

## From iOS 2.72 (todo on Android and desktop)

- 瑞典語: IPA after the morphemes on cards, in lists and entries (SvIpa.swift, sv_ipa.txt from tools/build_sv_ipa.py; licenses/sv-ipa-data.txt), 設定 → 語言與讀音 → 瑞典語 → IPA (on at first).
- 設定 → 語言與讀音: 客語's sample card (食飯), its 腔 chosen on the card (HakMeaningSample).

## From iOS 2.70 (todo on Android and desktop)

- 查詞, 華語: Swedish is searched too (allvarlig, allvarligt → 嚴重), from zh_sv.txt: ZhSwedish.Look (ZhSwedish.swift), Found.swedish and swedishPlace (Zh.swift), the 瑞典文「…」 section (ZhViews.swift).
- 設定 → 語言與讀音: sample cards for 台語 (糜, its 腔口 chosen on the card), 瑞典語 and 英語 as 華語's (ZhMeaningSample.swift); their first language is the one in lists and practice (MeaningOrder, SvMorphology.swift: svEnglishFirst, enFirstMeaning); 字形 moved into 華語 and 粵語.
