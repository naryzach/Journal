import UIKit
#if canImport(JournalKit)
import JournalKit
#endif

/// Lays entries out as a readable book: a header per entry, the text with its formatting, photos, then tags and mood.
/// Takes a while for a long journal, so it doesn't belong on the main thread.
struct PdfBook {
    let title: String
    let entries: [JournalEntry]
    let journals: [JournalNotebook]
    let mediaURL: (String) -> URL

    private static let ink = UIColor(red: 0.13, green: 0.15, blue: 0.14, alpha: 1)
    private static let soft = UIColor(red: 0.43, green: 0.45, blue: 0.44, alpha: 1)
    private static let accent = UIColor(red: 0.18, green: 0.36, blue: 0.31, alpha: 1)
    private static let rule = UIColor(red: 0.86, green: 0.85, blue: 0.82, alpha: 1)
    private static let margin: CGFloat = 54

    /// Writes the book into a file whose name the user sees when they share it.
    func write() throws -> URL {
        let isLetter = ["US", "CA", "MX"].contains(Locale.current.region?.identifier ?? "")
        let page = CGRect(x: 0, y: 0, width: isLetter ? 612 : 595, height: isLetter ? 792 : 842)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Share-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(Self.fileName(title) + ".pdf")
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: file) { context in
            var pages = Pages(context: context, page: page, title: title)
            pages.begin()
            if entries.count != 1 {
                pages.text(title, Self.serif(26, bold: true), Self.ink, after: 6)
                if let first = entries.first, let last = entries.last {
                    let days = "\(JournalFmt.date(first.createdAt, zoneId: first.zoneId)) – \(JournalFmt.date(last.createdAt, zoneId: last.zoneId))"
                    pages.text("\(days)  ·  \(JournalFmt.count(entries.count, "entry"))", .systemFont(ofSize: 9), Self.soft, after: 18)
                }
            }
            for (index, entry) in entries.enumerated() {
                if index > 0 { pages.line() }
                add(entry, to: &pages)
            }
        }
        return file
    }

    static func fileName(_ title: String) -> String {
        let plain = title.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return plain.isEmpty ? "Journal" : String(plain.prefix(60)).trimmingCharacters(in: .whitespaces)
    }

    private func add(_ entry: JournalEntry, to pages: inout Pages) {
        pages.make(room: 110)
        let day = "\(JournalFmt.fullDate(epochDay: entry.dayEpoch))  ·  \(JournalFmt.time(entry.createdAt, zoneId: entry.zoneId))"
        pages.text(day.uppercased(), .systemFont(ofSize: 9.5, weight: .bold), Self.accent, after: 4)
        if !entry.title.isEmpty { pages.text(entry.title, Self.serif(19, bold: true), Self.ink, after: 4) }
        let journal = journals.count > 1 ? journals.first { $0.id == entry.journalId }?.name ?? "" : ""
        let facts = [journal, entry.placeName, entry.weather].filter { !$0.isEmpty }
        pages.text(facts.joined(separator: "  ·  "), .systemFont(ofSize: 9), Self.soft, after: 6)
        pages.text(Self.styled(entry.body), after: 8)
        for photo in entry.photos {
            autoreleasepool {
                if let image = PhotoLoader.read(mediaURL(photo.fileName), maxPixels: 1200) { pages.photo(image) }
            }
        }
        var extras: [String] = []
        if !entry.people.isEmpty { extras.append("With \(entry.people.joined(separator: ", "))") }
        if !entry.tags.isEmpty { extras.append(entry.tags.map { "#\($0)" }.joined(separator: "  ")) }
        if entry.mood != .none { extras.append("Mood: \(entry.mood.label)") }
        if !entry.audioNotes.isEmpty { extras.append("\(JournalFmt.count(entry.audioNotes.count, "voice note")) (not in the PDF)") }
        pages.text(extras.joined(separator: "   ·   "), .systemFont(ofSize: 9), Self.soft, after: 6)
    }

    // MARK: - Text

    private static func serif(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        let plain = UIFont.systemFont(ofSize: size).fontDescriptor
        let descriptor = (plain.withDesign(.serif) ?? plain)
        return UIFont(descriptor: descriptor.withSymbolicTraits(traits) ?? descriptor, size: size)
    }

    /// Markdown with its headings, lists and quotes.
    private static func styled(_ markdown: String) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for block in Md.parse(markdown.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if text.length > 0 { text.append(NSAttributedString(string: "\n", attributes: [.font: serif(11)])) }
            let indent = String(repeating: "    ", count: min(block.level, 8))
            switch block.type {
            case .blank: break
            case .rule: text.append(NSAttributedString(string: "—————", attributes: [.font: serif(11), .foregroundColor: soft]))
            case .code:
                text.append(NSAttributedString(string: block.text, attributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: 10, weight: .regular), .foregroundColor: ink,
                ]))
            case .heading: text.append(inline(block.text, size: [1: 16, 2: 14, 3: 12.5][block.level] ?? 11, bold: true))
            case .bullet: text.append(inline(block.text, before: indent + "•  "))
            case .numbered: text.append(inline(block.text, before: indent + "\(block.number).  "))
            case .task: text.append(inline(block.text, before: indent + (block.checked ? "☑  " : "☐  "), color: block.checked ? soft : ink))
            case .quote: text.append(inline(block.text, italic: true, color: soft))
            case .paragraph: text.append(inline(block.text))
            }
        }
        return text
    }

    private static func inline(
        _ source: String, before: String = "", size: CGFloat = 11, bold: Bool = false, italic: Bool = false, color: UIColor = ink
    ) -> NSAttributedString {
        let text = NSMutableAttributedString(string: before, attributes: [.font: serif(size, bold: bold), .foregroundColor: color])
        for span in Md.inline(source) {
            var look: [NSAttributedString.Key: Any] = [
                .font: span.code ? UIFont.monospacedSystemFont(ofSize: size - 1, weight: .regular)
                    : serif(size, bold: bold || span.bold, italic: italic || span.italic),
                .foregroundColor: span.link == nil ? color : accent,
            ]
            if span.strike { look[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            text.append(NSAttributedString(string: span.text, attributes: look))
        }
        return text
    }

    // MARK: - Pages

    private struct Pages {
        let context: UIGraphicsPDFRendererContext
        let page: CGRect
        let title: String
        private var y: CGFloat = 0
        private var number = 0

        init(context: UIGraphicsPDFRendererContext, page: CGRect, title: String) {
            self.context = context
            self.page = page
            self.title = title
        }

        private var width: CGFloat { page.width - 2 * PdfBook.margin }
        private var bottom: CGFloat { page.height - PdfBook.margin - 10 }
        private var isFresh: Bool { y <= PdfBook.margin }

        mutating func begin() {
            context.beginPage()
            number += 1
            y = PdfBook.margin
            let foot = NSAttributedString(string: "\(title.prefix(70))  ·  \(number)", attributes: [
                .font: UIFont.systemFont(ofSize: 8.5), .foregroundColor: PdfBook.soft,
            ])
            foot.draw(at: CGPoint(x: (page.width - foot.size().width) / 2, y: page.height - 38))
        }

        mutating func make(room: CGFloat) {
            if !isFresh, y + room > bottom { begin() }
        }

        mutating func line() {
            y += 10
            make(room: 4)
            PdfBook.rule.setStroke()
            let path = UIBezierPath()
            path.move(to: CGPoint(x: PdfBook.margin, y: y))
            path.addLine(to: CGPoint(x: page.width - PdfBook.margin, y: y))
            path.lineWidth = 0.7
            path.stroke()
            y += 14
        }

        mutating func text(_ string: String, _ font: UIFont, _ color: UIColor, after: CGFloat) {
            text(NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color]), after: after)
        }

        /// A text goes on on the next page, line by line, when it doesn't fit.
        mutating func text(_ string: NSAttributedString, after: CGFloat) {
            guard string.length > 0 else { return }
            let spaced = NSMutableAttributedString(attributedString: string)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = 1.12
            spaced.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: spaced.length))
            let storage = NSTextStorage(attributedString: spaced)
            let layout = NSLayoutManager()
            storage.addLayoutManager(layout)
            var done = 0
            repeat {
                let container = NSTextContainer(size: CGSize(width: width, height: max(1, bottom - y)))
                container.lineFragmentPadding = 0
                layout.addTextContainer(container)
                let glyphs = layout.glyphRange(for: container)
                if glyphs.length > 0 {
                    layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: PdfBook.margin, y: y))
                    y += layout.usedRect(for: container).height
                    done = NSMaxRange(glyphs)
                } else if isFresh {
                    return
                }
                if done < layout.numberOfGlyphs { begin() }
            } while done < layout.numberOfGlyphs
            y += after
        }

        mutating func photo(_ image: UIImage) {
            guard image.size.width > 0, image.size.height > 0 else { return }
            let scale = min(width / image.size.width, 300 / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            make(room: size.height + 10)
            image.draw(in: CGRect(origin: CGPoint(x: PdfBook.margin, y: y), size: size))
            y += size.height + 10
        }
    }
}
