import SwiftUI

/// A single selection owner for all paragraphs. The surrounding SwiftUI
/// scroll view handles scrolling, including while dragging past the edge.
struct ReadingText: NSViewRepresentable {
    let content: NSAttributedString

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        guard let storage = view.textStorage, !storage.isEqual(to: content) else { return }
        let selection = view.selectedRange()
        let keep = selection.length > 0 && NSMaxRange(selection) <= content.length &&
            (storage.string as NSString).substring(with: selection) == (content.string as NSString).substring(with: selection)
        storage.setAttributedString(content)
        if keep { view.setSelectedRange(selection) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height) + 2)
    }
}

struct ReadingDocument {
    let text = NSMutableAttributedString()

    func paragraph(_ value: String, heading: Bool = false, code: Bool = false,
                   marker: String = "", indent: Bool = false, markdown: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        style.paragraphSpacing = heading ? 5 : 9
        style.paragraphSpacingBefore = heading && text.length > 0 ? 10 : 0
        style.firstLineHeadIndent = indent ? 22 : 0
        style.headIndent = style.firstLineHeadIndent + (marker.isEmpty ? 0 : 26)
        style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
        let size: CGFloat = heading ? 17 : 15
        let attrs: [NSAttributedString.Key:Any] = [
            .font: code ? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
                        : NSFont.systemFont(ofSize: size, weight: heading ? .semibold : .regular),
            .foregroundColor: NSColor.labelColor, .paragraphStyle: style
        ]
        if text.length > 0 {
            text.append(NSAttributedString(string: "\n", attributes: text.attributes(at: text.length - 1, effectiveRange: nil)))
        }
        if !marker.isEmpty {
            let prefix = marker == "•" ? marker : marker + "."
            text.append(NSAttributedString(string: prefix + "\t", attributes: attrs.merging([
                .foregroundColor: NSColor(Paper.ink), .font: NSFont.systemFont(ofSize: 14, weight: .semibold)
            ]) { _, new in new }))
        }
        guard markdown, !code,
              let parsed = try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { text.append(NSAttributedString(string: value, attributes: attrs)); return }
        for run in parsed.runs {
            var a = attrs
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                a[.font] = NSFont.systemFont(ofSize: size, weight: .semibold)
            }
            if run.inlinePresentationIntent?.contains(.emphasized) == true, let f = a[.font] as? NSFont {
                a[.font] = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask)
            }
            if run.inlinePresentationIntent?.contains(.code) == true {
                a[.font] = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            }
            text.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: a))
        }
    }
}
