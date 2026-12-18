import AppKit

/// The speaker button's popover: the scene behind the text, which ambient sound and keystroke
/// sounds play, and how loud. Every change is saved at once, and the panel follows changes made
/// from the menus.
///
/// With packs beyond Fallow's own, a row of pack tabs shows one pack's scenes and sounds at a
/// time, so the panel stays the same size however many packs there are, and a "Now:" line names
/// what's in use from any pack. A pack not yet unlocked shows stills of its scenes, lets its
/// sounds be tried for a moment, and offers to unlock it.
///
/// The controls are native (so VoiceOver, the keyboard and accessibility settings all work),
/// styled in Fallow's own colors and in the writing font's family rather than as a settings window.
final class AtmospherePanel: NSViewController {
    private let settings: WriterSettings
    private let library: Library
    let tabs = PackTabs()
    let nowLabel = NSTextField(labelWithString: "")
    let sceneChoices: ChoiceRow
    let ambientChoices: ChoiceRow
    let keysChoices: ChoiceRow
    let ambientSlider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
    let keysSlider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
    /// A locked pack's page: what's in it, its scenes' stills, the try in progress, and Unlock.
    let summaryLabel = NSTextField(wrappingLabelWithString: "")
    let previews = NSStackView()
    let tryingLabel = NSTextField(labelWithString: "")
    let unlockButton = FilledButton()
    private var headings: [(label: NSTextField, title: String)] = []
    private var ambientVolume: NSView!, keysVolume: NSView!
    private let note = NSTextField(labelWithString: "Sounds best with headphones")
    private var countdown: Timer?
    /// Set once Unlock is clicked: the offer's alert closes the popover, and a try should keep
    /// playing behind it (its own timer still ends it), so buying keeps what was being tried.
    private var isOffering = false
    /// Everything in the panel, inside its padding.
    private var stack: NSStackView!
    static let padding = NSEdgeInsets(top: 16, left: 18, bottom: 14, right: 18)

    /// The pack whose page is showing.
    private(set) var shownPack: Pack
    /// Whether that pack is locked, so its page offers it rather than choosing from it.
    var showsLockedPage: Bool { !library.isUnlocked(shownPack) }

    init(settings: WriterSettings, library: Library = .shared) {
        self.settings = settings
        self.library = library
        sceneChoices = ChoiceRow(settings: settings, label: "Scene")
        ambientChoices = ChoiceRow(settings: settings, label: "Ambient sound")
        keysChoices = ChoiceRow(settings: settings, label: "Keystroke sounds")
        shownPack = library.openingPack(settings)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { countdown?.invalidate() }

    override func loadView() {
        tabs.onChoose = { [weak self] index in
            guard let self, library.packs.indices.contains(index) else { return }
            show(library.packs[index])
        }
        sceneChoices.onChoose = { [weak self] id in
            guard let self, let id else { return }
            library.chooseScene(id, in: settings)
        }
        ambientChoices.onChoose = { [weak self] id in
            guard let self else { return }
            if showsLockedPage, let id { library.startTrial(id, in: settings) } else { library.chooseAmbience(id, in: settings) }
        }
        keysChoices.onChoose = { [weak self] id in
            guard let self else { return }
            if showsLockedPage, let id { library.startTrial(id, in: settings) } else { library.chooseKeystrokes(id, in: settings) }
        }

        for slider in [ambientSlider, keysSlider] {
            slider.isContinuous = true
            slider.controlSize = .small
            slider.trackFillColor = Palette.caret
            slider.target = self
            slider.action = #selector(volumeChanged)
            slider.widthAnchor.constraint(equalToConstant: 190).isActive = true
        }
        ambientSlider.setAccessibilityLabel("Ambient volume")
        keysSlider.setAccessibilityLabel("Keystroke volume")
        ambientVolume = volume(ambientSlider)
        keysVolume = volume(keysSlider)

        note.textColor = Palette.secondary
        nowLabel.textColor = Palette.secondary
        summaryLabel.textColor = Palette.text
        summaryLabel.preferredMaxLayoutWidth = ChoiceRow.maxWidth
        summaryLabel.widthAnchor.constraint(equalToConstant: ChoiceRow.maxWidth).isActive = true
        tryingLabel.textColor = Palette.caret
        previews.orientation = .horizontal
        previews.spacing = Self.previewSpacing
        previews.alignment = .top
        unlockButton.target = self
        unlockButton.action = #selector(unlock)
        let buying = NSStackView(views: [unlockButton])
        buying.orientation = .horizontal
        buying.spacing = 10
        buying.alignment = .centerY

        let top = NSStackView(views: [tabs, nowLabel])
        top.orientation = .vertical
        top.alignment = .leading
        top.spacing = 8
        stack = NSStackView(views: [
            top,
            summaryLabel,
            section("Scene", [sceneChoices, previews]),
            section("Ambient", [ambientChoices, ambientVolume]),
            section("Keystrokes", [keysChoices, keysVolume]),
            tryingLabel,
            buying,
            note,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        // A stack view's own edge insets are ignored as a popover's root view, so pad it here.
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.padding.top),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Self.padding.bottom),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Self.padding.left),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Self.padding.right),
            // The same width on every page, so switching tabs never makes the panel jump sideways.
            stack.widthAnchor.constraint(equalToConstant: ChoiceRow.maxWidth),
        ])
        view = container

        show(shownPack)
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: WriterSettings.didChange, object: settings)
        NotificationCenter.default.addObserver(
            self, selector: #selector(libraryChanged), name: Library.didChange, object: library)
        NotificationCenter.default.addObserver(
            self, selector: #selector(trialChanged), name: Library.trialDidChange, object: library)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        library.noticeNewPacks(settings)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        // A try lasts only while the panel is open, or while its pack is being offered.
        if !isOffering { library.endTrial() }
    }

    /// Shows one pack's page. Switching pages ends a try.
    func show(_ pack: Pack) {
        library.endTrial()
        shownPack = pack
        library.openedPage(of: pack, settings)
        fillChoices()
        refresh()
    }

    /// The shown pack's scenes and sounds: chosen from on an unlocked pack's page, tried or
    /// offered on a locked one's.
    private func fillChoices() {
        let packs = library.packs
        tabs.isHidden = !library.showsPackTabs
        nowLabel.isHidden = !library.showsPackTabs
        tabs.titles = packs.map(\.title)
        tabs.selected = packs.firstIndex { $0.id == shownPack.id }
        markNewPacks()

        let locked = showsLockedPage
        // Fallow's own page carries Drift, which moves through every pack's scenes.
        let isFirst = packs.first?.id == shownPack.id
        func option(_ title: String, _ id: String) -> ChoiceRow.Option { ChoiceRow.Option(title: title, id: id) }
        sceneChoices.options = shownPack.scenes.map { option($0.title, $0.id) }
            + (isFirst ? [option("Drift", Library.driftID)] : [])
        if isFirst { sceneChoices.buttons.last?.toolTip = "Chromotherapy: drifts slowly from scene to scene" }
        ambientChoices.options = shownPack.ambiences.map { option($0.title, $0.id) } + (locked ? [] : [.off])
        keysChoices.options = shownPack.keystrokeSets.map { option($0.title, $0.id) } + (locked ? [] : [.off])
        for row in [ambientChoices, keysChoices] { row.chosenColor = locked ? Palette.caret : Palette.text }

        // Stills in place of the scenes' names, while the pack is locked and every scene has one.
        previews.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let dark = view.effectiveAppearance.isDark
        let images = shownPack.scenes.map { $0.preview?(dark) }
        let showStills = locked && !images.isEmpty && images.allSatisfy { $0 != nil }
        if showStills {
            for (scene, image) in zip(shownPack.scenes, images) {
                previews.addArrangedSubview(PreviewTile(image: image!, title: scene.title, settings: settings, width: Self.previewWidth(count: images.count)))
            }
        }
        previews.isHidden = !showStills
        sceneChoices.isHidden = showStills
        summaryLabel.isHidden = !locked
        unlockButton.superview?.isHidden = !locked
        ambientVolume.isHidden = locked
        keysVolume.isHidden = locked
        let summary = library.access.summary(of: shownPack) ?? ""
        let tryable = !shownPack.ambiences.isEmpty || !shownPack.keystrokeSets.isEmpty
        summaryLabel.stringValue = [summary, tryable ? "Click a sound to try it." : ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static let previewSpacing: CGFloat = 8
    static func previewWidth(count: Int) -> CGFloat {
        ((ChoiceRow.maxWidth - previewSpacing * CGFloat(max(count, 4) - 1)) / CGFloat(max(count, 4))).rounded(.down)
    }

    @objc private func libraryChanged() {
        // The page's pack may be gone, or just unlocked.
        shownPack = library.packs.first { $0.id == shownPack.id } ?? library.openingPack(settings)
        fillChoices()
        refresh()
    }

    @objc private func trialChanged() {
        countdown?.invalidate()
        countdown = nil
        if library.trial != nil {
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(timer, forMode: .common)
            countdown = timer
        }
        refresh()
    }

    /// Unlock shows the offer, which lists what the pack and Everything hold, with their prices.
    @objc private func unlock() {
        isOffering = true
        library.access.requestUnlock(shownPack)
    }

    /// The system's serif (New York), for Fallow's own name and artwork.
    static func serif(size: CGFloat, italic: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size).fontDescriptor
        var descriptor = base.withDesign(.serif) ?? base
        if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
    }

    /// A small letter-spaced heading over a row of choices and its volume slider.
    private func section(_ title: String, _ views: [NSView]) -> NSView {
        let heading = NSTextField(labelWithString: "")
        headings.append((heading, title))
        let stack = NSStackView(views: [heading] + views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(4, after: heading)
        return stack
    }

    /// A slider between quiet and loud speaker symbols.
    private func volume(_ slider: NSSlider) -> NSView {
        func symbol(_ name: String) -> NSImageView {
            let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil)!)
            view.symbolConfiguration = .init(pointSize: 10, weight: .regular)
            view.contentTintColor = Palette.secondary
            return view
        }
        let row = NSStackView(views: [symbol("speaker.fill"), slider, symbol("speaker.wave.3.fill")])
        row.spacing = 6
        return row
    }

    /// Tells the popover the page's size, so it shrinks for a shorter page as well as growing
    /// for a taller one; on its own it only grows, leaving a short page stretched.
    ///
    /// Measured from the content, not the panel's own view, whose fitting size includes the
    /// frame it already has: back on a short page, that would keep the tall page's height.
    private func fitToPage() {
        guard let stack else { return }
        let content = stack.fittingSize
        let size = NSSize(width: content.width + Self.padding.left + Self.padding.right,
                          height: content.height + Self.padding.top + Self.padding.bottom)
        if preferredContentSize != size { preferredContentSize = size }
    }

    private func markNewPacks() {
        tabs.marked = Set(library.packs.indices.filter { library.marksNew(library.packs[$0], settings) })
    }

    @objc private func refresh() {
        defer { fitToPage() }
        markNewPacks()
        let locked = showsLockedPage
        for (label, title) in headings {
            label.attributedStringValue = NSAttributedString(string: title.uppercased(), attributes: [
                .font: settings.chromeFont(size: 10, weight: .semibold), .kern: 1.2, .foregroundColor: Palette.secondary,
            ])
        }
        tabs.font = settings.chromeFont(size: 14)
        note.font = settings.chromeFont(size: 12, italic: true)
        nowLabel.font = settings.chromeFont(size: 12, italic: true)
        nowLabel.stringValue = "Now: " + library.nowPlaying(settings)
        summaryLabel.font = settings.chromeFont(size: 13)
        tryingLabel.font = settings.chromeFont(size: 12, italic: true)
        unlockButton.font = settings.chromeFont(size: 13)
        unlockButton.title = "Unlock"

        let trial = library.trial.flatMap { trial in shownPack.ambiences.contains { $0.id == trial.id } || shownPack.keystrokeSets.contains { $0.id == trial.id } ? trial : nil }
        // The line keeps its place on a locked page, so starting a try doesn't move the panel.
        tryingLabel.stringValue = " "
        if let trial, let ends = library.trialEnds {
            let name = (shownPack.ambiences.first { $0.id == trial.id }?.title ?? shownPack.keystrokeSets.first { $0.id == trial.id }?.title) ?? ""
            let left = max(0, Int(ends.timeIntervalSinceNow.rounded(.up)))
            tryingLabel.stringValue = "Trying \(name) · 0:\(String(format: "%02d", left)) left"
        }
        tryingLabel.isHidden = !locked

        sceneChoices.selected = locked ? nil : library.resolvedSceneID(settings.sceneChoice)
        if locked {
            ambientChoices.selected = trial?.kind == .ambience ? trial?.id : nil
            keysChoices.selected = trial?.kind == .keystrokes ? trial?.id : nil
        } else {
            ambientChoices.selected = settings.ambientSound ? library.ambience(for: settings.ambientChoice).id : nil
            keysChoices.selected = settings.keystrokeSounds ? library.keystrokeSet(for: settings.keystrokeChoice).id : nil
        }
        ambientSlider.floatValue = settings.ambientVolume
        keysSlider.floatValue = settings.keystrokeVolume
        ambientSlider.isEnabled = settings.ambientSound
        keysSlider.isEnabled = settings.keystrokeSounds
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        if sender === ambientSlider { settings.ambientVolume = sender.floatValue }
        if sender === keysSlider { settings.keystrokeVolume = sender.floatValue }
    }
}

/// The row of pack names over the panel: the shown pack in full ink over a short brown line,
/// the others faded, on a hairline. VoiceOver reads it as a group of radio buttons.
final class PackTabs: NSView {
    var onChoose: ((Int) -> Void)?
    private(set) var buttons: [ChoiceButton] = []
    private let underline = NSView()
    private let hairline = NSView()
    static let spacing: CGFloat = 18, gap: CGFloat = 6

    var titles: [String] = [] {
        didSet { if titles != oldValue { rebuild() } }
    }
    var selected: Int? {
        didSet { restyle() }
    }
    /// The tabs of new packs whose pages haven't been opened, each with a dot beside its name.
    var marked: Set<Int> = [] {
        didSet { if marked != oldValue { restyle() } }
    }
    private var dots: [Int: NewDot] = [:]
    /// Between a tab's name and its dot.
    static let dotGap: CGFloat = 3
    var font: NSFont = .systemFont(ofSize: 14) {
        didSet { restyle() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Packs")
        for line in [hairline, underline] {
            line.wantsLayer = true
            addSubview(line)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = titles.enumerated().map { index, title in
            let button = ChoiceButton(title: title, target: self, action: #selector(chose))
            button.tag = index
            addSubview(button)
            return button
        }
        restyle()
    }

    @objc private func chose(_ sender: NSButton) {
        selected = sender.tag
        onChoose?(sender.tag)
    }

    private func restyle() {
        for (index, button) in buttons.enumerated() {
            button.font = font
            button.isChosen = index == selected
            if marked.contains(index) { button.setAccessibilityLabel("\(titles[index]), new") }
        }
        for (index, dot) in dots where !marked.contains(index) || !buttons.indices.contains(index) {
            dot.removeFromSuperview()
            dots[index] = nil
        }
        for index in marked where buttons.indices.contains(index) && dots[index] == nil {
            let dot = NewDot()
            addSubview(dot)
            dots[index] = dot
        }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func updateLayer() {
        hairline.layer?.backgroundColor = Palette.secondary.withAlphaComponent(0.18).cgColor
        underline.layer?.backgroundColor = Palette.caret.cgColor
    }
    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { updateLayer() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        effectiveAppearance.performAsCurrentDrawingAppearance { updateLayer() }
    }

    override var intrinsicContentSize: NSSize {
        let height = (buttons.map(\.intrinsicContentSize.height).max() ?? 0) + Self.gap + 1.5
        return NSSize(width: ChoiceRow.maxWidth, height: buttons.isEmpty ? 0 : height)
    }

    /// Where, from the top of a tab's frame, the middle of its name's lowercase letters falls:
    /// the button centres about one line of the font, drawing it 1.5 pt higher than that
    /// (measured from captures).
    static func lowercaseMiddle(in frame: NSRect, font: NSFont) -> CGFloat {
        let line = font.ascender - font.descender + font.leading
        let baseline = frame.minY + (frame.height - line) / 2 + font.ascender - 1.5
        return baseline - font.xHeight / 2
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        let height = buttons.map(\.intrinsicContentSize.height).max() ?? 0
        for (index, button) in buttons.enumerated() {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: x, y: 0, width: size.width, height: height)
            x += size.width + Self.spacing
            if let dot = dots[index] {
                // Level with the middle of the name's lowercase letters.
                let middle = Self.lowercaseMiddle(in: button.frame, font: font)
                let d = NewDot.diameter
                dot.frame = NSRect(x: button.frame.maxX + Self.dotGap, y: (middle - d / 2).rounded(), width: d, height: d)
                x += Self.dotGap + d
            }
        }
        hairline.frame = NSRect(x: 0, y: bounds.height - 0.5, width: bounds.width, height: 0.5)
        for (index, dot) in dots { dot.isHidden = !buttons.indices.contains(index) }
        if let selected, buttons.indices.contains(selected) {
            let frame = buttons[selected].frame
            underline.isHidden = false
            underline.frame = NSRect(x: frame.minX, y: bounds.height - 1.5, width: frame.width, height: 1.5)
        } else {
            underline.isHidden = true
        }
    }
}

/// A scene's still with its name under it, on a locked pack's page.
final class PreviewTile: NSStackView {
    convenience init(image: CGImage, title: String, settings: WriterSettings, width: CGFloat) {
        let picture = NSImageView(image: NSImage(cgImage: image, size: NSSize(width: width, height: width * 2 / 3)))
        picture.imageScaling = .scaleAxesIndependently
        picture.wantsLayer = true
        picture.layer?.cornerRadius = 5
        picture.layer?.masksToBounds = true
        picture.setAccessibilityLabel("\(title) scene")
        NSLayoutConstraint.activate([
            picture.widthAnchor.constraint(equalToConstant: width),
            picture.heightAnchor.constraint(equalToConstant: (width * 2 / 3).rounded()),
        ])
        let caption = NSTextField(labelWithString: title)
        // A size smaller for a name that wouldn't otherwise fit under its still.
        var font = settings.chromeFont(size: 11)
        if (title as NSString).size(withAttributes: [.font: font]).width > width {
            font = settings.chromeFont(size: 10)
        }
        caption.font = font
        caption.allowsDefaultTighteningForTruncation = true
        caption.textColor = Palette.secondary
        caption.lineBreakMode = .byTruncatingTail
        caption.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        caption.setAccessibilityElement(false)
        self.init(views: [picture, caption])
        orientation = .vertical
        alignment = .leading
        spacing = 4
    }
}

/// The Unlock button, filled with the text's ink, or outlined in it.
final class FilledButton: NSButton {
    private(set) var outlined = false

    convenience init(outlined: Bool = false) {
        self.init(frame: .zero)
        self.outlined = outlined
        isBordered = false
        setButtonType(.momentaryPushIn)
    }

    override var title: String {
        didSet { restyle() }
    }
    override var font: NSFont? {
        didSet { restyle() }
    }

    private func restyle() {
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: outlined ? Palette.text : Palette.onText,
        ])
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        let size = attributedTitle.size()
        return NSSize(width: ceil(size.width) + 24, height: ceil(size.height) + 14)
    }

    /// The popover's vibrancy blends what a view draws into the glass behind it, which made the
    /// filled button's paper-colored words vanish into its ink. The button draws its own fill
    /// and words, unblended.
    override var allowsVibrancy: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        if outlined {
            if isHighlighted { Palette.text.withAlphaComponent(0.08).setFill(); shape.fill() }
            Palette.text.withAlphaComponent(0.45).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        } else {
            (isHighlighted ? Palette.text.withAlphaComponent(0.8) : Palette.text).setFill()
            shape.fill()
        }
        let size = attributedTitle.size()
        attributedTitle.draw(at: NSPoint(x: ((bounds.width - size.width) / 2).rounded(),
                                         y: ((bounds.height - size.height) / 2).rounded()))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

/// Choices set as words in a line, "Low Field · Wind · Off": the chosen one in full ink, the
/// rest faded. Each word is a real button that VoiceOver reads as a radio button. A row too long
/// for the panel wraps onto further lines, breaking between words, never mid-name, and the dot
/// at a break is left out.
final class ChoiceRow: NSView {
    struct Option {
        let title: String
        /// Nil for "Off".
        let id: String?
        /// From a pack that isn't unlocked: shown with a lock, and choosing it offers the pack.
        var isLocked = false

        static let off = Option(title: "Off", id: nil)
    }

    /// The widest a line of choices gets before wrapping, in points.
    static let maxWidth: CGFloat = 300
    /// Space between a word and a dot, and between lines.
    static let spacing: CGFloat = 7, lineSpacing: CGFloat = 2

    /// Called with the chosen option's id, or nil for "Off".
    var onChoose: ((String?) -> Void)?
    /// The chosen word's color: the text's ink, or the caret's brown for a sound being tried.
    var chosenColor: NSColor = Palette.text {
        didSet { restyle() }
    }
    private(set) var buttons: [ChoiceButton] = []
    private let settings: WriterSettings
    /// The dot before each button but the first.
    private var dots: [NSTextField] = []

    var options: [Option] = [] {
        didSet { rebuild() }
    }

    /// Setting this also picks up a change of writing font.
    var selected: String? {
        didSet { restyle() }
    }

    init(settings: WriterSettings, label: String) {
        self.settings = settings
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func rebuild() {
        for view in subviews { view.removeFromSuperview() }
        buttons = []
        dots = []
        for (index, option) in options.enumerated() {
            if index > 0 {
                let dot = NSTextField(labelWithString: "·")
                dot.textColor = Palette.secondary
                dot.setAccessibilityElement(false)
                dots.append(dot)
                addSubview(dot)
            }
            let button = ChoiceButton(title: option.title, target: self, action: #selector(chose))
            button.tag = index
            button.isLocked = option.isLocked
            buttons.append(button)
            addSubview(button)
        }
        restyle()
    }

    @objc private func chose(_ sender: NSButton) {
        let option = options[sender.tag]
        // A locked choice isn't selected here: the settings change only once it's unlocked.
        if !option.isLocked { selected = option.id }
        onChoose?(option.id)
    }

    private func restyle() {
        let font = settings.chromeFont(size: 14)
        for dot in dots { dot.font = font }
        for (index, button) in buttons.enumerated() {
            button.font = font
            button.chosenColor = chosenColor
            button.isChosen = options[index].id == selected
        }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    // MARK: Layout

    /// Where each word goes, where each dot goes (nil where a line breaks), and the size of it all.
    private func arrangement() -> (buttons: [NSRect], dots: [NSRect?], size: NSSize) {
        var buttonFrames: [NSRect] = [], dotFrames: [NSRect?] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, width: CGFloat = 0
        for (index, button) in buttons.enumerated() {
            let size = button.intrinsicContentSize
            if index > 0 {
                // A label's fitting size includes its padding; its intrinsic size can leave the dot clipped.
                let dot = dots[index - 1].fittingSize
                let needed = Self.spacing + dot.width + Self.spacing + size.width
                if x + needed <= Self.maxWidth {
                    dotFrames.append(NSRect(x: x + Self.spacing, y: y, width: dot.width, height: dot.height))
                    x += Self.spacing + dot.width + Self.spacing
                } else {
                    dotFrames.append(nil)
                    y += lineHeight + Self.lineSpacing
                    x = 0
                    lineHeight = 0
                }
            }
            buttonFrames.append(NSRect(x: x, y: y, width: size.width, height: size.height))
            x += size.width
            width = max(width, x)
            lineHeight = max(lineHeight, size.height)
        }
        // Center each dot on its line's words.
        dotFrames = dotFrames.enumerated().map { index, frame in
            guard var frame else { return nil }
            frame.origin.y = buttonFrames[index + 1].midY - frame.height / 2
            return frame
        }
        return (buttonFrames, dotFrames, NSSize(width: width, height: buttons.isEmpty ? 0 : y + lineHeight))
    }

    override var intrinsicContentSize: NSSize { arrangement().size }

    override func layout() {
        super.layout()
        let (buttonFrames, dotFrames, _) = arrangement()
        for (button, frame) in zip(buttons, buttonFrames) { button.frame = frame }
        for (dot, frame) in zip(dots, dotFrames) {
            dot.isHidden = frame == nil
            if let frame { dot.frame = frame }
        }
    }
}

/// One word in a ChoiceRow.
final class ChoiceButton: NSButton {
    /// The choice's name alone. The title it shows can add a lock, so styling starts from this,
    /// not from `title`, or each restyle would add another lock.
    private(set) var name = ""
    var isChosen = false {
        didSet { style() }
    }
    var isLocked = false {
        didSet { style() }
    }
    var chosenColor: NSColor = Palette.text {
        didSet { style() }
    }

    convenience init(title: String, target: AnyObject, action: Selector) {
        self.init(frame: .zero)
        name = title
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        setButtonType(.momentaryChange)
        setAccessibilityRole(.radioButton)
        style()
    }

    private func style() {
        let font = font ?? NSFont.systemFont(ofSize: 14)
        let color = isChosen ? chosenColor : Palette.secondary
        let styled = NSMutableAttributedString(string: name, attributes: [.font: font, .foregroundColor: color])
        if isLocked, let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: font.pointSize * 0.6, weight: .regular)) {
            let attachment = NSTextAttachment()
            attachment.image = lock
            styled.append(NSAttributedString(string: "\u{2009}"))
            styled.append(NSAttributedString(attachment: attachment))
            styled.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: styled.length))
        }
        attributedTitle = styled
        setAccessibilityLabel(name)
        setAccessibilityValue(isChosen ? 1 : 0)
        setAccessibilityHelp(isLocked ? "Locked. Choose to unlock." : nil)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
