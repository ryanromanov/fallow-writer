import AppKit

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

/// Colors for text and chrome, chosen to sit on the soil-toned backgrounds.
enum Palette {
    static let text = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.86, green: 0.83, blue: 0.78, alpha: 1)
            : NSColor(srgbRed: 0.21, green: 0.19, blue: 0.16, alpha: 1)
    }
    static let secondary = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.86, green: 0.83, blue: 0.78, alpha: 0.45)
            : NSColor(srgbRed: 0.21, green: 0.19, blue: 0.16, alpha: 0.45)
    }
    /// Words set on a fill of `text`, like the Unlock button's: paper on ink. A fixed color, not
    /// the window's background, which a popover's vibrancy turns the same as the ink.
    static let onText = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.13, green: 0.12, blue: 0.10, alpha: 1)
            : NSColor(srgbRed: 0.97, green: 0.95, blue: 0.91, alpha: 1)
    }
    /// A loamy brown for the insertion point.
    static let caret = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.80, green: 0.56, blue: 0.38, alpha: 1)
            : NSColor(srgbRed: 0.60, green: 0.36, blue: 0.21, alpha: 1)
    }
    static let selection = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.80, green: 0.56, blue: 0.38, alpha: 0.28)
            : NSColor(srgbRed: 0.60, green: 0.36, blue: 0.21, alpha: 0.18)
    }
}
