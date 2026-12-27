package com.unoki99.fangfang.engine

/** 結合鑲嵌: two words woven into one (生活 + 龍虎 → 生龍活虎), one word with a character after each of its syllables
 *  (憑藉 + 心 + 筆 → 憑心藉筆), or each character said twice (迂迂曲曲 → 迂曲) */
object Interleave {
    /** kind 1: ABAB, two words woven together; 2: ABAC; 3: AABB (its word, or its two characters when they aren't one);
     *  4: ABB, a character and a doubled one after it (毛茸茸: 毛, 茸茸) */
    data class Split(val kind: Int, val parts: List<String>) {
        /** which part each of the characters belongs to */
        val owners: List<Int>
            get() = when (kind) {
                1 -> listOf(0, 1, 0, 1)
                2 -> listOf(0, 1, 0, 2)
                4 -> listOf(0, 1, 1)
                else -> if (parts.size == 1) listOf(0, 0, 0, 0) else listOf(0, 0, 1, 1)
            }
    }

    /** a four-character expression taken apart: AABB; or its 1st and 3rd characters a word, and its 2nd and 4th one
     *  too (ABAB) or each a word of its own (ABAC). Not when it's simply two words one after the other (中國人民 is
     *  中國 + 人民, not 中人 + 國民), nor a character said twice apart (人山人海, 不知不覺: another kind of expression) */
    fun split(q: String, isWord: (String) -> Boolean): Split? {
        val cs = q.cps()
        if (cs.size != 4 || !cs.all { Zhuyin.isHan(it.firstCp()) }) return null
        if (cs[0] == cs[1] && cs[2] == cs[3] && cs[0] != cs[2]) {
            val base = cs[0] + cs[2]
            return Split(3, if (isWord(base)) listOf(base) else listOf(cs[0], cs[2]))
        }
        if (cs[0] == cs[2] || cs[1] == cs[3]) return null
        val a = cs[0] + cs[2]
        if (!isWord(a)) return null
        if (isWord(cs[0] + cs[1]) && isWord(cs[2] + cs[3])) return null
        val b = cs[1] + cs[3]
        if (isWord(b)) return Split(1, listOf(a, b))
        if (!isWord(cs[1]) || !isWord(cs[3])) return null
        return Split(2, listOf(a, cs[1], cs[3]))
    }

    /** an expression of a list: 華語 its entry's index, 台語 its key */
    class ZhItem(val i: Int, val s: Split)
    class TwItem(val k: String, val s: Split)

    // the dictionaries' ABAB, AABB and ABB expressions (not ABAC: any four-character word whose 1st and 3rd characters
    // make a word fits it, 也就是說; it's only for taking apart one the dictionary doesn't have), worked out once
    private var zhKept: Pair<Int, List<ZhItem>>? = null
    private var twKept: Pair<Int, List<TwItem>>? = null

    @Synchronized fun zhList(d: ZhDict): List<ZhItem> {
        zhKept?.let { if (it.first == System.identityHashCode(d)) return it.second }
        val out = ArrayList<ZhItem>(); val seen = HashSet<String>()
        for ((i, e) in d.entries.withIndex()) {
            val n = e.h.codePointCount(0, e.h.length)
            if ((n != 4 && n != 3) || e.h in seen) continue
            if (n == 3) {
                if (AbbWords.fits(e.h) && AbbWords.isAdjective(e.h, e.pos, e.senses.map { it.text }, e.en)) {
                    seen.add(e.h); out.add(ZhItem(i, AbbWords.split(e.h)))
                }
                continue
            }
            val s = split(e.h) { d.byHan.containsKey(it) } ?: continue
            if (s.kind == 2) continue
            seen.add(e.h); out.add(ZhItem(i, s))
        }
        zhKept = Pair(System.identityHashCode(d), out)
        return out
    }

    @Synchronized fun twList(d: Dict): List<TwItem> {
        twKept?.let { if (it.first == System.identityHashCode(d)) return it.second }
        val out = ArrayList<TwItem>(); val seen = HashSet<String>()
        for (w in d.raw.words) {
            if (w.size != 2 || w[0] in seen) continue
            val n = w[0].codePointCount(0, w[0].length)
            if (n == 3) {
                // (the few without a word class are other ways to say one that has it: 紅朱朱, 金爍爍)
                val k = w[0] + "\t" + w[1]; val pos = d.raw.pos[k].orEmpty()
                if (AbbWords.fits(w[0]) && AbbWords.isAdjective(w[0], if (pos.isEmpty()) emptyList() else listOf(pos), listOf("形容"), null)) {
                    seen.add(w[0]); out.add(TwItem(k, AbbWords.split(w[0])))
                }
                continue
            }
            if (n != 4) continue
            val s = split(w[0]) { d.hanMap.containsKey(it) } ?: continue
            if (s.kind == 2) continue
            seen.add(w[0]); out.add(TwItem(w[0] + "\t" + w[1], s))
        }
        twKept = Pair(System.identityHashCode(d), out)
        return out
    }
}

/** 疊字 ABB: which of a dictionary's ABB words are adjectives (毛茸茸, 冷冰冰; not 老太太, 打哈哈). The word class says so where
 *  the dictionary has one (台語 nearly always, 客語 often); 華語 has it only for the words on the HSK / TOCFL lists and 粵語
 *  never, so there it goes by how the meaning is written (形容…, …的樣子), and a few words are chosen by hand. The same
 *  rules in the iPhone's Interleave.swift. */
object AbbWords {
    fun fits(h: String): Boolean {
        val c = h.cps()
        return c.size == 3 && c[1] == c[2] && c[0] != c[1] && c.all { Zhuyin.isHan(it.firstCp()) }
    }
    fun split(h: String): Interleave.Split { val c = h.cps(); return Interleave.Split(4, listOf(c[0], c[1] + c[2])) }

    /** pos: its word classes; senses: its meanings; en: its English */
    fun isAdjective(h: String, pos: List<String>, senses: List<String>, en: String?): Boolean {
        if (h.startsWith("一") || h in never) return false
        if (pos.isNotEmpty()) return pos.any { "形容詞" in it || "擬態詞" in it }
        if (h in always) return true
        // (（英）…: an English meaning standing in for a missing one)
        val zh = senses.filter { t -> !t.startsWith("（英）") && t.cps().any { Zhuyin.isHan(it.firstCp()) } }
        if (zh.isNotEmpty()) return zh.any { t ->
            !sound.containsMatchIn(t) && (describes.containsMatchIn(t) || degree.containsMatchIn(t.takeWhile { it != '。' && it != '；' }))
        }
        val e = en ?: senses.firstOrNull() ?: ""
        return e.isNotEmpty() && !notDescribing.containsMatchIn(e)
    }
    private val describes = Regex("形容|的樣子|的模樣|貌[。；，]|的感覺|的狀態")
    private val degree = Regex("很|非常|極[^限]|十分|的$")
    private val sound = Regex("擬聲|模擬|的聲音|聲響|之聲|吆喝聲")
    /** an English meaning that's a thing, a person, something done or a sound */
    private val notDescribing = Regex("""^\W*(to |n[.:;)]|noun|v[.:;)]|verb|a little|an? (thick stack|group|blindfold)|sometimes|gradually|not only|at intervals)|\(onom|nickname|baby talk|kiddie|child's word|\(\d{4}|brand|actress|game|hide.and.seek|doll|mother|father|grand|wife|sister|brother|uncle|lady|man;|chimpanzee|gorilla|chihuahua|silkworm|concubine|hooligan|\bcake|play house|multiplication|framework|^baby|drizzle|cash|oops|what is|a little bit|galilee|waikiki|rococo|cartoon|county|sound|better watch|take a bath|good-for-nothing""", RegexOption.IGNORE_CASE)
    /** adjectives whose meaning isn't written in one of those ways */
    private val always = (
        "不鄧鄧 不騰騰 乾剝剝 亂鬆鬆 信仃仃 信的的 傻楞楞 厚疊疊 口慷慷 口輕輕 口震震 喘吁吁 喜衝衝 嘴勺勺 嘴喳喳 嘴喵喵 嘴廟廟 嘴𠴕𠴕 " +
        "坦蕩蕩 天晡晡 天暗暗 好恬恬 好端端 好點點 孤丁丁 孤伶伶 孤另另 孤調調 弱怯怯 心喐喐 心在在 心思思 心攘攘 心驚驚 念孜孜 急匆匆 " +
        "急攘攘 急旋旋 急穰穰 恃定定 恃架架 愁㤕㤕 愁勞勞 意孜孜 慢哼哼 慶烚烚 懵閉閉 戰索索 括剌剌 新束束 新簇簇 暈陀陀 氣丕丕 氣吁吁 " +
        "氣咻咻 氣絲絲 活喇喇 活脫脫 滑碌碌 漠楞楞 烏瀡瀡 爛膎膎 爽歪歪 牙屎屎 生煞煞 瘦擘擘 皮堅堅 皮韌韌 目䁅䁅 目橫橫 目眈眈 盲摸摸 " +
        "直瞪瞪 眼厲厲 眼啤啤 眼坦坦 眼愕愕 眼掘掘 眼橫橫 眼盯盯 眼直直 眼睜睜 矇査査 矇茶茶 硬生生 碧沉沉 碧澄澄 空落落 笑呵呵 笑哈哈 " +
        "笑嘻嘻 笑噳噳 笑弛弛 笑連連 糊突突 美甘甘 翠生生 聲失失 聲痷痷 背寒寒 背熊熊 膽在在 臭亨亨 花撲撲 苦哈哈 苦啾啾 草𢎙𢎙 蒙查查 " +
        "蔫呼呼 蕩悠悠 虎急急 赤巴巴 軟怯怯 軟趴趴 醉厭厭 醜剌剌 鐵錚錚 震揗揗 震騰騰 霧煞煞 青荷荷 面阻阻 響噹噹 頭磬磬 頭頕頕 鬧垓垓 " +
        "鬧荒荒 麻嗖嗖 黑油油 ").trim().split(" ").toSet()
    /** not adjectives, whatever the meaning looks like */
    private val never = (
        "不剌剌 吼叱叱 呼噓噓 唿喇喇 喬寶寶 嘵叱叱 噗嚕嚕 噗碌碌 坐定定 夾娃娃 少奶奶 尾指指 愛誰誰 撲唐唐 撲簌簌 日晝晝 曲躬躬 柴哇哇 " +
        "柴娃娃 死翹翹 洋娃娃 激恬恬 畫圈圈 習大大 老太太 老爺爺 腹便便 趕迸迸 躡悄悄 轉磨磨 錢多多 阿某某 骨都都 魚肉肉 ").trim().split(" ").toSet()
    /** 華語: old words, nearly all from plays and novels of the 元 and 明, listed after the ones in use now */
    val rare = (
        "㑳憋憋 七林林 不登登 不鄧鄧 不騰騰 乾剝剝 乾支支 亂岔岔 亂擾擾 亂攛攛 亂鬆鬆 亮灼灼 光了了 光塌塌 光撻撻 光朗朗 光油油 光綽綽 " +
        "光緻緻 光耀耀 冷丁丁 冷呵呵 冷噓噓 冷霜霜 凍剝剝 凍欽欽 勃騰騰 卒律律 另巍巍 呆登登 呆答答 呆緻緻 呆鄧鄧 喜恣恣 困騰騰 大盼盼 " +
        "大設設 媚姿姿 嫩綽綽 孤丁丁 孤另另 孤調調 寒慘慘 寒抖抖 實拍拍 寬綽綽 弱怯怯 心攘攘 忙劫劫 忙哈哈 念孜孜 怒烘烘 怔呵呵 急攘攘 " +
        "急旋旋 急波波 急煎煎 急穰穰 急簌簌 急颭颭 急鬆鬆 悄冥冥 悶厭厭 悶昏昏 悶沌沌 悶淹淹 悶騰騰 惡哏哏 惱巴巴 惱忿忿 愁戚戚 意孜孜 " +
        "意遲遲 慢哼哼 憋支支 懶設設 戰索索 括剌剌 撲登登 撲鄧鄧 撲騰騰 擻抖抖 文㑳㑳 明丟丟 明幌幌 明汪汪 昏慘慘 昏鄧鄧 暖溶溶 望巴巴 " +
        "格地地 格登登 楞柯柯 樂嘻嘻 死挺挺 氣丕丕 氣勃勃 氣囊囊 氣氳氳 氣狠狠 氣絲絲 氣騰騰 汗溶溶 油幌幌 油晃晃 活喇喇 浪淘淘 涎瞪瞪 " +
        "涎鄧鄧 涼森森 涼珊珊 淡濛濛 清耿耿 滑碌碌 滴屑屑 滴流流 漠楞楞 漫騰騰 火剌剌 火崩崩 火焰焰 火雜雜 焰騰騰 熱剌剌 獃磕磕 生剌剌 " +
        "生煞煞 疙顫顫 病厭厭 痛殺殺 瘦岩岩 瘦巖巖 瘦怯怯 瘦懨懨 瘦括括 癢如如 白了了 白泠泠 白漭漭 白蓬蓬 白鄧鄧 的溜溜 直桶桶 直蹶蹶 " +
        "眼愕愕 眼懸懸 眼瞪瞪 矻睜睜 破殺殺 破設設 碎紛紛 碧沉沉 磣可可 磣磕磕 穩拍拍 窄弓弓 窄鱉鱉 窮滴滴 立欽欽 笑咍咍 笑迷迷 篤簌簌 " +
        "篤速速 精晃晃 糊突突 紅冬冬 紅灼灼 美甘甘 翻滾滾 膩格格 花撲撲 苦啾啾 苦孜孜 荒冗冗 蕩悠悠 薄怯怯 薄溼溼 薄生生 虎彪彪 虎急急 " +
        "血瀝瀝 赤力力 赤巴巴 赤津津 赤資資 足律律 跳躥躥 軟怯怯 輕嬝嬝 辣豁豁 迷忽忽 退怯怯 邈冥冥 醉兀兀 醉厭厭 醜剌剌 長攙攙 雲莽莽 " +
        "青湛湛 青鴉鴉 靜巉巉 靜落落 靜蕩蕩 面團團 頂括括 骨岩岩 骨崖崖 骨溜溜 鬧垓垓 鬧荒荒 鬱沉沉 鬼促促 黃森森 黃甘甘 黑漫漫 黑鬒鬒 " +
        "齊臻臻 ").trim().split(" ").toSet()
}
