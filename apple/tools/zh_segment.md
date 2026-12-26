# 華語 split into words

The app (`apple/FangfangCards/ZhSegment.swift`), Android / Windows
(`android/.../engine/ZhSegment.kt`) and the Safari / Firefox add-on
(`apple/FangfangSafari/zhseg.js`) split 華語 the same way. All three were
checked against one reference on the same 14,929 test lines and gave the same
words on every one.

## How it splits

1. **The most likely words.** Each word has a cost, `ln(rank + 30) − 2`.
   `rank` is the word's place in the dictionary: the entries are sorted by how
   common they are (Rime's essay word list), with 0 the most common. A word in
   the rare part (past `nc`, the dictionary's count of common words) costs 1
   more. The split with the lowest total wins. 是正確的 → 是 正確 的 (是正 is a
   rare, old word), not 是正 確 的 as "longest word first" gave.
2. **Variant characters.** A word the dictionary doesn't have as written is
   looked up with variant characters swapped for its own spelling (台 → 臺,
   so 台灣, 台北 and 新台幣 are words). The 39 pairs were chosen from MOE's and
   CC-CEDICT's 異體字 notes. Each pair kept repairs real words in the Academia
   Sinica training text at least 5 times, and at least 3 times as often as it
   would create a wrong word. Found this way, a word costs 2 more.
3. **Numbers.** Two or more numeral characters together (一三一, 六十, 廿五),
   and fractions (三分之一), are one piece, so their characters don't join the
   next word (一三一 日圓, not 一 三 一日 圓). Shown with each character's own
   reading.
4. **Foreign names**, by pattern, not from a list of names. After splitting,
   a run of two or more leftover pieces is joined into one name when:
   - each piece is a single character or a rare word (rank 20,000 or more);
   - all its characters lean toward writing sounds;
   - their average "sound score" is at least 1.5.

   A character's score compares how often it appears in CC-CEDICT's
   transliterated names with how often it appears in ordinary text (the essay
   word list, with variant spellings counted together). A name counts as
   transliterated when its pinyin sounds like the foreign name: 歐巴馬 ōubāmǎ
   ≈ Obama, but not 七國集團 = G7. Real words are never broken up for a name:
   only pieces that were already loose are joined (到達莫斯科 → 到達 莫斯科).

## How it was measured

Two test sets, both never used for choosing the settings:

- **AS**: the Academia Sinica test text of the SIGHAN 2005 bakeoff (Taiwan,
  Traditional characters).
- **GSD**: the Universal Dependencies 華語 GSD treebank's test part
  (Traditional characters).

The settings were tuned on the AS training text and the GSD dev part. Only
the runs of 漢字 between punctuation are counted. "Cut across" means a piece
that splits a real word between itself and the next piece (是正|確). Names
whole is measured on GSD's own name tags (PROPN), counting only those the
dictionary doesn't have.

| | word F1 | runs exactly right | runs with no piece cutting across a word | names whole |
|---|---|---|---|---|
| AS, add-on before (longest first) | 78.4 | 47.8 | 93.0 | |
| AS, app before (fewest words) | 79.3 | 48.9 | 97.2 | |
| **AS, now** | **82.0** | **53.0** | **98.3** | |
| GSD, add-on before | 74.5 | 49.9 | 94.0 | 0 |
| GSD, app before | 75.5 | 50.6 | 96.8 | 0 |
| **GSD, now** | **79.1** | **55.0** | 96.8 | **36.0** |

On AS, runs with a piece cutting across a real word go down from 7.0% to
1.7% compared with the add-on (−76%), and from 2.8% to 1.7% compared with
the app (−39%).

Word F1 can't get near 100 with a learner's dictionary. The hand-split texts
have their own conventions: 一 個, 六十 歲, names and 土風舞班 kept whole.
Most of the remaining difference is those conventions, not wrong cuts.
