import AppKit

/// Bold and italics are styling on the page and Markdown's marks everywhere else: in the file,
/// and in text copied to apps that take only plain text.
extension WriterTextView {
    @objc func toggleBold(_ sender: Any?) { toggle(.bold) }
    @objc func toggleItalic(_ sender: Any?) { toggle(.italic) }

    /// The text as it's saved, with its emphasis as marks.
    var markedText: String { textStorage?.markedText ?? string }

    /// Replaces the whole page with text from a file.
    func show(marked text: String) {
        letters.finishAll()
        textStorage?.setAttributedString(styles.text(marked: text))
        typingAttributes = styles[[]]
    }

    /// The emphasis of what's typed next.
    var typingStyle: EmphasisStyle {
        get { EmphasisStyle(rawValue: typingAttributes[.fallowEmphasis] as? Int ?? 0) }
        set { typingAttributes = styles[newValue] }
    }

    /// Whether the selection, or what's typed next, already has this emphasis.
    func isOn(_ emphasis: Emphasis) -> Bool {
        let range = selectedRange()
        guard range.length > 0 else { return typingStyle.contains(emphasis.style) }
        return textStorage?.isEmphasized(emphasis.style, in: range) ?? false
    }

    private func toggle(_ emphasis: Emphasis) {
        guard isEditable, let storage = textStorage, !hasMarkedText() else { return }
        let range = selectedRange()
        let on = !isOn(emphasis)
        // With nothing selected, it changes what's typed next.
        guard range.length > 0 else {
            typingStyle = on ? typingStyle.union(emphasis.style) : typingStyle.subtracting(emphasis.style)
            return
        }
        letters.finishAll()
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        styles.set(emphasis.style, on: on, in: storage, range: range)
        didChangeText()
        typingStyle = storage.emphasis(at: range.location)
        undoManager?.setActionName(emphasis.title)
    }

    /// Turns marks into emphasis as the last `*` of a pair is typed. Undo brings the marks back.
    func styleTypedMarks() {
        guard let storage = textStorage, selectedRange().length == 0,
              let typed = MarkedText.typedMarks(in: storage.string as NSString, endingAt: selectedRange().location)
        else { return }
        letters.finishAll()
        // What follows is as it was before the marks.
        let after = storage.emphasis(at: typed.opening.location)
        let words = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: typed.words))
        styles.set(typed.style, on: true, in: words, range: NSRange(location: 0, length: words.length))
        breakUndoCoalescing()
        replace(NSUnionRange(typed.opening, typed.closing), with: words)
        typingStyle = after
    }

    /// One edit, and one step to undo.
    @discardableResult
    private func replace(_ range: NSRange, with text: NSAttributedString) -> Bool {
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: text.string) else { return false }
        storage.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + text.length, length: 0))
        return true
    }

    // MARK: Copy and paste

    /// AppKit's older name for plain text, which its own paste still asks by.
    private static let olderString = NSPasteboard.PasteboardType("NSStringPboardType")
    private static let richTypes: [NSPasteboard.PasteboardType] = [
        .rtf, .rtfd, NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type"),
        NSPasteboard.PasteboardType("NeXT RTFD pasteboard type"),
    ]

    /// Fonts, colors and pictures from other apps stay out: the page takes the words. Rich text
    /// is here for the rare app that offers nothing plainer, and only its words are read.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let links = ["public.url", "Apple URL pasteboard type", "NSFilenamesPboardType"].map { NSPasteboard.PasteboardType($0) }
        return [.string, Self.olderString] + links + Self.richTypes
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let hasEmphasis = selectedRanges.contains { value in
            var found = false
            textStorage?.enumerateEmphasis(in: value.rangeValue) { style, _ in if !style.isEmpty { found = true } }
            return found
        }
        return hasEmphasis ? [.rtf, .string] : [.string]
    }

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let storage = textStorage, type == .string || type == Self.olderString || type == .rtf else {
            return super.writeSelection(to: pboard, type: type)
        }
        let text = selectedRanges.map { storage.markedText(in: $0.rangeValue) }.joined(separator: "\n")
        if type != .rtf { return pboard.setString(text, forType: .string) }
        let exporter = Exporter(settings: .shared)
        guard let data = try? exporter.richText(exporter.typeset(text, markdown: false)) else { return false }
        return pboard.setData(data, forType: .rtf)
    }

    /// Pasted marks become emphasis, as they would when the file is next opened.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        var text: String?
        if type == .string || type == Self.olderString {
            text = pboard.string(forType: .string)
            // Without marks, AppKit's own paste does better: it minds the spaces around words.
            if text?.contains("*") != true { text = nil }
        } else if Self.richTypes.contains(type) {
            text = (pboard.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString)?.string
            if text == nil { return false }
        }
        guard let text else {
            guard super.readSelection(from: pboard, type: type) else { return false }
            // A pasted link comes with a link's looks.
            restyle()
            return true
        }
        let range = rangeForUserTextChange
        guard range.location != NSNotFound else { return false }
        return replace(range, with: styles.text(marked: text, adding: typingStyle))
    }
}
