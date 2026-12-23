#if os(iOS)
import UIKit
import UniformTypeIdentifiers

/// The writing surface. Bold and italic (⌘B and ⌘I, and the menu over the text) are real
/// styling on the page and Markdown's marks in the file, as on the Mac; the other text styles are off.
final class WriterTextView: UITextView, UITextPasteDelegate, UITextDragDelegate {
    /// How plain, bold and italic text look, from the settings.
    private(set) lazy var styles = WriterSettings.shared.pageStyles

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        pasteDelegate = self
        textDragDelegate = self
        // Its rewrites would otherwise bring styling of their own, which the file wouldn't keep.
        if #available(iOS 18, *) { allowedWritingToolsResultOptions = .plainText }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func toggleBoldface(_ sender: Any?) { toggle(.bold) }
    override func toggleItalics(_ sender: Any?) { toggle(.italic) }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(toggleBoldface(_:)), #selector(toggleItalics(_:)): return isEditable
        case #selector(toggleUnderline(_:)): return false
        default: return super.canPerformAction(action, withSender: sender)
        }
    }

    /// Hides the Underline button in the iPad shortcut bar, where it would sit disabled beside
    /// Bold and Italic. The buttons belong to the system, which won't let them be regrouped, and
    /// have no public names, so it's found by its action.
    func hideUnderlineButton() {
        for group in inputAssistantItem.trailingBarButtonGroups {
            for button in group.barButtonItems where button.action.map(NSStringFromSelector)?.contains("Underline") == true {
                button.isHidden = true
            }
        }
    }

    // MARK: The page and the file

    /// The text as it's saved, with bold and italics as marks.
    var markedText: String { textStorage.markedText }

    /// Replaces the whole page with text from a file.
    func show(marked text: String) {
        attributedText = styles.text(marked: text)
        restyle()
        typingStyle = []
    }

    /// Applies the settings to all the text and to what's typed next, keeping bold and italics.
    func apply(_ settings: WriterSettings) {
        styles = settings.pageStyles
        let typing = typingStyle, selection = selectedRange
        restyle()
        selectedRange = selection
        typingStyle = typing
    }

    /// Puts all the text back in the page's styles. An undone edit can bring back text in the
    /// font and size from before a settings change.
    func restyle() {
        styles.restyle(textStorage, in: NSRange(location: 0, length: textStorage.length))
    }

    /// The emphasis chosen for what's typed next, and where. It lasts until the insertion point
    /// moves or the text changes.
    private var chosen: (style: EmphasisStyle, selection: NSRange, length: Int)?

    /// The emphasis of what's typed next: what was chosen for it, or else that of the text it
    /// joins. UITextView's own typing attributes lose track of it after each letter.
    var typingStyle: EmphasisStyle {
        get {
            let selection = selectedRange, length = textStorage.length
            if let chosen, chosen.selection == selection, chosen.length == length { return chosen.style }
            guard length > 0 else { return [] }
            let text = textStorage.string as NSString
            let start = min(selection.location, length)
            func startsLine(_ index: Int) -> Bool {
                index == 0 || UnicodeScalar(text.character(at: index - 1)).map(CharacterSet.newlines.contains) ?? false
            }
            // Replacing a selection, or at the start of a line, it joins what follows.
            let joinsNext = start < length && (selection.length > 0 || startsLine(start) && !startsLine(start + 1))
            return textStorage.emphasis(at: joinsNext ? start : max(0, start - 1))
        }
        set {
            chosen = (newValue, selectedRange, textStorage.length)
            super.typingAttributes = styles[newValue]
        }
    }

    /// New text takes only the emphasis, not the font the system chose for a character like an emoji.
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { styles[typingStyle] }
        set { super.typingAttributes = newValue }
    }

    /// UITextView inserts with attributes it keeps to itself and resets after every letter, so
    /// they're set again before each edit.
    func prepareToInsert() {
        guard markedTextRange == nil else { return }
        super.typingAttributes = styles[typingStyle]
    }

    override func insertText(_ text: String) {
        prepareToInsert()
        super.insertText(text)
    }

    // MARK: Bold and italic

    /// Whether the selection, or what's typed next, already has this emphasis.
    func isOn(_ emphasis: Emphasis) -> Bool {
        guard selectedRange.length > 0 else { return typingStyle.contains(emphasis.style) }
        return textStorage.isEmphasized(emphasis.style, in: selectedRange)
    }

    private func toggle(_ emphasis: Emphasis) {
        guard isEditable, markedTextRange == nil else { return }
        let range = selectedRange, on = !isOn(emphasis)
        // With nothing selected, it changes what's typed next.
        guard range.length > 0 else {
            typingStyle = on ? typingStyle.union(emphasis.style) : typingStyle.subtracting(emphasis.style)
            return
        }
        let text = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: range))
        styles.set(emphasis.style, on: on, in: text, range: NSRange(location: 0, length: text.length))
        guard replace(range, with: text, selecting: range) else { return }
        undoManager?.setActionName(emphasis.title)
    }

    /// The menu over the text, with Bold and Italic after Cut, Copy and Paste. The system adds its
    /// own only to text views that take every kind of formatting. With nothing selected, they're
    /// for what's typed next.
    func editMenu(adding suggested: [UIMenuElement]) -> UIMenu {
        guard isEditable, markedTextRange == nil else { return UIMenu(children: suggested) }
        let items = [(Emphasis.bold, "bold"), (.italic, "italic")].map { emphasis, symbol in
            UIAction(title: emphasis.title, image: UIImage(systemName: symbol), state: isOn(emphasis) ? .on : .off) { [weak self] _ in
                self?.toggle(emphasis)
            }
        }
        var children = suggested
        let edit = children.firstIndex { ($0 as? UIMenu)?.identifier == .standardEdit }
        children.insert(UIMenu(options: .displayInline, children: items), at: edit.map { $0 + 1 } ?? 0)
        return UIMenu(children: children)
    }

    /// Turns marks into emphasis as the last `*` of a pair is typed. Undo brings the marks back.
    func styleTypedMarks() {
        guard selectedRange.length == 0, markedTextRange == nil,
              let typed = MarkedText.typedMarks(in: textStorage.string as NSString, endingAt: selectedRange.location)
        else { return }
        // What follows is as it was before the marks.
        let after = textStorage.emphasis(at: typed.opening.location)
        let words = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: typed.words))
        styles.set(typed.style, on: true, in: words, range: NSRange(location: 0, length: words.length))
        swap(NSUnionRange(typed.opening, typed.closing), for: words,
             selecting: NSRange(location: typed.opening.location + words.length, length: 0))
        typingStyle = after
    }

    /// One edit, if the delegate allows it, and one step to undo.
    @discardableResult
    private func replace(_ range: NSRange, with text: NSAttributedString, selecting selection: NSRange) -> Bool {
        guard delegate?.textView?(self, shouldChangeTextIn: range, replacementText: text.string) ?? true else { return false }
        swap(range, for: text, selecting: selection)
        return true
    }

    /// UITextView's own editing calls take only plain text, so styled edits keep their own undo.
    private func swap(_ range: NSRange, for text: NSAttributedString, selecting selection: NSRange) {
        let old = textStorage.attributedSubstring(from: range), oldSelection = selectedRange
        undoManager?.registerUndo(withTarget: self) { view in
            view.swap(NSRange(location: range.location, length: text.length), for: old, selecting: oldSelection)
        }
        inputDelegate?.textWillChange(self)
        textStorage.replaceCharacters(in: range, with: text)
        inputDelegate?.textDidChange(self)
        selectedRange = selection
        delegate?.textViewDidChange?(self)
    }

    // MARK: Copy and paste

    override func copy(_ sender: Any?) {
        guard selectedRange.length > 0 else { return super.copy(sender) }
        var hasEmphasis = false
        textStorage.enumerateEmphasis(in: selectedRange) { style, _ in if !style.isEmpty { hasEmphasis = true } }
        guard hasEmphasis else { return super.copy(sender) }
        UIPasteboard.general.setItems([pasteboardItem(for: selectedRange)])
    }

    override func cut(_ sender: Any?) {
        let range = selectedRange
        guard range.length > 0, isEditable else { return super.cut(sender) }
        copy(sender)
        replace(range, with: NSAttributedString(), selecting: NSRange(location: range.location, length: 0))
    }

    /// Real bold and italics for apps that take rich text, and marks for the rest.
    func pasteboardItem(for range: NSRange) -> [String: Any] {
        let marked = textStorage.markedText(in: range)
        var item: [String: Any] = [UTType.utf8PlainText.identifier: marked]
        let rich = Typesetter(settings: .shared).typeset(marked, markdown: false)
        if let data = try? rich.data(from: NSRange(location: 0, length: rich.length),
                                     documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
            item[UTType.rtf.identifier] = data
        }
        return item
    }

    /// Text dragged out carries what a copy would.
    func textDraggableView(_ view: UIView & UITextDraggable, itemsForDrag request: UITextDragRequest) -> [UIDragItem] {
        let range = NSRange(location: offset(from: beginningOfDocument, to: request.dragRange.start),
                            length: offset(from: request.dragRange.start, to: request.dragRange.end))
        return [UIDragItem(itemProvider: itemProvider(for: range))]
    }

    func itemProvider(for range: NSRange) -> NSItemProvider {
        let provider = NSItemProvider()
        let item = pasteboardItem(for: range)
        // The richest first, which is how a provider ranks them.
        for type in [UTType.rtf, .utf8PlainText] {
            guard let data = item[type.identifier] as? Data ?? (item[type.identifier] as? String).map({ Data($0.utf8) }) else { continue }
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { done in
                done(data, nil)
                return nil
            }
        }
        return provider
    }

    /// Takes the plain text, where the marks are, over any rich text beside it.
    func textPasteConfigurationSupporting(_ supporting: UITextPasteConfigurationSupporting, transform item: UITextPasteItem) {
        let plain = UTType.utf8PlainText.identifier
        guard item.itemProvider.hasItemConformingToTypeIdentifier(plain) else { return item.setDefaultResult() }
        item.itemProvider.loadDataRepresentation(forTypeIdentifier: plain) { data, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) }
            DispatchQueue.main.async {
                if let text { item.setResult(string: text) } else { item.setDefaultResult() }
            }
        }
    }

    /// Pasted and dropped marks become emphasis, as they would when the file is next opened. Any
    /// styling from other apps stays out.
    func textPasteConfigurationSupporting(_ supporting: UITextPasteConfigurationSupporting,
                                          performPasteOf text: NSAttributedString, to textRange: UITextRange) -> UITextRange {
        let range = NSRange(location: offset(from: beginningOfDocument, to: textRange.start),
                            length: offset(from: textRange.start, to: textRange.end))
        let pasted = styles.text(marked: text.string, adding: typingStyle)
        guard replace(range, with: pasted, selecting: NSRange(location: range.location + pasted.length, length: 0)),
              let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: pasted.length),
              let result = self.textRange(from: start, to: end)
        else { return textRange }
        return result
    }
}
#endif
