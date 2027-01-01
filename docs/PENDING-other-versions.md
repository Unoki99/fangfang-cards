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

## From iOS 2.48 (notes PDF of 2027-01-01)
- 詞典, every language: a longer search lists all its words (was 12) and reads past punctuation; a ? at the end of a sentence isn't a pattern; 瑞典語, 英語 and 日語 sentences are split too; a word it doesn't have says 查無此詞 (MultiSearch.swift, Zh.swift search0/searchSv/searchJa)
- Practice: the same sentence with other punctuation shows once (StudyView.sentenceKey)
- 語法課程: a round left half way goes on where it was, and a point counts when its last question is answered (CourseSession.swift keep/restore)

## From iOS 2.49
- New mark 熟悉 (status 3 in progress.status; WordMark in Models.swift): known passively. Counts as known, is in 不熟 and its practice (asked the other way round: word from meaning, sentence, writing), 認識 after enough right answers. Swiped down / a button between ↺ and ✓ / ↓; in an entry between 不熟 and 認識 (key F / ㄑ); Safari op "f", the words sent to the add-on have it as "m" (and in "k"). Android and desktop keep a synced 3 as it is, but show it in no list and don't count it yet.
- The old 熟悉 is called 認識 everywhere (help.json and ui_en.json have their keys renamed on iOS only: not identical to Android's until this is ported)
- Colours: marks (buttons, stamps, labels) 認識 green, 熟悉 yellow, 不熟 red; the progress bars, grids and lists stay blue and orange, 熟悉 yellow (T.progressInk); bars with 熟悉 between the two (SplitPotionBar familiar:), MarkLegend under them
- 華語 meanings in two of 中文, Swedish and English (ZhMeaning.pair, ZhSwedish.swift, zh_sv.txt), AI for the words without Swedish

## From iOS 2.51
- 練習範圍 → 熟悉的詞 (Store.familiarScope, as practiceGroup): only the words with status 3, without the 認識 words due for review. A practice left half way is kept with its range (practiceSaveScope)

## From iOS 2.52
- zh_en.txt (ZhEnglishMore.swift): English for 華語 words that had none: CC-CEDICT's through another spelling, a pointer or a reading with ü (the converter, Install/mandarin.js, loses those), and about 2,000 written for the app. zh_sv.txt has the Swedish of those found
- 介面語言 has 简体中文 (uiLanguage 2; UILang.zh, ui_hans.txt): the app's own text made 簡體 character by character

## From iOS 2.53
- The cards (home card, 新詞 cards, character cards) show 華語 meanings in the two languages of 解釋, as the entries do (Store.zhColumns, ZhCardMeanings)

## From iOS 2.54
- 設定 → 華語: a sample card (ZhMeaningSample.swift) with the two meaning languages chosen on it, in place of 解釋 and 優先顯示. The first language is on the left on the cards and in the entries (MeaningsOverview zhLast), and the 新詞 cards always show both

## From iOS 2.55
- 寫字題 on a wide screen: once answered, the squares go to the left, one under the other, and the sentences are on their right (WordWriteArea beside:); the buttons at the bottom
- A card's sound more than once: each time half a second after the one before is really done. A stopped voice's late "finished" no longer counts for the next one (ZhSpeech.ended)

## From iOS 2.56
- 搜尋結果排序: only the choices that mean something for the language open now (HSK／TOCFL 華語, 腔口 台語): SearchOrder.usable
- An entry's two pages: the pages are slid by a pan of their own, no scroll view (SwipePages, PageSwipe; 2.62)

## From iOS 2.57
- 台語 searched in English: the usual word first (TwEnglish.ranked: closeness, how common, used in the dictionary's sentences, the shared 華語 meaning; 文 and characters without a meaning of their own later)
- 合音 in tone colours: each 漢字 in the full form's tone, the syllable going from one colour to the other (Dict.contraction)
- 各地讀音 in English: 泉, 混, 漳 as capsules, the places' names translated, never on two lines; 調號標變調 off unless turned on

## From iOS 2.59
- 台語 and 華語 searched in English: EnglishRank.swift and en_zh.txt (English → 華語 → the words with that meaning, with how common they are); apple/tools/english_rank has the words to check with

## From iOS 2.63
- The same search: a word found only through a 華語 word of one character isn't shown when its own English says something else; the search inside a longer meaning comes after the words that mean it; about 930 more English words written by hand in en_zh.txt

## From iOS 2.60
- An entry's lit box: its glow isn't cut off at the page's edge (SwipePages: more room inside, taken back outside)
