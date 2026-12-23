#if os(iOS)
import UIKit
import Testing
@testable import FallowTouch

/// Bold and italic are styling on the page and marks in the file, as on the Mac, and underline is off.
@Suite @MainActor struct WriterTextViewTests {
    func textView(_ text: String, selecting range: NSRange) -> (WriterTextView, UIWindow) {
        let view = WriterTextView()
        let window = onScreen(view)
        view.show(marked: text)
        view.selectedRange = range
        return (view, window)
    }

    func traits(_ view: WriterTextView, _ words: String) -> UIFontDescriptor.SymbolicTraits {
        let index = (view.text as NSString).range(of: words).location
        let font = view.textStorage.attribute(.font, at: index, effectiveRange: nil) as? UIFont
        return (font?.fontDescriptor.symbolicTraits ?? []).intersection([.traitBold, .traitItalic])
    }

    @Test func aFileOpensStyledAndSavesTheSame() {
        let (view, window) = textView("a **quiet** *place*, ***truly***", selecting: NSRange(location: 0, length: 0))
        #expect(view.text == "a quiet place, truly")
        #expect(traits(view, "a ") == [])
        #expect(traits(view, "quiet") == .traitBold)
        #expect(traits(view, "place") == .traitItalic)
        #expect(traits(view, "truly") == [.traitBold, .traitItalic])
        #expect(view.markedText == "a **quiet** *place*, ***truly***")
        #expect(view.textLayoutManager != nil)
        _ = window
    }

    @Test func boldStylesTheSelectionAndUndoes() {
        let (view, window) = textView("a quiet place", selecting: NSRange(location: 2, length: 5))
        view.toggleBoldface(nil)
        #expect(view.text == "a quiet place")
        #expect(view.markedText == "a **quiet** place")
        #expect(view.selectedRange == NSRange(location: 2, length: 5))
        view.undoManager?.undo()
        #expect(view.markedText == "a quiet place")
        view.undoManager?.redo()
        #expect(view.markedText == "a **quiet** place")
        view.toggleBoldface(nil)
        #expect(view.markedText == "a quiet place")
        _ = window
    }

    @Test func boldWithNothingSelectedIsForWhatsTypedNext() {
        let (view, window) = textView("", selecting: NSRange(location: 0, length: 0))
        view.insertText("a ")
        view.toggleBoldface(nil)
        for letter in "quiet" { view.insertText(String(letter)) }
        view.toggleBoldface(nil)
        view.insertText(" place")
        #expect(view.markedText == "a **quiet** place")
        #expect(traits(view, "quiet") == .traitBold && traits(view, "place") == [])
        _ = window
    }

    @Test func typingJoinsTheStyleBesideIt() {
        let (view, window) = textView("a **quiet** place\nto", selecting: NSRange(location: 7, length: 0))
        view.insertText("er")
        #expect(view.markedText == "a **quieter** place\nto")
        view.selectedRange = NSRange(location: 2, length: 7)
        view.insertText("loud")
        #expect(view.markedText == "a **loud** place\nto")
        view.selectedRange = NSRange(location: 6, length: 0)
        view.insertText("\u{1F327}")
        view.insertText("!")
        #expect(view.markedText == "a **loud\u{1F327}!** place\nto")
        #expect(traits(view, "!") == .traitBold)
        _ = window
    }

    @Test func undoingADeleteKeepsItsStyling() {
        let (view, window) = textView("a **quiet** place", selecting: NSRange(location: 2, length: 11))
        view.becomeFirstResponder()
        view.deleteBackward()
        #expect(view.markedText == "a ")
        view.undoManager?.undo()
        #expect(view.markedText == "a **quiet** place")
        _ = window
    }

    @Test func typingUndoesAcrossAStyleChange() async throws {
        let (view, window) = textView("", selecting: NSRange(location: 0, length: 0))
        view.becomeFirstResponder()
        view.insertText("a quiet place")
        try await Task.sleep(for: .milliseconds(50))
        view.selectedRange = NSRange(location: 2, length: 5)
        view.toggleItalics(nil)
        try await Task.sleep(for: .milliseconds(50))
        view.selectedRange = NSRange(location: 13, length: 0)
        view.insertText(" to write")
        try await Task.sleep(for: .milliseconds(50))
        #expect(view.markedText == "a *quiet* place to write")
        var seen: [String] = []
        while view.undoManager?.canUndo == true, seen.count < 10 {
            view.undoManager?.undo()
            seen.append(view.markedText)
        }
        #expect(seen == ["a *quiet* place", "a quiet place", ""])
        while view.undoManager?.canRedo == true { view.undoManager?.redo() }
        #expect(view.markedText == "a *quiet* place to write")
        _ = window
    }

    @Test func settingsKeepTheStyling() {
        let (view, window) = textView("a **quiet** place", selecting: NSRange(location: 0, length: 0))
        let settings = freshSettings()
        settings.fontSize += 4
        view.apply(settings)
        #expect(view.markedText == "a **quiet** place")
        #expect(traits(view, "quiet") == .traitBold)
        #expect((view.textStorage.attribute(.font, at: 3, effectiveRange: nil) as? UIFont)?.pointSize == settings.fontSize)
        _ = window
    }

    @Test func copyOffersMarksAndRichText() throws {
        let (view, window) = textView("a **quiet** place", selecting: NSRange(location: 2, length: 5))
        let item = view.pasteboardItem(for: view.selectedRange)
        #expect(item["public.utf8-plain-text"] as? String == "**quiet**")
        let data = try #require(item["public.rtf"] as? Data)
        let rich = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        #expect(rich.string == "quiet")
        #expect((rich.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.fontDescriptor.symbolicTraits.contains(.traitBold) == true)
        _ = window
    }

    /// Through UIKit's own paste, with what a copy or a drag carries: rich text and marks. (Tests
    /// aren't allowed to read the real pasteboard.)
    @Test func copyAndPasteKeepTheStyling() async throws {
        let (view, window) = textView("a **quiet** place ", selecting: NSRange(location: 2, length: 5))
        view.becomeFirstResponder()
        let copied = view.itemProvider(for: view.selectedRange)
        view.selectedRange = NSRange(location: 14, length: 0)
        view.paste(itemProviders: [copied])
        for _ in 0..<100 where view.text.count < 19 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(view.markedText == "a **quiet** place **quiet**")
        _ = window
    }

    /// Through the text view itself, which must not tidy anything up on the way.
    @Test func thePageKeepsEveryFileAsItWas() {
        let (view, window) = textView("", selecting: NSRange(location: 0, length: 0))
        for text in ["a\r\n*b*\r\n\r\n**c**\r\n", "x\u{2028}*y*\u{2029}**z**", "\u{A0}*x*\u{A0}", "*\u{0}*", "  *indented*  \n\n\n",
                     "**é** 🌧️ *日本語* 👨‍👩‍👧", "`*code*` and ``**x**``", "[*link*](http://a.b/*c*)", "tab\t*x*\t", "\n", "\\*x\\* **y**"] {
            view.show(marked: text)
            #expect(view.markedText == text, "\(text.debugDescription)")
        }
        _ = window
    }

    @Test func pastedMarksBecomeStyling() throws {
        let (view, window) = textView("so ", selecting: NSRange(location: 3, length: 0))
        let end = try #require(view.selectedTextRange)
        _ = view.textPasteConfigurationSupporting(view, performPasteOf: NSAttributedString(
            string: "a **quiet** place", attributes: [.font: UIFont.boldSystemFont(ofSize: 40)]), to: end)
        #expect(view.markedText == "so a **quiet** place")
        #expect(traits(view, "place") == [])
        #expect(view.selectedRange == NSRange(location: 16, length: 0))
        view.undoManager?.undo()
        #expect(view.markedText == "so ")
        _ = window
    }

    /// The text view's delegate gets a say, as it does for typing, so edits play and save the same way.
    @Test func emphasisAsksTheDelegate() {
        final class Refuses: NSObject, UITextViewDelegate {
            func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool { false }
        }
        let (view, window) = textView("a quiet place", selecting: NSRange(location: 2, length: 5))
        let delegate = Refuses()
        view.delegate = delegate
        view.toggleBoldface(nil)
        #expect(view.text == "a quiet place")
        _ = window
    }

    @Test func underlineIsOffAndTheRestNeedEditing() {
        let (view, window) = textView("text", selecting: NSRange(location: 0, length: 4))
        #expect(!view.canPerformAction(#selector(UIResponderStandardEditActions.toggleUnderline(_:)), withSender: nil))
        #expect(view.canPerformAction(#selector(UIResponderStandardEditActions.toggleBoldface(_:)), withSender: nil))
        view.isEditable = false
        #expect(!view.canPerformAction(#selector(UIResponderStandardEditActions.toggleBoldface(_:)), withSender: nil))
        _ = window
    }

    /// Without a keyboard attached, the menu over the text is the only way to Bold and Italic.
    @Test func theMenuOverTheTextHasBoldAndItalic() throws {
        let (view, window) = textView("a quiet place", selecting: NSRange(location: 2, length: 5))
        let suggested = [UIMenu(identifier: .standardEdit), UIMenu(identifier: .lookup)]
        func items() -> [UIAction] {
            view.editMenu(adding: suggested).children.compactMap { $0 as? UIMenu }.flatMap(\.children).compactMap { $0 as? UIAction }
        }
        let menu = view.editMenu(adding: suggested)
        #expect(menu.children.count == 3)
        #expect((menu.children.first as? UIMenu)?.identifier == .standardEdit)
        #expect(items().map(\.title) == ["Bold", "Italic"])
        #expect(items().allSatisfy { $0.state == .off })

        try #require(items().last).performWithSender(nil, target: nil)
        #expect(view.markedText == "a *quiet* place")
        #expect(items().map(\.state) == [.off, .on])

        // With nothing selected, it's for what's typed next.
        view.selectedRange = NSRange(location: 13, length: 0)
        try #require(items().first).performWithSender(nil, target: nil)
        view.insertText("s")
        #expect(view.markedText == "a *quiet* place**s**")

        view.isEditable = false
        #expect(items().isEmpty)
        _ = window
    }

    /// The writing screen puts them there.
    @Test func theWritingScreenOffersBoldAndItalic() throws {
        let controller = WriterViewController(settings: freshSettings(), hintDefaults: quietHintDefaults())
        let window = onScreen(controller.view)
        controller.textView.isEditable = true
        let delegate = try #require(controller.textView.delegate)
        let menu = delegate.textView?(controller.textView, editMenuForTextIn: NSRange(location: 0, length: 0), suggestedActions: [])
        let titles = (menu?.children.first as? UIMenu)?.children.map(\.title)
        #expect(titles == ["Bold", "Italic"])
        _ = window
    }

    @Test func noUnderlineButtonShows() {
        let (view, window) = textView("text", selecting: NSRange(location: 0, length: 0))
        view.hideUnderlineButton()
        let shown = view.inputAssistantItem.trailingBarButtonGroups.flatMap(\.barButtonItems).filter { !$0.isHidden }
        #expect(!shown.contains { $0.action.map(NSStringFromSelector)?.contains("Underline") == true })
        _ = window
    }
}
#endif
