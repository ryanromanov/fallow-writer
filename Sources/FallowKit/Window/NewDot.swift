import AppKit

/// The small copper dot that marks something new: a new pack's tab, and the sound button while
/// a new pack waits in the panel (D66).
final class NewDot: NSView {
    static let diameter: CGFloat = 4.5

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.diameter, height: Self.diameter) }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Palette.caret.cgColor
        layer?.cornerRadius = bounds.width / 2
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.width / 2
    }
}
