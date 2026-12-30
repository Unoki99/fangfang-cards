import SwiftUI
import UIKit

// MARK: - a text box of several lines that leaves the keyboard's unfinished characters alone
//
// SwiftUI's TextField with axis: .vertical lost them: with a keyboard (Magic Keyboard), Enter, which puts in the 注音 or
// 拼音 being typed, emptied the box instead. This is a UITextView, and nothing is written into it while the keyboard is
// still putting characters together.

struct ComposeField: UIViewRepresentable {
    let prompt: String
    @Binding var text: String
    /// the size it's designed with; grown with the text size chosen
    var size: CGFloat = 17
    var ink: Color = T.glyph
    var lines = 1
    var capitals: UITextAutocapitalizationType = .sentences
    var corrects = true
    /// whether it has the keyboard (nil: nobody needs to know)
    var focus: Binding<Bool>? = nil
    @AppStorage(TextSize.key) private var level = TextSize.standard
    @AppStorage(DictFont.key) private var dictFont = 0

    init(_ prompt: String, text: Binding<String>, size: CGFloat = 17, ink: Color = T.glyph, lines: Int = 1,
         capitals: UITextAutocapitalizationType = .sentences, corrects: Bool = true, focus: Binding<Bool>? = nil) {
        self.prompt = prompt; _text = text; self.size = size; self.ink = ink; self.lines = lines
        self.capitals = capitals; self.corrects = corrects; self.focus = focus
    }

    private var font: UIFont {
        #if targetEnvironment(macCatalyst)
        let s = size * 0.77 * TextSize.factor(level)
        #else
        let s = TextSize.padScales && level > 0 ? size * TextSize.factor(level) : UIFontMetrics.default.scaledValue(for: size)
        #endif
        return DictFont.uiFont(s, style: dictFont) ?? .systemFont(ofSize: s)
    }

    func makeCoordinator() -> Coord { Coord(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.autocapitalizationType = capitals
        v.autocorrectionType = corrects ? .default : .no
        v.spellCheckingType = corrects ? .default : .no
        v.text = text
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let l = context.coordinator.label
        l.numberOfLines = 1
        l.isAccessibilityElement = false
        v.addSubview(l)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        let f = font
        if v.font != f { v.font = f }
        v.textColor = UIColor(ink)
        // (never while the keyboard is putting characters together)
        if v.markedTextRange == nil, v.text != text { v.text = text }
        v.isEditable = context.environment.isEnabled
        v.accessibilityLabel = prompt
        c.label.text = prompt
        c.label.font = f
        c.label.textColor = UIColor(T.muted).withAlphaComponent(0.6)
        c.label.sizeToFit()
        c.label.isHidden = !v.text.isEmpty
        if let focus, focus.wrappedValue != v.isFirstResponder {
            // (not while SwiftUI is updating the view)
            let want = focus.wrappedValue
            DispatchQueue.main.async {
                guard focus.wrappedValue == want, want != v.isFirstResponder else { return }
                if !want { v.resignFirstResponder() } else if !v.becomeFirstResponder() { focus.wrappedValue = false }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        guard w.isFinite, w > 0 else { return nil }
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: max(s.height, ceil(font.lineHeight) * CGFloat(max(1, lines))))
    }

    @MainActor
    final class Coord: NSObject, UITextViewDelegate {
        var parent: ComposeField
        let label = UILabel()
        init(_ p: ComposeField) { parent = p }

        func textViewDidChange(_ t: UITextView) {
            label.isHidden = !t.text.isEmpty
            if parent.text != t.text { parent.text = t.text }
        }
        func textViewDidBeginEditing(_ t: UITextView) {
            if let f = parent.focus, !f.wrappedValue { f.wrappedValue = true }
        }
        func textViewDidEndEditing(_ t: UITextView) {
            if let f = parent.focus, f.wrappedValue { f.wrappedValue = false }
        }
    }
}
