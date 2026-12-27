import Foundation

// MARK: - 日語 助詞: what each does, examples (written for this app), and where they sit in a sentence (the map)
//
// In the examples, [ ] marks a particle and { } a grammatical suffix, so they get their colours.

struct JaParticle: Identifiable {
    var id: String { p + "|" + group }
    let p: String
    let group: String
    let zh: String
    let en: String
    let ex: [JaExample]
}

struct JaExample {
    /// marked Japanese
    let ja: String
    let en: String
    /// 助詞練習's other choices: ones that can't stand there (not が for は, or へ for に, which often can)
    let wrong: [String]
}

enum JaParticles {
    /// the groups of the map, in sentence order
    static let groups: [(String, String)] = [
        ("主題・主語", "who / what the sentence is about"),
        ("時間・地點", "when / where / from / to"),
        ("對象", "the object, the person"),
        ("方法・一起", "how, with what, with whom"),
        ("連接・修飾", "joining nouns"),
        ("限定・強調", "only, also, even"),
        ("句末語氣", "at the end: question, feeling"),
    ]

    static let all: [JaParticle] = [
        JaParticle(p: "は", group: "主題・主語", zh: "主題：「說到…」。整句話在說它。唸 wa。", en: "topic marker: \"as for…\" (read wa)",
                   ex: [
                       JaExample(ja: "私[は]学生{です}。", en: "I am a student.", wrong: ["を", "に", "へ"]),
                       JaExample(ja: "今日[は]暑い{です}[ね]。", en: "It's hot today, isn't it?", wrong: ["を", "へ", "と"]),
                       JaExample(ja: "魚[は]食べ{ます}[が]、肉[は]食べ{ません}。", en: "I eat fish, but I don't eat meat.", wrong: ["に", "へ", "の"])]),
        JaParticle(p: "が", group: "主題・主語", zh: "主語：誰／什麼做了這件事，或新的訊息、喜歡／會的對象。", en: "subject marker; new information; the object of 好き・できる",
                   ex: [
                       JaExample(ja: "猫[が]寝{て}{いる}。", en: "A cat is sleeping.", wrong: ["を", "へ", "の"]),
                       JaExample(ja: "私[は]寿司[が]好き{です}。", en: "I like sushi.", wrong: ["に", "へ", "で"]),
                       JaExample(ja: "駅[の]前[に]銀行[が]ある。", en: "There is a bank in front of the station.", wrong: ["を", "へ", "で"]),
                       JaExample(ja: "誰[が]来{ました}[か]。", en: "Who came?", wrong: ["は", "を", "へ"])]),
        JaParticle(p: "も", group: "限定・強調", zh: "「也、都」。代替は、が、を。", en: "\"also, too\" (takes the place of は・が・を)",
                   ex: [
                       JaExample(ja: "私[も]行き{ます}。", en: "I'm going too.", wrong: ["を", "に", "の"]),
                       JaExample(ja: "肉[も]魚[も]食べ{ます}。", en: "I eat both meat and fish.", wrong: ["に", "へ", "で"]),
                       JaExample(ja: "朝[から]何[も]食べ{て}{い}{ない}。", en: "I haven't eaten anything since this morning.", wrong: ["が", "に", "へ"])]),
        JaParticle(p: "を", group: "對象", zh: "受詞：動作的對象；也表示經過的地方。唸 o。", en: "direct object; the place passed through (read o)",
                   ex: [
                       JaExample(ja: "水[を]飲み{ます}。", en: "I drink water.", wrong: ["に", "へ", "が"]),
                       JaExample(ja: "公園[を]散歩する。", en: "I take a walk through the park.", wrong: ["が", "へ", "と"]),
                       JaExample(ja: "七時[に]家[を]出{ます}。", en: "I leave home at seven.", wrong: ["で", "へ", "と"])]),
        JaParticle(p: "に", group: "時間・地點", zh: "時間點、存在的地方、去的目的地、給的對象；「去…（做）」的目的；變成什麼。", en: "point in time, where something is, destination, to whom; going to do something; what something becomes",
                   ex: [
                       JaExample(ja: "七時[に]起き{ます}。", en: "I get up at seven.", wrong: ["を", "へ", "が"]),
                       JaExample(ja: "机[の]上[に]本[が]ある。", en: "There is a book on the desk.", wrong: ["を", "へ", "で"]),
                       JaExample(ja: "友達[に]本[を]あげ{た}。", en: "I gave my friend a book.", wrong: ["を", "で", "まで"]),
                       JaExample(ja: "日本[に]行き{ます}。", en: "I'm going to Japan.", wrong: ["を", "が", "や"]),
                       JaExample(ja: "映画[を]見[に]行く。", en: "I go to see a film.", wrong: ["を", "で", "へ"]),
                       JaExample(ja: "医者[に]なり{たい}。", en: "I want to become a doctor.", wrong: ["を", "で", "へ"])]),
        JaParticle(p: "で", group: "時間・地點", zh: "動作發生的地方；也表示工具、方法、原因。", en: "where an action happens; by means of; because of",
                   ex: [
                       JaExample(ja: "図書館[で]勉強する。", en: "I study at the library.", wrong: ["に", "を", "へ"]),
                       JaExample(ja: "バス[で]行き{ます}。", en: "I go by bus.", wrong: ["を", "へ", "の"]),
                       JaExample(ja: "風邪[で]学校[を]休ん{だ}。", en: "I was off school because of a cold.", wrong: ["へ", "を", "まで"]),
                       JaExample(ja: "日本語[で]話し{て}{ください}。", en: "Please speak in Japanese.", wrong: ["が", "に", "へ"])]),
        JaParticle(p: "へ", group: "時間・地點", zh: "方向「往…」。唸 e。", en: "direction: \"towards\" (read e)",
                   ex: [
                       JaExample(ja: "日本[へ]行き{たい}。", en: "I want to go to Japan.", wrong: ["を", "で", "が"]),
                       JaExample(ja: "駅[へ]向かう。", en: "I head for the station.", wrong: ["で", "と", "を"])]),
        JaParticle(p: "から", group: "時間・地點", zh: "起點「從…」；接在句子後面是「因為…」。", en: "\"from\"; after a clause: \"because\"",
                   ex: [
                       JaExample(ja: "九時[から]働き{ます}。", en: "I work from nine.", wrong: ["を", "と", "の"]),
                       JaExample(ja: "東京[から]来{ました}。", en: "I came from Tokyo.", wrong: ["を", "と", "しか"]),
                       JaExample(ja: "雨{だ}[から]、行か{ない}。", en: "It's raining, so I won't go.", wrong: ["を", "へ", "まで"])]),
        JaParticle(p: "まで", group: "時間・地點", zh: "終點「到…」。", en: "\"until, as far as\"",
                   ex: [
                       JaExample(ja: "駅[まで]歩き{ます}。", en: "I walk as far as the station.", wrong: ["が", "や", "と"]),
                       JaExample(ja: "五時[まで]待っ{た}。", en: "I waited until five.", wrong: ["を", "が", "へ"]),
                       JaExample(ja: "月曜日[から]金曜日[まで]働き{ます}。", en: "I work from Monday to Friday.", wrong: ["を", "と", "が"])]),
        JaParticle(p: "と", group: "方法・一起", zh: "「和…（一起）」；完整列舉「A 和 B」；引用（說、想的內容）；接在動詞後面是「一…就…」。", en: "\"with (someone)\"; \"A and B\" (all of them); what is said or thought; after a verb: \"when, whenever\"",
                   ex: [
                       JaExample(ja: "母[と]話し{た}。", en: "I talked with my mother.", wrong: ["を", "で", "や"]),
                       JaExample(ja: "ペン[と]紙[が]要る。", en: "I need a pen and paper.", wrong: ["を", "に", "へ"]),
                       JaExample(ja: "明日[は]雨{だ}[と]思う。", en: "I think it will rain tomorrow.", wrong: ["を", "に", "が"]),
                       JaExample(ja: "春[に]なる[と]、桜[が]咲く。", en: "When spring comes, the cherry trees bloom.", wrong: ["を", "に", "へ"])]),
        JaParticle(p: "や", group: "連接・修飾", zh: "不完整列舉「A 啦 B 啦（等等）」。", en: "\"A, B and so on\" (some of them)",
                   ex: [
                       JaExample(ja: "りんご[や]バナナ[を]買っ{た}。", en: "I bought apples, bananas and such.", wrong: ["を", "へ", "が"]),
                       JaExample(ja: "机[の]上[に]本[や]ペン[が]ある。", en: "There are books, pens and other things on the desk.", wrong: ["を", "に", "へ"])]),
        JaParticle(p: "の", group: "連接・修飾", zh: "「的」：連接兩個名詞；代替名詞（我的）；把動詞變成名詞。", en: "\"'s, of\": joins two nouns; \"mine, the one\"; makes a verb a noun",
                   ex: [
                       JaExample(ja: "私[の]本", en: "my book", wrong: ["を", "に", "で"]),
                       JaExample(ja: "日本語[の]先生", en: "a teacher of Japanese", wrong: ["を", "に", "が"]),
                       JaExample(ja: "これ[は]私[の]{です}。", en: "This is mine.", wrong: ["を", "に", "へ"]),
                       JaExample(ja: "泳ぐ[の][が]好き{です}。", en: "I like swimming.", wrong: ["を", "に", "で"])]),
        JaParticle(p: "だけ", group: "限定・強調", zh: "「只有、只」（中性）。", en: "\"only, just\" (neutral)",
                   ex: [
                       JaExample(ja: "水[だけ]飲ん{だ}。", en: "I drank only water.", wrong: ["に", "へ", "しか"]),
                       JaExample(ja: "一人[だけ]来{た}。", en: "Only one person came.", wrong: ["を", "の", "しか"])]),
        JaParticle(p: "しか", group: "限定・強調", zh: "「只…（不夠）」，後面一定是否定。", en: "\"nothing but\" (always with a negative verb)",
                   ex: [
                       JaExample(ja: "百円[しか]ない。", en: "I only have a hundred yen.", wrong: ["を", "に", "で"]),
                       JaExample(ja: "水[しか]飲ま{ない}。", en: "I drink nothing but water.", wrong: ["に", "へ", "と"])]),
        JaParticle(p: "か", group: "句末語氣", zh: "疑問「…嗎？」；在名詞中間是「或」。", en: "question marker; between nouns: \"or\"",
                   ex: [
                       JaExample(ja: "これ[は]何{です}[か]。", en: "What is this?", wrong: ["よ", "を", "に"]),
                       JaExample(ja: "お茶[か]コーヒー[を]飲み{ます}。", en: "I drink tea or coffee.", wrong: ["を", "に", "へ"])]),
        JaParticle(p: "ね", group: "句末語氣", zh: "「…吧、…呢」：希望對方同意。", en: "\"…isn't it?\": looking for agreement",
                   ex: [
                       JaExample(ja: "いい天気{です}[ね]。", en: "Nice weather, isn't it?", wrong: ["を", "に", "へ"]),
                       JaExample(ja: "この花、きれい{です}[ね]。", en: "This flower is pretty, isn't it?", wrong: ["を", "に", "の"])]),
        JaParticle(p: "よ", group: "句末語氣", zh: "「…喔、…啦」：告訴對方他不知道的事。", en: "\"you know\": telling something new",
                   ex: [
                       JaExample(ja: "この店[は]安い{です}[よ]。", en: "This shop is cheap, you know.", wrong: ["を", "に", "へ"]),
                       JaExample(ja: "もう九時{だ}[よ]。", en: "It's nine o'clock already!", wrong: ["を", "に", "へ"])]),
    ]

    /// the sentence the map draws: each particle in its place
    static let mapSentence = "私[は]昨日友達[と]駅[から]学校[まで]バス[で]行っ{た}。"
    static let mapEnglish = "Yesterday I went from the station to school by bus with a friend."
}
