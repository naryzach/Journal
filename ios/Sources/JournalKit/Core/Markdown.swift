import Foundation

/// A small Markdown dialect for journal entries matching Android `Markdown.kt`:
/// headings, **bold**, *italic*, ~~strike~~, `code`, links, bullet / numbered / task lists, quotes, fenced code and rules.
public enum BlockType: Sendable, Equatable {
    case paragraph, heading, bullet, numbered, task, quote, code, rule, blank
}

public struct MdBlock: Sendable, Equatable, Identifiable {
    public var id: String { "\(line)-\(type)-\(text.prefix(16))" }
    public let type: BlockType
    public let text: String
    public let level: Int
    public let number: Int
    public let checked: Bool
    public let line: Int

    public init(type: BlockType, text: String, level: Int = 0, number: Int = 0, checked: Bool = false, line: Int = 0) {
        self.type = type
        self.text = text
        self.level = level
        self.number = number
        self.checked = checked
        self.line = line
    }
}

public struct MdSpan: Sendable, Equatable {
    public let text: String
    public let bold: Bool
    public let italic: Bool
    public let strike: Bool
    public let code: Bool
    public let link: String?

    public init(text: String, bold: Bool = false, italic: Bool = false, strike: Bool = false, code: Bool = false, link: String? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.strike = strike
        self.code = code
        self.link = link
    }

    fileprivate func withText(_ t: String) -> MdSpan {
        MdSpan(text: t, bold: bold, italic: italic, strike: strike, code: code, link: link)
    }

    fileprivate func sameStyle(as other: MdSpan) -> Bool {
        bold == other.bold && italic == other.italic && strike == other.strike && code == other.code && link == other.link
    }
}

public enum Md {
    private static let headingRe = try! NSRegularExpression(pattern: "^(#{1,6})\\s+(.*)$")
    private static let taskRe = try! NSRegularExpression(pattern: "^(\\s*)[-*+]\\s+\\[([ xX])\\]\\s?(.*)$")
    private static let bulletRe = try! NSRegularExpression(pattern: "^(\\s*)[-*+]\\s+(.*)$")
    private static let numberedRe = try! NSRegularExpression(pattern: "^(\\s*)(\\d{1,9})[.)]\\s+(.*)$")
    private static let quoteRe = try! NSRegularExpression(pattern: "^>\\s?(.*)$")
    private static let ruleRe = try! NSRegularExpression(pattern: "^\\s{0,3}([-*_])(\\s*\\1){2,}\\s*$")
    private static let urlRe = try! NSRegularExpression(pattern: "https?://[^\\s<>()\\[\\]]+[^\\s<>()\\[\\].,;:!?'\\\"]")
    private static let hashtagRe = try! NSRegularExpression(pattern: "(?<![\\w&/#])#([\\p{L}][\\p{L}\\p{N}_-]{0,38})")

    public static func parse(_ src: String) -> [MdBlock] {
        let normalized = src.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var out: [MdBlock] = []
        var i = 0
        while i < lines.count {
            let raw = lines[i]
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                let start = i
                var body: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    body.append(lines[i])
                    i += 1
                }
                out.append(MdBlock(type: .code, text: body.joined(separator: "\n"), line: start))
                i += 1
                continue
            }
            out.append(parseLine(raw, index: i))
            i += 1
        }
        return out
    }

    private static func matchFull(_ re: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let m = re.firstMatch(in: s, range: range), m.range == range else { return nil }
        return (0..<m.numberOfRanges).map { idx in
            let r = m.range(at: idx)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    private static func parseLine(_ raw: String, index: Int) -> MdBlock {
        if raw.trimmingCharacters(in: .whitespaces).isEmpty {
            return MdBlock(type: .blank, text: "", line: index)
        }
        if let g = matchFull(headingRe, raw) {
            return MdBlock(type: .heading, text: g[2].trimmingCharacters(in: .whitespaces), level: g[1].count, line: index)
        }
        if matchFull(ruleRe, raw) != nil {
            return MdBlock(type: .rule, text: "", line: index)
        }
        if let g = matchFull(taskRe, raw) {
            return MdBlock(type: .task, text: g[3], level: g[1].count / 2, checked: g[2] != " ", line: index)
        }
        if let g = matchFull(bulletRe, raw) {
            return MdBlock(type: .bullet, text: g[2], level: g[1].count / 2, line: index)
        }
        if let g = matchFull(numberedRe, raw) {
            return MdBlock(type: .numbered, text: g[3], level: g[1].count / 2, number: Int(g[2]) ?? 1, line: index)
        }
        if let g = matchFull(quoteRe, raw) {
            return MdBlock(type: .quote, text: g[1], line: index)
        }
        return MdBlock(type: .paragraph, text: raw, line: index)
    }

    // MARK: - Inline parsing

    public static func inline(_ text: String) -> [MdSpan] {
        var out: [MdSpan] = []
        inlineInto(Array(text), style: MdSpan(text: ""), out: &out)
        var merged: [MdSpan] = []
        for s in out where !s.text.isEmpty {
            if let last = merged.last, last.sameStyle(as: s) {
                merged[merged.count - 1] = last.withText(last.text + s.text)
            } else {
                merged.append(s)
            }
        }
        return merged
    }

    private static let escapable = Set("\\`*_{}[]()#+-.!~>")

    private static func isWordChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber
    }

    private static func inlineInto(_ chars: [Character], style: MdSpan, out: inout [MdSpan]) {
        var plain = ""
        func flush() {
            if !plain.isEmpty {
                out.append(style.withText(plain))
                plain = ""
            }
        }
        var i = 0
        let count = chars.count
        while i < count {
            let c = chars[i]
            if c == "\\", i + 1 < count, escapable.contains(chars[i + 1]) {
                plain.append(chars[i + 1])
                i += 2
                continue
            }
            if c == "`" {
                if let end = findChar(chars, "`", from: i + 1), end > i + 1 {
                    flush()
                    let codeText = String(chars[(i + 1)..<end])
                    out.append(MdSpan(text: codeText, bold: style.bold, italic: style.italic, strike: style.strike, code: true, link: style.link))
                    i = end + 1
                    continue
                }
            }
            if c == "[" {
                if let close = findSubsequence(chars, ["]", "("], from: i + 1),
                   let paren = findChar(chars, ")", from: close + 2),
                   close > i + 1, paren > close {
                    flush()
                    let label = Array(chars[(i + 1)..<close])
                    let target = String(chars[(close + 2)..<paren]).trimmingCharacters(in: .whitespaces)
                    let linkStyle = MdSpan(text: "", bold: style.bold, italic: style.italic, strike: style.strike, code: style.code, link: target)
                    inlineInto(label, style: linkStyle, out: &out)
                    i = paren + 1
                    continue
                }
            }
            if c == "h", style.link == nil {
                let rem = String(chars[i..<count])
                if rem.hasPrefix("http://") || rem.hasPrefix("https://") {
                    let ns = rem as NSString
                    if let m = urlRe.firstMatch(in: rem, range: NSRange(location: 0, length: ns.length)), m.range.location == 0 {
                        let matched = ns.substring(with: m.range)
                        flush()
                        out.append(MdSpan(text: matched, bold: style.bold, italic: style.italic, strike: style.strike, code: style.code, link: matched))
                        i += matched.count
                        continue
                    }
                }
            }
            // ** / __ bold, ~~ strike
            if (c == "*" || c == "_" || c == "~"), i + 1 < count, chars[i + 1] == c {
                let marker: [Character] = [c, c]
                let opensOk = i + 2 < count && !chars[i + 2].isWhitespace && (c != "_" || i == 0 || !isWordChar(chars[i - 1]))
                if opensOk, let end = findClose(chars, marker: marker, from: i + 2, requireBoundary: c == "_") {
                    flush()
                    let innerStyle = c == "~"
                        ? MdSpan(text: "", bold: style.bold, italic: style.italic, strike: true, code: style.code, link: style.link)
                        : MdSpan(text: "", bold: true, italic: style.italic, strike: style.strike, code: style.code, link: style.link)
                    inlineInto(Array(chars[(i + 2)..<end]), style: innerStyle, out: &out)
                    i = end + 2
                    continue
                }
            }
            // * / _ italic
            if c == "*" || c == "_" {
                let opensOk = i + 1 < count && !chars[i + 1].isWhitespace && chars[i + 1] != c && (c != "_" || i == 0 || !isWordChar(chars[i - 1]))
                if opensOk, let end = findClose(chars, marker: [c], from: i + 1, requireBoundary: c == "_") {
                    flush()
                    let innerStyle = MdSpan(text: "", bold: style.bold, italic: true, strike: style.strike, code: style.code, link: style.link)
                    inlineInto(Array(chars[(i + 1)..<end]), style: innerStyle, out: &out)
                    i = end + 1
                    continue
                }
            }
            plain.append(c)
            i += 1
        }
        flush()
    }

    private static func findChar(_ chars: [Character], _ target: Character, from: Int) -> Int? {
        guard from < chars.count else { return nil }
        for idx in from..<chars.count {
            if chars[idx] == target { return idx }
        }
        return nil
    }

    private static func findSubsequence(_ chars: [Character], _ seq: [Character], from: Int) -> Int? {
        guard from <= chars.count - seq.count else { return nil }
        for idx in from...(chars.count - seq.count) {
            var ok = true
            for j in 0..<seq.count {
                if chars[idx + j] != seq[j] { ok = false; break }
            }
            if ok { return idx }
        }
        return nil
    }

    private static func findClose(_ chars: [Character], marker: [Character], from: Int, requireBoundary: Bool) -> Int? {
        let mLen = marker.count
        var i = from
        while i <= chars.count - mLen {
            if chars[i] == "\\" { i += 2; continue }
            var matches = true
            for j in 0..<mLen where chars[i + j] != marker[j] {
                matches = false; break
            }
            if matches && i > from && !chars[i - 1].isWhitespace {
                let after = i + mLen
                let doubled = mLen == 1 && after < chars.count && chars[after] == marker[0]
                let boundaryOk = !requireBoundary || after >= chars.count || !isWordChar(chars[after])
                if !doubled && boundaryOk { return i }
            }
            i += 1
        }
        return nil
    }

    // MARK: - Derived text

    public static func plain(_ src: String) -> String {
        var out = ""
        for b in parse(src) {
            switch b.type {
            case .rule: break
            case .blank: out += "\n"
            case .code: out += b.text + "\n"
            case .bullet: out += "• " + plainInline(b.text) + "\n"
            case .numbered: out += "\(b.number). " + plainInline(b.text) + "\n"
            case .task: out += (b.checked ? "☑ " : "☐ ") + plainInline(b.text) + "\n"
            default: out += plainInline(b.text) + "\n"
            }
        }
        while out.last?.isNewline == true || out.last == " " {
            out.removeLast()
        }
        return out
    }

    public static func plainInline(_ text: String) -> String {
        inline(text).map(\.text).joined()
    }

    public static func wordCount(_ src: String) -> Int {
        let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        return plain(trimmed)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { token in token.contains { $0.isLetter || $0.isNumber } }
            .count
    }

    public static func preview(_ src: String, max: Int = 220) -> String {
        let text = plain(src)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if text.count <= max { return text }
        let prefix = String(text.prefix(max)).trimmingCharacters(in: .whitespaces)
        return prefix + "…"
    }

    public static func firstLine(_ src: String) -> String {
        for b in parse(src) {
            if b.type == .blank || b.type == .rule { continue }
            let t = plainInline(b.text).trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return t }
        }
        return ""
    }

    public static func toggleTask(_ src: String, line: Int) -> String {
        var lines = src.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return src }
        guard let g = matchFull(taskRe, lines[line]) else { return src }
        let now = g[2] == " " ? "x" : " "
        lines[line] = "\(g[1])- [\(now)] \(g[3])"
        return lines.joined(separator: "\n")
    }

    public static func hashtags(_ src: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for b in parse(src) {
            if b.type == .code || b.type == .heading { continue }
            let ns = b.text as NSString
            let matches = hashtagRe.matches(in: b.text, range: NSRange(location: 0, length: ns.length))
            for m in matches where m.numberOfRanges > 1 {
                let tag = ns.substring(with: m.range(at: 1)).lowercased()
                if seen.insert(tag).inserted {
                    result.append(tag)
                }
            }
        }
        return result
    }
}

// MARK: - Selection/Cursor-aware Editing Operations (UTF-16 offsets for UITextView compatibility)

public struct TextEdit: Equatable, Sendable {
    public let text: String
    /// Selection start and end as UTF-16 code unit offsets (matches NSRange / UITextView).
    public let selStart: Int
    public let selEnd: Int

    public init(text: String, selStart: Int, selEnd: Int) {
        self.text = text
        self.selStart = selStart
        self.selEnd = selEnd
    }

    public var range: NSRange {
        NSRange(location: selStart, length: max(0, selEnd - selStart))
    }
}

public enum MdEdit {
    private static let anyPrefixRe = try! NSRegularExpression(pattern: "^(\\s*)(#{1,6}\\s+|[-*+]\\s+\\[[ xX]\\]\\s+|[-*+]\\s+|\\d{1,9}[.)]\\s+|>\\s?)")
    private static let headingPrefixRe = try! NSRegularExpression(pattern: "^(#{1,6})\\s+")
    private static let continueListRe = try! NSRegularExpression(pattern: "^(\\s*)([-*+]\\s+\\[[ xX]\\]\\s+|[-*+]\\s+|(\\d{1,9})([.)])\\s+|>\\s?)(.*)$")
    private static let numberedPrefixRe = try! NSRegularExpression(pattern: "^\\d+\\.\\s$")
    private static let anyNumberedRe = try! NSRegularExpression(pattern: "^\\d+[.)]\\s+$")

    public static func wrap(text: String, start: Int, end: Int, marker: String) -> TextEdit {
        let ns = text as NSString
        let len = ns.length
        let s = max(0, min(min(start, end), len))
        let e = max(0, min(max(start, end), len))
        let m = (marker as NSString).length

        if s == e {
            let result = ns.substring(to: s) + marker + marker + ns.substring(from: e)
            return TextEdit(text: result, selStart: s + m, selEnd: s + m)
        }

        let selected = ns.substring(with: NSRange(location: s, length: e - s))
        if e - s >= 2 * m && selected.hasPrefix(marker) && selected.hasSuffix(marker) {
            let inner = (selected as NSString).substring(with: NSRange(location: m, length: (e - s) - 2 * m))
            let result = ns.substring(to: s) + inner + ns.substring(from: e)
            return TextEdit(text: result, selStart: s, selEnd: s + (inner as NSString).length)
        }

        if s >= m && e + m <= len {
            let before = ns.substring(with: NSRange(location: s - m, length: m))
            let after = ns.substring(with: NSRange(location: e, length: m))
            if before == marker && after == marker {
                let result = ns.substring(to: s - m) + selected + ns.substring(from: e + m)
                return TextEdit(text: result, selStart: s - m, selEnd: e - m)
            }
        }

        let result = ns.substring(to: s) + marker + selected + marker + ns.substring(from: e)
        return TextEdit(text: result, selStart: s + m, selEnd: e + m)
    }

    public static func prefixLines(text: String, start: Int, end: Int, prefix: String) -> TextEdit {
        let ns = text as NSString
        let len = ns.length
        let s = max(0, min(min(start, end), len))
        let e = max(0, min(max(start, end), len))

        let prevNl = s > 0 ? ns.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: s)).location : NSNotFound
        let blockStart = prevNl == NSNotFound ? 0 : prevNl + 1
        let nextNl = e < len ? ns.range(of: "\n", options: [], range: NSRange(location: e, length: len - e)).location : NSNotFound
        let blockEnd = nextNl == NSNotFound ? len : nextNl

        let block = ns.substring(with: NSRange(location: blockStart, length: blockEnd - blockStart))
        let lines = block.components(separatedBy: "\n")
        let isNumbered = numberedPrefixRe.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) != nil

        let nonBlank = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allHave: Bool = !nonBlank.isEmpty && nonBlank.allSatisfy { l in
            let lns = l as NSString
            guard let m = anyPrefixRe.firstMatch(in: l, range: NSRange(location: 0, length: lns.length)) else { return false }
            let foundPrefix = lns.substring(with: m.range(at: 2))
            if foundPrefix == prefix { return true }
            if isNumbered {
                return anyNumberedRe.firstMatch(in: foundPrefix, range: NSRange(location: 0, length: (foundPrefix as NSString).length)) != nil
            }
            return false
        }

        var n = 0
        let changed = lines.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 { return line }
            let lns = line as NSString
            let m = anyPrefixRe.firstMatch(in: line, range: NSRange(location: 0, length: lns.length))
            let indent: String
            let body: String
            if let m = m {
                indent = lns.substring(with: m.range(at: 1))
                body = lns.substring(from: m.range.location + m.range.length)
            } else {
                indent = String(line.prefix { $0 == " " })
                body = String(line.drop { $0 == " " })
            }
            if allHave {
                return indent + body
            } else {
                n += 1
                let applied = isNumbered ? "\(n). " : prefix
                return indent + applied + body
            }
        }

        let replaced = changed.joined(separator: "\n")
        let replacedLen = (replaced as NSString).length
        let result = ns.substring(to: blockStart) + replaced + ns.substring(from: blockEnd)

        if lines.count == 1 {
            let delta = replacedLen - (blockEnd - blockStart)
            let cursor = max(blockStart, min(e + delta, blockStart + replacedLen))
            return TextEdit(text: result, selStart: cursor, selEnd: cursor)
        }
        return TextEdit(text: result, selStart: blockStart, selEnd: blockStart + replacedLen)
    }

    public static func cycleHeading(text: String, cursor: Int) -> TextEdit {
        let ns = text as NSString
        let len = ns.length
        let c = max(0, min(cursor, len))
        let prevNl = c > 0 ? ns.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: c)).location : NSNotFound
        let lineStart = prevNl == NSNotFound ? 0 : prevNl + 1
        let nextNl = c < len ? ns.range(of: "\n", options: [], range: NSRange(location: c, length: len - c)).location : NSNotFound
        let lineEnd = nextNl == NSNotFound ? len : nextNl

        let line = ns.substring(with: NSRange(location: lineStart, length: lineEnd - lineStart))
        let lns = line as NSString
        let m = headingPrefixRe.firstMatch(in: line, range: NSRange(location: 0, length: lns.length))
        let body = m != nil ? lns.substring(from: m!.range.length) : line
        let level = m != nil ? m!.range(at: 1).length : 0
        let next: String
        switch level {
        case 0: next = "# "
        case 1: next = "## "
        case 2: next = "### "
        default: next = ""
        }
        let replaced = next + body
        let result = ns.substring(to: lineStart) + replaced + ns.substring(from: lineEnd)
        let newCursor = lineStart + (replaced as NSString).length
        return TextEdit(text: result, selStart: newCursor, selEnd: newCursor)
    }

    /// Call after the user typed a newline at `cursor` (UTF-16 offset where `text[cursor - 1] == '\n'`).
    public static func continueList(text: String, cursor: Int) -> TextEdit? {
        let ns = text as NSString
        guard cursor >= 1, cursor <= ns.length, ns.character(at: cursor - 1) == 10 else { return nil }
        let prevNl = cursor >= 2
            ? ns.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: cursor - 1)).location
            : NSNotFound
        let prevStart = prevNl == NSNotFound ? 0 : prevNl + 1
        let prev = ns.substring(with: NSRange(location: prevStart, length: (cursor - 1) - prevStart))
        let pns = prev as NSString
        let fullRange = NSRange(location: 0, length: pns.length)
        guard let m = continueListRe.firstMatch(in: prev, range: fullRange), m.range == fullRange else { return nil }

        let indent = pns.substring(with: m.range(at: 1))
        let marker = pns.substring(with: m.range(at: 2))
        let numStr = m.range(at: 3).location == NSNotFound ? "" : pns.substring(with: m.range(at: 3))
        let numPunct = m.range(at: 4).location == NSNotFound ? "" : pns.substring(with: m.range(at: 4))
        let rest = pns.substring(with: m.range(at: 5))

        if rest.trimmingCharacters(in: .whitespaces).isEmpty {
            let cleaned = ns.substring(to: prevStart) + ns.substring(from: cursor)
            return TextEdit(text: cleaned, selStart: prevStart, selEnd: prevStart)
        }

        let next: String
        if let num = Int(numStr) {
            next = "\(num + 1)\(numPunct) "
        } else if marker.contains("[") {
            next = marker
                .replacingOccurrences(of: "[x]", with: "[ ]")
                .replacingOccurrences(of: "[X]", with: "[ ]")
        } else {
            next = marker
        }
        let insert = indent + next
        let result = ns.substring(to: cursor) + insert + ns.substring(from: cursor)
        let newCursor = cursor + (insert as NSString).length
        return TextEdit(text: result, selStart: newCursor, selEnd: newCursor)
    }

    public static func link(text: String, start: Int, end: Int, url: String = "") -> TextEdit {
        let ns = text as NSString
        let len = ns.length
        let s = max(0, min(min(start, end), len))
        let e = max(0, min(max(start, end), len))
        let selected = ns.substring(with: NSRange(location: s, length: e - s))
        let label = selected.isEmpty ? "link" : selected
        let md = "[\(label)](\(url))"
        let urlStart = s + (label as NSString).length + 3
        let result = ns.substring(to: s) + md + ns.substring(from: e)
        return TextEdit(text: result, selStart: urlStart, selEnd: urlStart + (url as NSString).length)
    }
}

public final class UndoStack {
    private let limit: Int
    private var undoStack: [String] = []
    private var redoStack: [String] = []
    private var current: String = ""

    public init(limit: Int = 200) {
        self.limit = limit
    }

    public func reset(_ text: String) {
        undoStack.removeAll()
        redoStack.removeAll()
        current = text
    }

    public func push(_ text: String) {
        guard text != current else { return }
        undoStack.append(current)
        if undoStack.count > limit { undoStack.removeFirst() }
        redoStack.removeAll()
        current = text
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func undo() -> String? {
        guard let prev = undoStack.popLast() else { return nil }
        redoStack.append(current)
        current = prev
        return prev
    }

    public func redo() -> String? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        current = next
        return next
    }
}
