#if os(iOS)
import SwiftUI
import UIKit

/// One thing worth knowing about Fallow that nothing on the screen says.
struct Tip: Equatable {
    let title: String
    let text: String
}

enum Tips {
    /// The tips, in the order they're shown. `device` is "iPhone" or "iPad", and `inICloud` is
    /// whether documents are being saved in iCloud Drive or only on the device.
    static func all(device: String, inICloud: Bool) -> [Tip] {
        let place = inICloud
            ? "They’re in iCloud Drive › Fallow, which the Files app shows."
            : "They’re in the Files app, under On My \(device) › Fallow."
        return [
            Tip(title: "Saving",
                text: "Fallow saves as you write: a moment after you stop typing, and whenever you leave the app."),
            Tip(title: "Your documents", text: place),
            Tip(title: "Scenes and sounds",
                text: "Swipe with two fingers. Left or right changes the scene; up or down changes the ambient sound."),
            Tip(title: "Keyboard clicks",
                text: "Fallow plays its own keystroke sounds. To turn off the keyboard’s clicks, go to Settings › Sounds & Haptics › Keyboard Feedback. The Silent switch mutes Fallow."),
            Tip(title: "With a keyboard",
                text: "⌘N new document, ⌘O open, ⌘P print. Hold Control and ⌘, then press the arrow keys to change scene and sound, or S for the Scene and Sound panel."),
        ]
    }

    /// "iPhone" or "iPad", for the wording that names the device.
    @MainActor static var deviceName: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }
}

/// The tips as a quiet page of small headings and short paragraphs, in Fallow's own type.
struct TipsView: View {
    let settings: WriterSettings
    let tips: [Tip]
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("TIPS")
                    .font(Font(settings.chromeFont(size: 10, weight: .semibold)))
                    .tracking(1.2)
                    .foregroundStyle(Color(Palette.secondary))
                    .accessibilityAddTraits(.isHeader)
                ForEach(tips, id: \.title) { tip in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tip.title)
                            .font(Font(settings.chromeFont(size: 16, weight: .medium)))
                            .foregroundStyle(Color(Palette.text))
                        Text(tip.text)
                            .font(Font(settings.chromeFont(size: 15)))
                            .foregroundStyle(Color(Palette.text).opacity(0.8))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button("Done", action: done)
                    .buttonStyle(.plain)
                    .font(Font(settings.chromeFont(size: 15)))
                    .foregroundStyle(Color(Palette.caret))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 28)
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

/// A line shown once, the first time Fallow opens, about the one thing that can't be found by
/// looking: two fingers swipe to change the scene and the sound.
struct FirstRunHint {
    static let text = "Two fingers swipe to change scene or sound"
    static let key = "firstRunSwipeHintShown"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether it hasn't been shown yet, or done with, by swiping.
    var isNeeded: Bool { !defaults.bool(forKey: Self.key) }

    func markDone() { defaults.set(true, forKey: Self.key) }

    /// Makes it show again, for trying it out.
    func reset() { defaults.removeObject(forKey: Self.key) }
}

/// The hint's label: small words on a faint rounded patch, so they read over any scene.
final class HintLabel: UILabel {
    private let insets = UIEdgeInsets(top: 9, left: 16, bottom: 9, right: 16)

    override init(frame: CGRect) {
        super.init(frame: frame)
        textAlignment = .center
        numberOfLines = 0
        textColor = Palette.text
        backgroundColor = Palette.text.withAlphaComponent(0.07)
        layer.cornerRadius = 15
        layer.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }

    override func textRect(forBounds bounds: CGRect, limitedToNumberOfLines numberOfLines: Int) -> CGRect {
        let inner = super.textRect(forBounds: bounds.inset(by: insets), limitedToNumberOfLines: numberOfLines)
        return inner.inset(by: UIEdgeInsets(top: -insets.top, left: -insets.left, bottom: -insets.bottom, right: -insets.right))
    }
}
#endif
