# Changes waiting for the other versions

Rounds that were done on one platform first. Each item: what changed, where it was done, and what the other
versions still need. When an item has been done everywhere, delete it here.

## Android and desktop: the iPhone / iPad rounds up to 2.21

Brought over in 2.8 (詞典) and 2.22 (練習, 歌詞, 筆記, 語法, the wording, 問號). Left out on purpose: Apple Music, 動態島 and
子母畫面, the lock screen's lyrics, 開發者模式, Apple 智慧, Safari's own parts. Different here: notes and 語法點 are exported as a
web page (saved as PDF from the browser's print). 問號 finds its buttons by the label shown (HelpButton.kt), so a button
whose name isn't in assets/help.json has no card; keep that file the same as apple/FangfangCards/help.json.

## Android and desktop: after 2.22

- 2.23 (iOS): the entry's page tabs (解釋 / 各地讀音, 組成・相關詞) are plain glass, the one shown with its words lit in the borders'
  colour (T.edgeLight), the others white.

- 2.25 (iOS): 成就 (Achievements.swift) in 我的進度; the 30-day charts have a scale and tell a day's numbers when tapped
  (EqualBars); 每天的影片's words come along in 備份與同步 ("videoWords": {lists, cleared} in the backup file; the apps
  that don't know it leave it alone) and every video has its 生詞 button.
- 2.27 (iOS): minutes by language ("heard" and "heardSongs" in the backup file; the add-on's "wl" in its link) for 成就's 影音.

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
| 語法課程 (華語, 2.30): the app's own course (grammar_course.json: 254 points, A1–C2, explanations in 中文 and English, own sentences and exercises), dictionary sentences found at run time; Progress.course ("華語\|id" → [level, due, last, right, wrong]); in 不熟 (tile, section) and 熟悉 (語法) | done (GrammarCourse / CourseSession / CourseViews.swift) | todo | todo | — |
| 程度 (華語, 2.30): the A1–C2 estimate in 我的進度, its history in Progress.levels | done (Proficiency.swift) | todo | todo | — |
| 語法課程 for 日語 (grammar_ja.json, 170 points) and 瑞典語 (grammar_sv.json, 154); with the AI on, a test's sentence of your own; 終極測驗 (華語, ultimate_zh.json); grammar you don't know marked in the dictionary (CourseMarks) (2.33) | done | todo | todo | — |
| 語法課程, every point of the three courses: an English title ("te") and an explanation in labelled parts ("d": [w what / h how / n when / r where / y why / c contrast / e watch out, 中文 rows, English rows], a row = [head, body, [examples]], the language's own words in ⟦ ⟧; "wt": what to write in a test, [中文, English]; a card a part, a line between rows, examples under their rule behind a thin bar) (2.36) | done (CourseExplanation) | todo | todo | — |
| English interface: the week chart's days (Sun, Mon …; 日 was "Wubi"), 日 as a label is "JA", 學習中 is "Started" beside 不熟 "Learning" (2.38) | done | todo (PracticeHome.kt weekday, assets/ui_en.json) | todo | — |
| 語法課程 tests: "pz" (a sentence to put together: [pieces, English, other right orders]) in place of a sentence of your own when the AI fails, for the rest of the test and ten minutes; own sentences checked by the chosen model and, after 4 s, Flash-Lite too (2.39) | done | todo | todo | — |
| 華語 grammar marks only where the characters are read as the structure (CourseReading: 將 ㄐㄧㄤ, 得 ˙ㄉㄜ …), also for the word's own entry and the exercises' sentences; sentences read 慢慢地 ˙ㄉㄜ, 更 ㄍㄥˋ, 都會 ㄉㄡ ㄏㄨㄟˋ (ZhDict.reread); practice options in the boxes' own colours, sentence pieces not glass; box edges drawn inside (2.40) | done | todo (readings, options) | todo | — |
| 彩色 handwriting keeps up with fast writing; multi-line boxes that keep the keyboard's unfinished characters on Enter (ComposeField); grammar answers in one animation (2.41–2.42) | done | check (own ink) | check | — |
| 語法課程 (華語): 意思怎麼來的 in every point, four more sentences each; 聽力測驗 (listen_zh.json) and its part in 程度 (2.45) | done | todo (with the course) | todo | — |
| Add-on 2.11: 字隨時間放大 swells whole Chinese words | done | — | — | done (Firefox build: rebuild) |
| App icon: clean black with the app's own glow (2.44) | done | todo | todo | icon-*.png: todo |
| An entry's 加入不熟 button says just 不熟; its lit boxes don't light while scrolling, no shadow of their content; pages turn with a trackpad (2.43) | done | label: todo | todo | — |
| Add-on 2.9–2.10: asks a video's language before it starts ("ffVidLang"), the time from the video's own clock, each day's whole sent as "wt"; the app's 聽的時間 and 影片理解度 by language | done (addWatched) | todo ("wt") | todo ("wt") | todo (Firefox build: rebuild) |

## Asked for, not done yet (any platform)

Kept here so nothing is lost. Roughly from smallest to biggest.

- Own words in 華語 … 瑞典語: CSV import (only export so far).
