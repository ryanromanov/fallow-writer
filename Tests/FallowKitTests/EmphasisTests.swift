import AppKit
import Testing
@testable import FallowCore
@testable import FallowKit

/// Bold and italics on the Mac's page: styling to look at, marks in the file.
@Suite @MainActor struct EmphasisTests {
    /// A test window has no document to give it an undo manager.
    final class UndoKeeper: NSObject, NSWindowDelegate {
        let manager: UndoManager = {
            // Grouped by hand: a test has no event loop to close each group.
            let manager = UndoManager()
            manager.groupsByEvent = false
            return manager
        }()
        func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { manager }
    }

    @MainActor final class Page {
        let window: NSWindow
        let view: WriterTextView
        let undo = UndoKeeper()

        init(_ marked: String = "") {
            let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            view = WriterTextView.make(in: scrollView)
            scrollView.documentView = view
            window = NSWindow(contentRect: scrollView.frame, styleMask: [.titled], backing: .buffered, defer: true)
            window.contentView = scrollView
            window.delegate = undo
            view.letters.watch(undo.manager)
            view.show(marked: marked)
        }

        /// One event: what it changes is one step to undo.
        func event(_ body: () -> Void) {
            undo.manager.beginUndoGrouping()
            body()
            undo.manager.endUndoGrouping()
        }

        func type(_ text: String) {
            for letter in text {
                event { view.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)) }
            }
        }

        func select(_ words: String) { view.setSelectedRange((view.string as NSString).range(of: words)) }

        func traits(of words: String) -> NSFontDescriptor.SymbolicTraits {
            let index = (view.string as NSString).range(of: words).location
            let font = view.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
            return (font?.fontDescriptor.symbolicTraits ?? []).intersection([.bold, .italic])
        }
    }

    @Test func aFileOpensStyledAndSavesTheSame() {
        let page = Page("a **quiet** *place*, ***truly***")
        #expect(page.view.string == "a quiet place, truly")
        #expect(page.traits(of: "a ") == [])
        #expect(page.traits(of: "quiet") == .bold)
        #expect(page.traits(of: "place") == .italic)
        #expect(page.traits(of: "truly") == [.bold, .italic])
        #expect(page.view.markedText == "a **quiet** *place*, ***truly***")
    }

    /// Through the text view itself, which must not tidy anything up on the way.
    @Test func thePageKeepsEveryFileAsItWas() {
        let page = Page()
        for text in MarkedTextTests.samples {
            page.view.show(marked: text)
            #expect(page.view.markedText == text, "\(text.debugDescription)")
        }
    }

    @Test func boldStylesTheSelectionAndUndoes() {
        let page = Page("a quiet place")
        page.select("quiet")
        page.event { page.view.toggleBold(nil) }
        #expect(page.view.string == "a quiet place")
        #expect(page.view.markedText == "a **quiet** place")
        #expect(page.view.selectedRange() == NSRange(location: 2, length: 5))
        #expect(page.undo.manager.undoActionName == "Bold")
        #expect(page.view.isOn(.bold) && !page.view.isOn(.italic))
        page.event { page.view.toggleItalic(nil) }
        #expect(page.view.markedText == "a ***quiet*** place")
        page.undo.manager.undo()
        #expect(page.view.markedText == "a **quiet** place")
        page.undo.manager.undo()
        #expect(page.view.markedText == "a quiet place")
        page.undo.manager.redo()
        #expect(page.view.markedText == "a **quiet** place")
        #expect(page.traits(of: "quiet") == .bold)
        page.event { page.view.toggleBold(nil) }
        #expect(page.view.markedText == "a quiet place")
    }

    @Test func boldWithNothingSelectedIsForWhatsTypedNext() {
        let page = Page()
        page.type("a ")
        page.view.toggleBold(nil)
        page.type("quiet")
        page.view.toggleBold(nil)
        page.type(" place")
        #expect(page.view.markedText == "a **quiet** place")
        #expect(page.traits(of: "quiet") == .bold && page.traits(of: "place") == [])
    }

    @Test func marksTypedByHandBecomeStyling() {
        let page = Page()
        page.type("a **quiet** *place* to")
        #expect(page.view.string == "a quiet place to")
        #expect(page.view.markedText == "a **quiet** *place* to")
        #expect(page.traits(of: " to") == [])
    }

    @Test func undoBringsTypedMarksBack() {
        let page = Page()
        page.type("a *quiet*")
        #expect(page.view.string == "a quiet")
        page.undo.manager.undo()
        #expect(page.view.string.contains("*quiet"), "\(page.view.string)")
        #expect(page.traits(of: "quiet") == [])
    }

    @Test func undoingADeleteKeepsItsStyling() {
        let page = Page("a **quiet** place")
        page.select("quiet place")
        page.event { page.view.deleteBackward(nil) }
        #expect(page.view.markedText == "a ")
        page.undo.manager.undo()
        #expect(page.view.markedText == "a **quiet** place")
        #expect(page.traits(of: "quiet") == .bold)
    }

    @Test func newSettingsKeepStylingEvenThroughUndo() throws {
        let name = "FallowTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = WriterSettings(defaults: defaults)
        let page = Page("a **quiet** place")
        page.view.apply(settings)
        page.select("quiet")
        page.event { page.view.deleteBackward(nil) }
        settings.fontSize += 4
        page.view.apply(settings)
        page.undo.manager.undo()
        #expect(page.view.markedText == "a **quiet** place")
        for word in ["a ", "quiet", "place"] {
            let index = (page.view.string as NSString).range(of: word).location
            let font = page.view.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
            #expect(font?.pointSize == settings.fontSize)
        }
    }

    @Test func copyGivesMarksAndRichTextAndPasteReadsThem() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("FallowTests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let page = Page("a **quiet** place")
        page.select("quiet place")
        #expect(page.view.writeSelection(to: board, types: page.view.writablePasteboardTypes))
        #expect(board.string(forType: .string) == "**quiet** place")
        let data = try #require(board.data(forType: .rtf))
        let rich = try #require(NSAttributedString(rtf: data, documentAttributes: nil))
        #expect(rich.string == "quiet place")
        #expect((rich.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) == true)

        let other = Page("so: ")
        other.view.setSelectedRange(NSRange(location: 4, length: 0))
        other.event { #expect(other.view.readSelection(from: board)) }
        #expect(other.view.string == "so: quiet place")
        #expect(other.view.markedText == "so: **quiet** place")
        other.undo.manager.undo()
        #expect(other.view.markedText == "so: ")

        // Unstyled text goes out as plain text only, to take on the look of wherever it lands.
        page.select("place")
        #expect(page.view.writablePasteboardTypes == [.string])
    }

    @Test func richTextFromOtherAppsArrivesPlain() {
        let board = NSPasteboard(name: NSPasteboard.Name("FallowTests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let loud = NSAttributedString(string: "loud", attributes: [.font: NSFont.boldSystemFont(ofSize: 40), .foregroundColor: NSColor.red])
        let rich = loud.rtf(from: NSRange(location: 0, length: 4), documentAttributes: [:])
        // As most apps offer it, and with nothing plainer beside it.
        for withPlain in [true, false] {
            board.clearContents()
            board.setData(rich, forType: .rtf)
            if withPlain { board.setString("loud", forType: .string) }
            let page = Page("so ")
            page.view.setSelectedRange(NSRange(location: 3, length: 0))
            page.event { #expect(page.view.readSelection(from: board)) }
            #expect(page.view.markedText == "so loud")
            #expect(page.traits(of: "loud") == [])
            let color = page.view.textStorage?.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor
            #expect(color == Palette.text)
        }
        for kind in [NSPasteboard.PasteboardType.color, .font, .html] {
            #expect(!Page().view.readablePasteboardTypes.contains(kind))
        }
    }

    @Test func boldLettersAnimateAndStayBold() {
        let page = Page()
        page.view.animatesTyping = { true }
        page.view.reducesMotion = { false }
        page.view.toggleBold(nil)
        page.type("quiet")
        page.view.letters.finishAll()
        #expect(page.view.markedText == "**quiet**")
        #expect(page.traits(of: "quiet") == .bold)
        #expect(page.view.letters.hiddenRanges().isEmpty)
    }
}
