#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// How a stretch of writing is emphasized on the page.
package struct EmphasisStyle: OptionSet, Hashable {
    package let rawValue: Int
    package init(rawValue: Int) { self.rawValue = rawValue }

    package static let bold = EmphasisStyle(rawValue: 1)
    package static let italic = EmphasisStyle(rawValue: 2)

    var mark: String { self == .bold ? "**" : "*" }
}

extension NSAttributedString.Key {
    /// The `EmphasisStyle` (its raw value) of text on the page. Kept apart from the font, which
    /// the system replaces for characters the writing font lacks.
    package static let fallowEmphasis = NSAttributedString.Key("com.ryanromanov.Fallow.emphasis")
}

/// Turns Markdown's bold and italic marks into styled text for the page, and back into marks
/// for the file: `**bold**`, `*italic*` and `***both***`.
///
/// A file must never change just by being opened and saved. So a passage whose marks wouldn't be
/// written back exactly as they were is read as typed, marks and all.
package enum MarkedText {
    package struct Run: Equatable {
        package var text: String
        package var style: EmphasisStyle

        package init(_ text: String, _ style: EmphasisStyle = []) {
            self.text = text
            self.style = style
        }
    }

    // MARK: Reading

    /// The text as the page shows it.
    package static func read(_ text: String) -> [Run] {
        guard text.contains("*") else { return text.isEmpty ? [] : [Run(text)] }
        var runs: [Run] = []
        for block in blocks(of: text) {
            if let same = sameWhenWritten(block) {
                runs += same
            } else {
                // One odd line shouldn't leave the whole paragraph as typed.
                for line in lines(of: block) { runs += sameWhenWritten(line) ?? [Run(line)] }
            }
        }
        let result = merged(runs)
        // Lines read one by one may join up differently when written together.
        return write(result) == text ? result : [Run(text)]
    }

    /// The block's runs, if they'd be written back exactly as the block is.
    private static func sameWhenWritten(_ block: String) -> [Run]? {
        // A `\*` is an asterisk that isn't a mark, or else just what was typed.
        for escapes in block.contains("\\*") ? [true, false] : [false] {
            let runs = parse(block: block, escapes: escapes)
            if write(runs) == block { return runs }
        }
        return nil
    }

    /// Every emphasis Markdown sees, whether or not it would be written back the same way.
    /// Exports, which are never read back, use this.
    static func parse(_ text: String) -> [Run] {
        merged(blocks(of: text).flatMap { sameWhenWritten($0) ?? parse(block: $0, escapes: false) })
    }

    /// Every ASCII punctuation mark but `*`, which Markdown would otherwise read as syntax.
    private static let notEmphasis = try! NSRegularExpression(pattern: #"[!-)+-/:-@\[-`{-~]"#)
    /// The same, but for backslashes before a `*`, which Markdown reads in pairs as backslashes,
    /// with an odd one out making the `*` an asterisk.
    private static let notEmphasisOrEscape = try! NSRegularExpression(pattern: #"\\(?!\\*\*)|[!-)+-/:-@\[\]-`{-~]"#)
    /// A `*` between digits, as in `2*3*4`, is multiplication.
    private static let multiplication = try! NSRegularExpression(pattern: #"(?<=\d)\*(?=\d)"#)
    /// Any other `*`, with the backslashes before it.
    private static let asterisk = try! NSRegularExpression(pattern: #"(\\*)(?:(?<!\d)\*|\*(?!\d))"#)

    /// Foundation's Markdown parser knows how marks pair up even when they touch. Everything
    /// else it would read (links, code, headings, lists, escapes) is escaped first, so it comes
    /// out as typed.
    private static func parse(block: String, escapes: Bool) -> [Run] {
        guard block.contains("*") else { return block.isEmpty ? [] : [Run(block)] }
        let prefix = String(block.prefix(prefixLength(block)))
        let rest = String(block.dropFirst(prefix.count))
        var escaped = (escapes ? notEmphasisOrEscape : notEmphasis).stringByReplacingMatches(in: rest, range: whole(rest), withTemplate: #"\\$0"#)
        // Read as typed, a `\*` is both of its characters, and still not a mark.
        if !escapes { escaped = escaped.replacingOccurrences(of: #"\\*"#, with: #"\\\*"#) }
        escaped = multiplication.stringByReplacingMatches(in: escaped, range: whole(escaped), withTemplate: #"\\*"#)
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: escaped, options: options) else { return [Run(block)] }
        var runs = prefix.isEmpty ? [] : [Run(prefix)]
        for run in parsed.runs {
            let inline = run.inlinePresentationIntent ?? []
            var style: EmphasisStyle = []
            if inline.contains(.stronglyEmphasized) { style.insert(.bold) }
            if inline.contains(.emphasized) { style.insert(.italic) }
            runs.append(Run(String(parsed[run.range].characters), style))
        }
        return merged(runs)
    }

    // MARK: Writing

    /// The text with its emphasis as marks, as it's saved.
    package static func write(_ runs: [Run]) -> String {
        let runs = merged(runs)
        guard runs.contains(where: { !$0.style.isEmpty }) else { return runs.map(\.text).joined() }
        let text = runs.map(\.text).joined()
        var output = ""
        var remaining = runs[...]
        for block in blocks(of: text) {
            // The part of the runs that makes up this block.
            var needed = (block as NSString).length
            var part: [Run] = []
            while needed > 0, let run = remaining.first {
                let string = run.text as NSString
                if string.length <= needed {
                    part.append(run)
                    remaining.removeFirst()
                    needed -= string.length
                } else {
                    part.append(Run(string.substring(to: needed), run.style))
                    remaining[remaining.startIndex].text = string.substring(from: needed)
                    needed = 0
                }
            }
            output += part.allSatisfy(\.style.isEmpty) ? block : write(block: part, prefix: prefixLength(block))
        }
        return output
    }

    /// An asterisk that's only an asterisk can pair up with a mark near it when it's read again.
    /// Where that would change what's emphasized, the block's asterisks are written as `\*`.
    private static func write(block: [Run], prefix: Int) -> String {
        let written = compose(block: block, prefix: prefix, escaping: false)
        guard String(block.map(\.text).joined().dropFirst(prefix)).contains(where: { $0 == "*" || $0 == "\\" }) else { return written }
        func readsBack(_ text: String) -> Bool {
            letters(parse(block: text, escapes: true)).elementsEqual(letters(block, skipping: prefix), by: ==)
        }
        if readsBack(written) { return written }
        let escaped = compose(block: block, prefix: prefix, escaping: true)
        return readsBack(escaped) ? escaped : written
    }

    /// Each character and its style, but for space, whose style doesn't show, and the style of a
    /// line's marker, which isn't kept.
    private static func letters(_ runs: [Run], skipping prefix: Int = 0) -> [(Character, EmphasisStyle)] {
        var index = 0
        return runs.flatMap { run in
            run.text.compactMap { character in
                index += 1
                return character.isWhitespace ? nil : (character, index <= prefix ? [] : run.style)
            }
        }
    }

    private static func compose(block: [Run], prefix: Int, escaping: Bool) -> String {
        var pieces = pieces(of: block, prefix: prefix)
        // Marks can't touch blank space on their inside, so space belongs to the emphasis only
        // when the words on both sides do.
        for index in pieces.indices where pieces[index].isBlank {
            let before = index > 0 ? pieces[index - 1].run.style : []
            let after = index + 1 < pieces.count ? pieces[index + 1].run.style : []
            pieces[index].run.style.formIntersection(before.intersection(after))
        }
        let runs = merged(pieces.map(\.run))

        /// How many runs from `index` on keep `style`.
        func length(of style: EmphasisStyle, from index: Int) -> Int {
            runs[index...].prefix { $0.style.isSuperset(of: style) }.count
        }

        var output = "", open: [EmphasisStyle] = []
        func add(_ mark: String) {
            // A backslash right before a mark would undo it, unless it's doubled.
            if escaping { output += String(output.reversed().prefix { $0 == "\\" }) }
            output += mark
        }
        func close(_ style: EmphasisStyle) {
            guard let depth = open.firstIndex(of: style) else { return }
            // A mark can't close after a space.
            let space = String(output.reversed().prefix(while: \.isWhitespace).reversed())
            output.removeLast(space.count)
            if escaping, open.count > depth { add("") }
            while open.count > depth { output += open.removeLast().mark }
            output += space
        }
        for (index, run) in runs.enumerated() {
            for style in [EmphasisStyle.bold, .italic] where !run.style.contains(style) { close(style) }
            // Marks nest, so if the one already open ends before the one about to open does,
            // it closes here and opens again inside.
            if open.count == 1, run.style == [.bold, .italic] {
                let other: EmphasisStyle = open[0] == .bold ? .italic : .bold
                if length(of: open[0], from: index) < length(of: other, from: index) { close(open[0]) }
            }
            let opening = [EmphasisStyle.bold, .italic]
                .filter { run.style.contains($0) && !open.contains($0) }
                .sorted { length(of: $0, from: index) > length(of: $1, from: index) }
            if !opening.isEmpty { add(opening.map(\.mark).joined()) }
            open += opening
            // The line's own marker, always first, stays as it is.
            let marker = index == 0 ? String(run.text.prefix(prefix)) : ""
            let words = String(run.text.dropFirst(marker.count))
            output += marker + (escaping ? asterisk.stringByReplacingMatches(
                in: words, range: whole(words), withTemplate: #"$1$1\\*"#) : words)
        }
        for style in open.reversed() { close(style) }
        return output
    }

    private struct Piece {
        var run: Run
        var isBlank: Bool
    }

    /// The runs, with the space at their ends in pieces of its own, and no emphasis on the
    /// block's list marker, heading marks or indent.
    private static func pieces(of runs: [Run], prefix: Int) -> [Piece] {
        var pieces: [Piece] = [], prefix = prefix
        for run in runs {
            var text = run.text[...]
            if prefix > 0 {
                let marker = text.prefix(prefix)
                prefix -= marker.count
                pieces.append(Piece(run: Run(String(marker)), isBlank: false))
                text = text.dropFirst(marker.count)
            }
            let leading = text.prefix(while: \.isWhitespace)
            text = text.dropFirst(leading.count)
            let trailing = text.reversed().prefix(while: \.isWhitespace).count
            for (part, isBlank) in [(leading, true), (text.dropLast(trailing), false), (text.suffix(trailing), true)] where !part.isEmpty {
                if isBlank, let last = pieces.last, last.isBlank {
                    // Space styled two ways counts as styled only where both agree.
                    pieces[pieces.count - 1].run.text += part
                    pieces[pieces.count - 1].run.style.formIntersection(run.style)
                } else {
                    pieces.append(Piece(run: Run(String(part), run.style), isBlank: isBlank))
                }
            }
        }
        return pieces
    }

    // MARK: Typing marks by hand

    /// A pair of marks just completed by typing its last `*`.
    package struct Typed: Equatable {
        package var opening: NSRange
        package var words: NSRange
        package var closing: NSRange
        package var style: EmphasisStyle
    }

    /// The pair of marks that ends at `end`, if the `*` before it finished one on its line.
    package static func typedMarks(in text: NSString, endingAt end: Int) -> Typed? {
        let star = unichar(42)
        let blank = CharacterSet.whitespacesAndNewlines
        func isBlank(_ index: Int) -> Bool { UnicodeScalar(text.character(at: index)).map(blank.contains) ?? false }
        func isDigit(_ index: Int) -> Bool { index >= 0 && index < text.length && (48...57).contains(text.character(at: index)) }

        var start = end
        while start > 0, text.character(at: start - 1) == star { start -= 1 }
        let count = end - start
        guard (1...3).contains(count), start > 0, !isBlank(start - 1) else { return nil }
        // Between other marks and words, it isn't finished yet.
        if end < text.length, text.character(at: end) == star { return nil }

        let line = text.lineRange(for: NSRange(location: start, length: 0)).location
        var opener = start - 1
        while opener >= line, text.character(at: opener) != star { opener -= 1 }
        guard opener >= line, opener + 1 < start, !isBlank(opener + 1) else { return nil }
        let words = opener + 1
        while opener > line, text.character(at: opener - 1) == star { opener -= 1 }
        guard words - opener == count else { return nil }
        if count == 1, isDigit(opener - 1), isDigit(words) { return nil }
        let style: EmphasisStyle = count == 1 ? .italic : count == 2 ? .bold : [.bold, .italic]
        return Typed(opening: NSRange(location: opener, length: count),
                     words: NSRange(location: words, length: start - words),
                     closing: NSRange(location: start, length: count), style: style)
    }

    // MARK: Blocks

    /// What starts a line in Markdown without being part of its words: list markers, heading
    /// marks and quote marks.
    private static let linePrefix = try! NSRegularExpression(
        pattern: #"^[ \t]*(?:(?:[-+*]|\d{1,9}[.)]|#{1,6}|>)[ \t]+)+"#)

    /// The length, in characters, of the marker at the start of a block.
    private static func prefixLength(_ block: String) -> Int {
        guard let match = linePrefix.firstMatch(in: block, range: whole(block)),
              let range = Range(match.range, in: block) else { return 0 }
        return block[range].count
    }

    /// Emphasis can run over a line break, as in text wrapped by hand, but not past a blank
    /// line or into the next list item, so each such stretch is read on its own.
    private static func blocks(of text: String) -> [String] {
        var blocks: [String] = [], current = ""
        for line in lines(of: text) {
            let isBlank = line.allSatisfy(\.isWhitespace)
            if !current.isEmpty, isBlank || prefixLength(line) > 0 {
                blocks.append(current)
                current = ""
            }
            if isBlank { blocks.append(line) } else { current += line }
        }
        if !current.isEmpty { blocks.append(current) }
        return blocks
    }

    /// The lines, each with its line break.
    private static func lines(of text: String) -> [String] {
        let string = text as NSString
        var lines: [String] = [], start = 0
        while start < string.length {
            var end = 0
            string.getLineStart(nil, end: &end, contentsEnd: nil, for: NSRange(location: start, length: 0))
            lines.append(string.substring(with: NSRange(location: start, length: end - start)))
            start = end
        }
        return lines
    }

    private static func whole(_ text: String) -> NSRange { NSRange(location: 0, length: (text as NSString).length) }

    private static func merged(_ runs: [Run]) -> [Run] {
        var result: [Run] = []
        for run in runs where !run.text.isEmpty {
            if result.last?.style == run.style { result[result.count - 1].text += run.text } else { result.append(run) }
        }
        return result
    }
}

// MARK: Styled text on the page

extension NSAttributedString {
    package func emphasis(at index: Int) -> EmphasisStyle {
        EmphasisStyle(rawValue: attribute(.fallowEmphasis, at: index, effectiveRange: nil) as? Int ?? 0)
    }

    /// Each stretch of `range` with the same emphasis.
    package func enumerateEmphasis(in range: NSRange, _ body: (EmphasisStyle, NSRange) -> Void) {
        enumerateAttribute(.fallowEmphasis, in: range) { value, range, _ in
            body(EmphasisStyle(rawValue: value as? Int ?? 0), range)
        }
    }

    /// `range` with its emphasis written as marks.
    package func markedText(in range: NSRange) -> String {
        var runs: [MarkedText.Run] = []
        enumerateEmphasis(in: range) { style, range in
            runs.append(MarkedText.Run((string as NSString).substring(with: range), style))
        }
        return MarkedText.write(runs)
    }

    package var markedText: String { markedText(in: NSRange(location: 0, length: length)) }

    /// Whether the words in `range` all have `style`. Space between them doesn't matter.
    package func isEmphasized(_ style: EmphasisStyle, in range: NSRange) -> Bool {
        var all = true, any = false
        enumerateEmphasis(in: range) { found, range in
            let text = (string as NSString).substring(with: range)
            guard !text.allSatisfy(\.isWhitespace) else { return }
            any = true
            if !found.contains(style) { all = false }
        }
        return all && any
    }
}

/// How each kind of emphasis looks on the page: the attributes for its text.
package struct PageStyles {
    private let attributes: [[NSAttributedString.Key: Any]]

    package init(font: (EmphasisStyle) -> PlatformFont, paragraphStyle: NSParagraphStyle, color: PlatformColor) {
        attributes = (0..<4).map { value in
            [.font: font(EmphasisStyle(rawValue: value)), .paragraphStyle: paragraphStyle,
             .foregroundColor: color, .fallowEmphasis: value]
        }
    }

    package subscript(style: EmphasisStyle) -> [NSAttributedString.Key: Any] { attributes[style.rawValue & 3] }

    /// Text as the file has it, styled for the page. `adding` is emphasis it all gets on top.
    package func text(marked: String, adding style: EmphasisStyle = []) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for run in MarkedText.read(marked) {
            output.append(NSAttributedString(string: run.text, attributes: self[run.style.union(style)]))
        }
        return output
    }

    /// Puts the fonts, spacing and color back in line with the emphasis.
    package func restyle(_ text: NSMutableAttributedString, in range: NSRange) {
        guard range.length > 0 else { return }
        var runs: [(EmphasisStyle, NSRange)] = []
        text.enumerateEmphasis(in: range) { runs.append(($0, $1)) }
        text.beginEditing()
        for (style, range) in runs { text.setAttributes(self[style], range: range) }
        text.endEditing()
    }

    /// Adds `style` to `range`, or takes it away.
    package func set(_ style: EmphasisStyle, on: Bool, in text: NSMutableAttributedString, range: NSRange) {
        var runs: [(EmphasisStyle, NSRange)] = []
        text.enumerateEmphasis(in: range) { runs.append((on ? $0.union(style) : $0.subtracting(style), $1)) }
        text.beginEditing()
        for (style, range) in runs { text.setAttributes(self[style], range: range) }
        text.endEditing()
    }
}
