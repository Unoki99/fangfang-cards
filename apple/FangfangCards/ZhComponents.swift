import SwiftUI

// MARK: - 字的組成: the second page of a 華語 (粵語, 客語) entry, beside 解釋
//
// As the 台語 dictionary's 各地讀音: swipe to it, or tap its tab. Each character of the word: its 部首 and strokes, the
// parts 部首組合 finds it by (tap one for the other characters with it), and its 倉頡 code as 字根 and letters.

struct ZhComponentsPage: View {
    let dict: ZhDict
    let word: String
    /// the part tapped (its characters shown under it), per character
    @State private var open: [String: String] = [:]

    /// a word with 漢字, in 華語, 粵語 or 客語 (the page has the words with it too; the parts when the dictionary
    /// has them: 華語; 粵語 when zh.json is there; 客語)
    static func shows(_ dict: ZhDict, _ e: ZhEntry) -> Bool {
        (1...3).contains(dict.lang) && e.h.unicodeScalars.contains { Zhuyin.isHan($0) }
    }

    private var chars: [String] {
        var seen = Set<String>(), out: [String] = []
        for u in word.unicodeScalars where Zhuyin.isHan(u) {
            let c = String(u)
            if seen.insert(c).inserted { out.append(c) }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(chars, id: \.self) { ch in card(ch) }
            HelpNote(tr("組成：用「部首組合」查字時，這個字裡面找得到的部件；點一個看有它的其他字。倉頡：第一個碼，字根和字母。"))
                .ffFont(.caption2).foregroundStyle(T.muted)
        }
    }

    private func card(_ ch: String) -> some View {
        let parts = dict.components(ch)
        let cj = InputCodes.shared.cangjie(ch)
        let info = dict.charIndex[ch].map { dict.chars[$0] }
        let strokes = info?.strokes ?? dict.strokesOf[ch]
        return FitRow(alignment: .top, spacing: 14) {
            // the character (tap: its own entry)
            charLink(ch, size: 46)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 14).fill(T.btn.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.btnEdge, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 8) {
                // 部首, strokes
                HStack(spacing: 10) {
                    if let r = info?.radical {
                        HStack(spacing: 4) {
                            Text(tr("部首")).ffFont(.caption, .bold).foregroundStyle(T.muted)
                            Text(Simp.show(r)).ffFont(.subheadline, .semibold).foregroundStyle(T.glyph)
                        }
                    }
                    if let n = strokes { Text(tr("\(n) 畫")).ffFont(.caption).foregroundStyle(T.muted) }
                }
                // 組成 (部首組合's parts)
                if !parts.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        label(tr("組成"))
                        FlowLayout(spacing: 6) {
                            ForEach(parts, id: \.self) { p in
                                let on = open[ch] == p
                                Button {
                                    withAnimation(.snappy) { open[ch] = on ? nil : p }
                                } label: {
                                    // (the same squares as the words with it below: one size on the page)
                                    Text(p).font(.system(size: 22, weight: .medium))
                                        .foregroundStyle(on ? T.btnInk : T.glyph)
                                        .frame(minWidth: RelatedTile.cell, minHeight: RelatedTile.cell)
                                        .background(RoundedRectangle(cornerRadius: 9).fill(on ? T.btn : T.key))
                                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(on ? T.btnEdge : T.keyEdge, lineWidth: 1.5))
                                }.tip("組成")
                                .buttonStyle(.fangPlain)
                                .accessibilityLabel(tr("組成") + " " + p)
                            }
                        }
                    }
                    if let p = open[ch] { sameParts(p, except: ch) }
                }
                // 倉頡
                if let cj, !cj.isEmpty {
                    HStack(alignment: .center, spacing: 6) {
                        label(tr("倉頡"))
                        FlowLayout(spacing: 5) {
                            ForEach(Array(cj.enumerated()), id: \.offset) { _, k in
                                VStack(spacing: 0) {
                                    Text(k.radical).font(.system(size: 17, weight: .medium)).foregroundStyle(T.glyph)
                                    Text(k.letter).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(T.muted)
                                }
                                .frame(minWidth: 32, minHeight: 38)
                                .background(RoundedRectangle(cornerRadius: 8).fill(T.fn.opacity(0.8)))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.fnEdge, lineWidth: 1))
                            }
                        }
                    }
                }
                if parts.isEmpty && (cj ?? []).isEmpty {
                    Text(tr("沒有字形資料")).ffFont(.footnote).foregroundStyle(T.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.fn.opacity(0.55)))
    }

    private func label(_ t: String) -> some View {
        Text(t).ffFont(.caption, .bold).foregroundStyle(T.muted).frame(width: 34, alignment: .leading).padding(.top, 8)
    }

    /// the other characters with this part (the commoner first, as 部首組合 lists them)
    private func sameParts(_ p: String, except ch: String) -> some View {
        let cs = dict.charsWith(radicals: [p]).filter { $0 != ch && dict.usual($0) != nil }
        return VStack(alignment: .leading, spacing: 4) {
            Text(tr("有「\(p)」的字（\(cs.count)）")).ffFont(.caption).foregroundStyle(T.muted)
            FlowLayout(spacing: 4) {
                ForEach(cs.prefix(60), id: \.self) { c in
                    charLink(c, size: 20)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(T.fn.opacity(0.8)))
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(T.btn.opacity(0.18)))
        .transition(.opacity)
    }

    /// a character, opening its entry (when the dictionary has it as a word of its own)
    @ViewBuilder private func charLink(_ ch: String, size: CGFloat) -> some View {
        if let i = dict.usual(ch) {
            NavigationLink(value: ZhKey(k: dict.entries[i].k)) {
                Text(Simp.show(ch)).font(.system(size: size, weight: .regular)).foregroundStyle(T.glyph)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }.tip("#詞條")
            .buttonStyle(.fangPlain)
        } else {
            Text(Simp.show(ch)).font(.system(size: size, weight: .regular)).foregroundStyle(T.glyph)
        }
    }
}
