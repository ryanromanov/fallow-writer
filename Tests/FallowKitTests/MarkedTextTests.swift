import Foundation
import Testing
@testable import FallowCore

/// Bold and italics between the page, where they're styling, and the file, where they're marks.
@Suite struct MarkedTextTests {
    typealias Run = MarkedText.Run

    @Test func readsMarksAsStyles() {
        #expect(MarkedText.read("a **bold** and *italic* word") == [
            Run("a "), Run("bold", .bold), Run(" and "), Run("italic", .italic), Run(" word"),
        ])
        #expect(MarkedText.read("***both***") == [Run("both", [.bold, .italic])])
        #expect(MarkedText.read("**bold *and both***") == [Run("bold ", .bold), Run("and both", [.bold, .italic])])
        #expect(MarkedText.read("un*believ*able") == [Run("un"), Run("believ", .italic), Run("able")])
    }

    @Test func leavesOtherAsterisksAsTyped() {
        for text in ["2*3*4", "* one\n* two", "a * b * c", "***", "* * *", "**unfinished", "*", "five stars *****", "** a **"] {
            #expect(MarkedText.read(text) == [Run(text)], "\(text)")
        }
    }

    @Test func listsKeepTheirMarkers() {
        #expect(MarkedText.read("* one *two*\n* three") == [Run("* one "), Run("two", .italic), Run("\n* three")])
        // A whole list made bold gets its marks item by item, inside the markers.
        #expect(MarkedText.write([Run("- one\n- two", .bold)]) == "- **one**\n- **two**")
        #expect(MarkedText.write([Run("* one\n* two", .italic)]) == "* *one*\n* *two*")
        #expect(MarkedText.write([Run("# Title", .bold)]) == "# **Title**")
    }

    @Test func emphasisStopsAtBlankLinesButNotAtLineBreaks() {
        #expect(MarkedText.write([Run("one\n\ntwo", .bold)]) == "**one**\n\n**two**")
        #expect(MarkedText.read("*wrapped\nby hand*") == [Run("wrapped\nby hand", .italic)])
    }

    @Test func spaceStaysOutsideTheMarks() {
        #expect(MarkedText.write([Run("a"), Run(" quiet ", .bold), Run("place")]) == "a **quiet** place")
        #expect(MarkedText.write([Run("a "), Run("  ", .bold), Run("b")]) == "a   b")
        #expect(MarkedText.write([Run("one ", .bold), Run("two", .italic)]) == "**one** *two*")
    }

    static let samples = [
        "", "\n", "**a** **b**", "***a** b*", "***a* b**", "**a *b* c**", "*a **b** c*", "*a***b**", "**a***b*",
        "_under_ and __double__", "\\*escaped\\*", "`*code*` and ``**x**``", "[*link*](http://a.b/*c*)", "~~*x*~~",
        "| *a* | **b** |\n|---|---|", "tab\t*x*\t", "  *indented*  \n\n\n", "a\r\n*b*\r\n\r\n**c**\r\n", "*a\n\nb*",
        "****", "**a****b**", "*a**b*", "**\"Hi,\"** she said", "**\"hi\"**there", "&amp; *x* &lt;", "<b>*x*</b>",
        "**é** 🌧️ *日本語* 👨‍👩‍👧", "**「雨」**は", "x\u{2028}*y*\u{2029}**z**", "\u{A0}*x*\u{A0}", "```\n**x**\n```\n*y*",
        "    *four spaces*", "> *quoted*\n> **more**", "1. *a*\n2) **b**", "*a*\n**b**\n***c***", "a*b*c*d*e", "*\u{0}*",
    ]

    /// Whatever a file holds, opening and saving it gives back the same bytes.
    @Test func savingWhatWasOpenedChangesNothing() {
        let samples = Self.samples
        for text in samples { #expect(MarkedText.write(MarkedText.read(text)) == text, "\(text)") }

        var random = SeededRandom(state: 7)
        let parts = ["\\*", "*", "**", "***", "a", "b c", " ", "\n", "\n\n", "- ", "* ", "2", ".", "\"", "\\", "_", "`", "é", "\r\n", "# ", "\t"]
        for _ in 0..<20_000 {
            let text = (0..<Int.random(in: 1...12, using: &random)).map { _ in parts.randomElement(using: &random)! }.joined()
            #expect(MarkedText.write(MarkedText.read(text)) == text, "\(text.debugDescription)")
        }
    }

    /// Any mix of styled words comes back from the file as it was on the page.
    @Test func stylesSurviveSaving() {
        var random = SeededRandom(state: 11)
        let styles: [EmphasisStyle] = [[], .bold, .italic, [.bold, .italic]]
        var failures: [String] = []
        for _ in 0..<5_000 {
            var runs: [Run] = []
            for _ in 0..<Int.random(in: 1...6, using: &random) {
                if !runs.isEmpty { runs.append(Run(" ")) }
                runs.append(Run(["one", "two words", "x", "end."].randomElement(using: &random)!, styles.randomElement(using: &random)!))
            }
            let expected = runs.filter { $0.text != " " }
            let read = MarkedText.read(MarkedText.write(runs))
            // Compared letter by letter, since space between styled words may go either way.
            func letters(_ runs: [Run]) -> [String] {
                runs.flatMap { run in run.text.filter { !$0.isWhitespace }.map { "\($0)\(run.style.rawValue)" } }
            }
            if letters(read) != letters(expected) { failures.append(MarkedText.write(runs)) }
        }
        #expect(failures.isEmpty, "\(failures.count): \(failures.prefix(8))")
    }

    /// Asterisks that are only asterisks don't turn into emphasis beside real emphasis.
    @Test func asterisksBesideEmphasisSurviveSaving() {
        #expect(MarkedText.write([Run("x *y"), Run("z", .italic)]) == #"x \*y*z*"#)
        #expect(MarkedText.read(#"x \*y*z*"#) == [Run("x *y"), Run("z", .italic)])
        // Only where they'd be misread.
        #expect(MarkedText.write([Run("5 * "), Run("six", .bold)]) == "5 * **six**")
        #expect(MarkedText.read(#"\*as typed\*"#) == [Run(#"\*as typed\*"#)])

        var random = SeededRandom(state: 23)
        let styles: [EmphasisStyle] = [[], .bold, .italic, [.bold, .italic]]
        let words = ["*", "**", "a*", "*b", "*c*", "2*3", "\\", "\\*", "_d_", "`e`", "f", "g h", "i."]
        let starts = ["", "", "- ", "* ", "# ", "1. "]
        var failures: [String] = []
        for _ in 0..<5_000 {
            var runs = [Run(starts.randomElement(using: &random)!)]
            for index in 0..<Int.random(in: 1...6, using: &random) {
                if index > 0 { runs.append(Run(" ")) }
                runs.append(Run(words.randomElement(using: &random)!, styles.randomElement(using: &random)!))
            }
            // With no emphasis there's nothing to protect, and the text is saved as typed.
            guard runs.contains(where: { !$0.style.isEmpty }) else { continue }
            // A lone asterisk that starts a line is a bullet, which has no style to keep.
            if runs[1].text == "*" { continue }
            func letters(_ runs: [Run]) -> [String] {
                runs.flatMap { run in run.text.filter { !$0.isWhitespace }.map { "\($0)\(run.style.rawValue)" } }
            }
            let written = MarkedText.write(runs)
            if letters(MarkedText.read(written)) != letters(runs) {
                failures.append("\(runs.map { "\($0.text)|\($0.style.rawValue)" }) → \(written)")
            }
        }
        #expect(failures.isEmpty, "\(failures.count): \(failures.prefix(12).joined(separator: "\n"))")
    }

    @Test func stylesThatTouchSurviveSaving() {
        let styles: [EmphasisStyle] = [[], .bold, .italic, [.bold, .italic]]
        var failures: [String] = []
        for a in styles { for b in styles { for c in styles {
            let runs = [Run("one", a), Run("two", b), Run("three", c)]
            let written = MarkedText.write(runs)
            var expected: [Run] = []
            for run in runs {
                if expected.last?.style == run.style { expected[expected.count - 1].text += run.text } else { expected.append(run) }
            }
            if MarkedText.read(written) != expected { failures.append("\(a.rawValue)\(b.rawValue)\(c.rawValue)") }
        } } }
        // Markdown can't tell these apart: three styles inside one word, one of them bold
        // italic. The words are safe, but they'd open with their marks showing.
        #expect(Set(failures).isSubset(of: ["123", "132", "213", "231", "313", "323"]), "\(failures)")
    }

    @Test func marksTypedByHand() {
        func typed(_ text: String) -> String? {
            let text = text as NSString
            return MarkedText.typedMarks(in: text, endingAt: text.length).map { "\($0.style.rawValue):" + text.substring(with: $0.words) }
        }
        #expect(typed("a *quiet*") == "2:quiet")
        #expect(typed("a **quiet place**") == "1:quiet place")
        #expect(typed("***both***") == "3:both")
        #expect(typed("* item *one*") == "2:one")
        // Not finished, or not emphasis.
        for text in ["*", "**", "****", "**bold*", "a * b*", "2*3*", "*a *", "*a\nb*", "* item*", "word*"] {
            #expect(typed(text) == nil, "\(text)")
        }
    }
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }
}
