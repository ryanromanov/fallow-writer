/// The Bold and Italic commands. On the page they're real styling; `MarkedText` writes them to the
/// file as Markdown's `**bold**` and `*italic*`.
package enum Emphasis {
    case bold, italic

    package var style: EmphasisStyle { self == .bold ? .bold : .italic }
    package var title: String { self == .bold ? "Bold" : "Italic" }
}
