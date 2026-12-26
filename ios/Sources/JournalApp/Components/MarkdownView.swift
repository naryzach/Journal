import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Full Markdown reader matching Android `MarkdownView.kt`:
/// headings, bold/italic/strike/code/links, bulleted & numbered lists,
/// interactive checkable `- [ ]` task lists, blockquotes with primary bar, code blocks, rules.
public struct MarkdownView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.writingStyle) private var writing
    let markdown: String
    var onToggleTask: ((Int) -> Void)? = nil

    public init(_ markdown: String, onToggleTask: ((Int) -> Void)? = nil) {
        self.markdown = markdown
        self.onToggleTask = onToggleTask
    }

    public var body: some View {
        let blocks = Md.parse(markdown)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ b: MdBlock) -> some View {
        switch b.type {
        case .blank:
            Spacer().frame(height: 10 * writing.scale)

        case .heading:
            let size: CGFloat = {
                switch b.level {
                case 1: return 26
                case 2: return 22
                case 3: return 19
                default: return 17
                }
            }()
            Text(inlineAttributed(b.text, baseSize: size, bold: true))
                .foregroundStyle(palette.onSurface)
                .padding(.top, 6)

        case .paragraph:
            Text(inlineAttributed(b.text, baseSize: 17))
                .foregroundStyle(palette.onSurface)
                .lineSpacing(5 * writing.scale)

        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                    .font(writing.font(size: 17))
                    .foregroundStyle(palette.onSurface)
                    .frame(width: 16, alignment: .leading)
                Text(inlineAttributed(b.text, baseSize: 17))
                    .foregroundStyle(palette.onSurface)
                    .lineSpacing(4 * writing.scale)
            }
            .padding(.leading, CGFloat(b.level) * 20)

        case .numbered:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(b.number).")
                    .font(writing.font(size: 17))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .frame(minWidth: 24, alignment: .leading)
                Text(inlineAttributed(b.text, baseSize: 17))
                    .foregroundStyle(palette.onSurface)
                    .lineSpacing(4 * writing.scale)
            }
            .padding(.leading, CGFloat(b.level) * 20)

        case .task:
            HStack(alignment: .top, spacing: 10) {
                Button {
                    onToggleTask?(b.line)
                } label: {
                    Image(systemName: b.checked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 20 * writing.scale))
                        .foregroundStyle(b.checked ? palette.primary : palette.onSurfaceVariant)
                        // Easier to hit, without moving the lines apart.
                        .contentShape(Rectangle().inset(by: -10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(b.text)
                .accessibilityValue(b.checked ? "Done" : "Not done")
                .disabled(onToggleTask == nil)
                .padding(.top, 2)

                Text(inlineAttributed(b.text, baseSize: 17, strikethrough: b.checked))
                    .foregroundStyle(b.checked ? palette.onSurfaceVariant : palette.onSurface)
                    .lineSpacing(4 * writing.scale)
            }
            .padding(.leading, CGFloat(b.level) * 20)
            .padding(.vertical, 2)

        case .quote:
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.primary.opacity(0.55))
                    .frame(width: 3)
                Text(inlineAttributed(b.text, baseSize: 17, italic: true))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineSpacing(4 * writing.scale)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)

        case .code:
            ScrollView(.horizontal, showsIndicators: false) {
                Text(b.text)
                    .font(.system(size: 14 * writing.scale, design: .monospaced))
                    .foregroundStyle(palette.onSurface)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceContainerHigh)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.vertical, 4)

        case .rule:
            Divider()
                .overlay(palette.outlineVariant)
                .padding(.vertical, 10)
        }
    }

    private func inlineAttributed(_ text: String, baseSize: CGFloat, bold: Bool = false, italic: Bool = false, strikethrough: Bool = false) -> AttributedString {
        var result = AttributedString()
        for span in Md.inline(text) {
            var part = AttributedString(span.text)
            let isBold = bold || span.bold
            let isItalic = italic || span.italic
            if span.code {
                part.font = .system(size: (baseSize - 2) * writing.scale, design: .monospaced)
                part.backgroundColor = palette.surfaceContainerHigh
            } else {
                var f = writing.font(size: baseSize, weight: isBold ? .bold : .regular)
                if isItalic { f = f.italic() }
                part.font = f
            }
            if strikethrough || span.strike {
                part.strikethroughStyle = .single
            }
            if let linkStr = span.link {
                let fixed = (linkStr.contains("://") || linkStr.hasPrefix("mailto:") || linkStr.hasPrefix("tel:")) ? linkStr : "https://\(linkStr)"
                if let url = URL(string: fixed) {
                    part.link = url
                }
                part.foregroundColor = palette.primary
                part.underlineStyle = .single
            }
            result.append(part)
        }
        return result
    }
}
