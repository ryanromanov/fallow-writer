#if os(iOS)
import SwiftUI

/// Keeps the panel in step with the settings and the library, whoever changes them.
final class AtmosphereModel: ObservableObject {
    let settings: WriterSettings
    let library: Library
    @Published private(set) var revision = 0

    init(settings: WriterSettings, library: Library) {
        self.settings = settings
        self.library = library
        NotificationCenter.default.addObserver(
            self, selector: #selector(changed), name: WriterSettings.didChange, object: settings)
        NotificationCenter.default.addObserver(
            self, selector: #selector(changed), name: Library.didChange, object: library)
        NotificationCenter.default.addObserver(
            self, selector: #selector(trialChanged), name: Library.trialDidChange, object: library)
    }

    deinit { countdown?.invalidate() }

    @objc private func changed() { revision += 1 }

    /// Ticks while a sound is tried, for its countdown.
    private var countdown: Timer?

    @objc private func trialChanged() {
        countdown?.invalidate()
        countdown = nil
        if library.trial != nil {
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.revision += 1 }
            RunLoop.main.add(timer, forMode: .common)
            countdown = timer
        }
        revision += 1
    }
}

/// A link under the panel's choices, for builds that add something of their own there.
public struct PanelLink {
    public let title: String
    public let action: () -> Void

    public init(title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
}

/// The speaker button's popover, as on the Mac: the scene behind the text, which ambient sound
/// and keystroke sounds play, and how loud. Every change is saved at once.
///
/// With packs beyond Fallow's own, pack tabs show one pack at a time under a "Now:" line, and a
/// pack not yet unlocked shows stills of its scenes, lets its sounds be tried, and offers itself.
struct AtmospherePanel: View {
    @ObservedObject var model: AtmosphereModel
    var links: [PanelLink] = []
    /// The pack whose page is showing; nil until the panel opens, then the scene's pack.
    @State private var shownPackID: String?
    /// A locked pack's prices from the store, by pack id, once they've come.
    @State private var prices: [String: PackPrices] = [:]
    @Environment(\.colorScheme) private var colorScheme

    /// `openOn` shows a given pack's page first, rather than the scene's pack.
    init(model: AtmosphereModel, links: [PanelLink] = [], openOn packID: String? = nil) {
        self.model = model
        self.links = links
        _shownPackID = State(initialValue: packID)
    }

    private var settings: WriterSettings { model.settings }
    private var library: Library { model.library }
    private var shownPack: Pack {
        library.packs.first { $0.id == shownPackID } ?? library.openingPack(settings)
    }
    private var locked: Bool { !library.isUnlocked(shownPack) }

    struct Option: Identifiable {
        let title: String
        /// Nil for Off.
        let id: String?
        let isLocked: Bool
    }

    /// The panel as tall as it likes, then closer together where the screen is short (a smaller
    /// iPhone with the keyboard up), and scrolling if even that doesn't fit. Without these the
    /// footnote is cut off.
    var body: some View {
        let _ = model.revision
        ViewThatFits(in: .vertical) {
            content(spacing: 18)
            content(spacing: 12)
            ScrollView { content(spacing: 12) }
        }
        .frame(width: 320)
        // A try lasts only while the panel is open.
        .onDisappear { library.endTrial() }
    }

    private func content(spacing: CGFloat) -> some View {
        let pack = shownPack, locked = locked
        return VStack(alignment: .leading, spacing: spacing) {
            if library.showsPackTabs {
                VStack(alignment: .leading, spacing: 8) {
                    tabs(current: pack)
                    Text("Now: " + library.nowPlaying(settings))
                        .font(Font(settings.chromeFont(size: 12)).italic())
                        .foregroundStyle(Color(Palette.secondary))
                }
            }
            if locked {
                lockedPage(pack, spacing: spacing)
            } else {
                section("Scene") {
                    choices(sceneOptions(pack), chosen: library.resolvedSceneID(settings.sceneChoice)) { id in
                        if let id { library.chooseScene(id, in: settings) }
                    }
                }
                section("Ambient") {
                    choices(soundOptions(pack.ambiences.map { ($0.title, $0.id) }),
                            chosen: settings.ambientSound ? library.ambience(for: settings.ambientChoice).id : nil) { id in
                        library.chooseAmbience(id, in: settings)
                    }
                    volume("Ambient volume", Binding(
                        get: { Double(settings.ambientVolume) }, set: { settings.ambientVolume = Float($0) }))
                }
                section("Keystrokes") {
                    choices(soundOptions(pack.keystrokeSets.map { ($0.title, $0.id) }),
                            chosen: settings.keystrokeSounds ? library.keystrokeSet(for: settings.keystrokeChoice).id : nil) { id in
                        library.chooseKeystrokes(id, in: settings)
                    }
                    volume("Keystroke volume", Binding(
                        get: { Double(settings.keystrokeVolume) }, set: { settings.keystrokeVolume = Float($0) }))
                }
            }
            // The system keyboard's own clicks play under Fallow's, and only Settings can turn them off.
            Text("Sounds best with headphones, and with keyboard sound off in Settings › Sounds & Haptics")
                .font(Font(settings.chromeFont(size: 12)).italic())
                .foregroundStyle(Color(Palette.secondary))
                .fixedSize(horizontal: false, vertical: true)
            if !links.isEmpty {
                HStack(spacing: 16) {
                    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                        Button(link.title, action: link.action).buttonStyle(.plain)
                    }
                }
                .font(Font(settings.chromeFont(size: 13)))
                .foregroundStyle(Color(Palette.text))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, spacing)
        .frame(width: 320, alignment: .leading)
    }

    /// The pack names, the shown one in full ink over a short brown line, on a hairline.
    private func tabs(current: Pack) -> some View {
        HStack(spacing: 18) {
            ForEach(library.packs, id: \.id) { pack in
                let isShown = pack.id == current.id
                Button {
                    library.endTrial()
                    shownPackID = pack.id
                } label: {
                    Text(pack.title)
                        .foregroundStyle(Color(isShown ? Palette.text : Palette.secondary))
                        .padding(.bottom, 7)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color(isShown ? Palette.caret : .clear)).frame(height: 1.5)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isShown ? [.isSelected] : [])
            }
        }
        .font(Font(settings.chromeFont(size: 16)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Palette.secondary).opacity(0.4)).frame(height: 0.5) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Packs")
    }

    /// A locked pack: what's in it, stills of its scenes, its sounds to try, and Unlock.
    @ViewBuilder private func lockedPage(_ pack: Pack, spacing: CGFloat) -> some View {
        let summary = library.access.summary(of: pack) ?? ""
        let tryable = !pack.ambiences.isEmpty || !pack.keystrokeSets.isEmpty
        let trial = library.trial.flatMap { trial in
            pack.ambiences.contains { $0.id == trial.id } || pack.keystrokeSets.contains { $0.id == trial.id } ? trial : nil
        }
        Text([summary, tryable ? "Tap a sound to try it." : ""].filter { !$0.isEmpty }.joined(separator: " "))
            .font(Font(settings.chromeFont(size: 14)))
            .foregroundStyle(Color(Palette.text))
            .fixedSize(horizontal: false, vertical: true)
        section("Scene") {
            let images = pack.scenes.map { $0.preview?(colorScheme == .dark) }
            if !images.isEmpty, images.allSatisfy({ $0 != nil }) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(zip(pack.scenes, images).enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 4) {
                            Image(decorative: item.1!, scale: 1)
                                .resizable()
                                .aspectRatio(3 / 2, contentMode: .fill)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .accessibilityLabel("\(item.0.title) scene")
                            Text(item.0.title)
                                .font(Font(settings.chromeFont(size: 11)))
                                .foregroundStyle(Color(Palette.secondary))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .accessibilityHidden(true)
                        }
                    }
                }
            } else {
                choices(pack.scenes.map { Option(title: $0.title, id: $0.id, isLocked: false) }, chosen: nil) { id in
                    if let id { library.chooseScene(id, in: settings) }
                }
            }
        }
        section("Ambient") {
            choices(pack.ambiences.map { Option(title: $0.title, id: $0.id, isLocked: false) },
                    chosen: trial?.kind == .ambience ? trial?.id : nil, chosenColor: Palette.caret) { id in
                if let id { library.startTrial(id, in: settings) }
            }
        }
        section("Keystrokes") {
            choices(pack.keystrokeSets.map { Option(title: $0.title, id: $0.id, isLocked: false) },
                    chosen: trial?.kind == .keystrokes ? trial?.id : nil, chosenColor: Palette.caret) { id in
                if let id { library.startTrial(id, in: settings) }
            }
        }
        // The line keeps its place, so starting a try doesn't move the panel.
        Text(trialLine(trial, in: pack))
            .font(Font(settings.chromeFont(size: 12)).italic())
            .foregroundStyle(Color(Palette.caret))
        // With the store's prices, buy the pack or everything here; until they come, offer it.
        // Side by side where they fit, else one over the other.
        let price = prices[pack.id]
        let unlock = Button {
            if price?.pack != nil { library.access.buy(pack, everything: false) } else { library.access.requestUnlock(pack) }
        } label: {
            Text(price?.pack.map { "Unlock \(pack.title) · \($0)" } ?? "Unlock \(pack.title)")
                .font(Font(settings.chromeFont(size: 14)))
                .foregroundStyle(Color(Palette.page))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(Palette.text), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        let everything = price?.everything.map { everything in
            Button { library.access.buy(pack, everything: true) } label: {
                Text("Everything · \(everything)")
                    .font(Font(settings.chromeFont(size: 14)))
                    .foregroundStyle(Color(Palette.text))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(Palette.text).opacity(0.45), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { unlock; everything }.fixedSize()
            VStack(alignment: .leading, spacing: 10) { unlock; everything }
        }
        .task(id: pack.id) {
            if let found = await library.access.prices(for: pack) { prices[pack.id] = found }
        }
    }

    private func trialLine(_ trial: Library.Trial?, in pack: Pack) -> String {
        guard let trial, let ends = library.trialEnds else { return " " }
        let name = pack.ambiences.first { $0.id == trial.id }?.title ?? pack.keystrokeSets.first { $0.id == trial.id }?.title ?? ""
        let left = max(0, Int(ends.timeIntervalSinceNow.rounded(.up)))
        return "Trying \(name) · 0:\(String(format: "%02d", left)) left"
    }

    /// Fallow's own page carries Drift, which moves through every pack's scenes.
    private func sceneOptions(_ pack: Pack) -> [Option] {
        pack.scenes.map { Option(title: $0.title, id: $0.id, isLocked: !library.isAvailable($0.id)) }
            + (pack.id == library.packs.first?.id ? [Option(title: "Drift", id: Library.driftID, isLocked: false)] : [])
    }

    private func soundOptions(_ items: [(title: String, id: String)]) -> [Option] {
        items.map { Option(title: $0.title, id: $0.id, isLocked: !library.isAvailable($0.id)) }
            + [Option(title: "Off", id: nil, isLocked: false)]
    }

    /// A small letter-spaced heading over its controls.
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(Font(settings.chromeFont(size: 10, weight: .semibold)))
                .tracking(1.2)
                .foregroundStyle(Color(Palette.secondary))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// The choices as words separated by dots, the chosen one darker. Long rows wrap between
    /// words, and the dot at a break is left out.
    private func choices(_ options: [Option], chosen: String?, chosenColor: UIColor = Palette.text,
                         choose: @escaping (String?) -> Void) -> some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button {
                    choose(option.id)
                } label: {
                    HStack(spacing: 3) {
                        Text(option.title)
                        if option.isLocked {
                            Image(systemName: "lock.fill").imageScale(.small).accessibilityLabel("Locked")
                        }
                    }
                    .foregroundStyle(Color(option.id == chosen ? chosenColor : Palette.secondary))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option.id == chosen ? .isSelected : [])
                if index < options.count - 1 {
                    Text("·").foregroundStyle(Color(Palette.secondary)).accessibilityHidden(true)
                        .layoutValue(key: FlowLayout.Separator.self, value: true)
                }
            }
        }
        .font(Font(settings.chromeFont(size: 16)))
    }

    private func volume(_ label: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill").imageScale(.small)
            Slider(value: value, in: 0...1).tint(Color(Palette.caret)).accessibilityLabel(label)
            Image(systemName: "speaker.wave.3.fill").imageScale(.small)
        }
        .foregroundStyle(Color(Palette.secondary))
        .padding(.top, 2)
    }
}

/// Lays its views out in rows, wrapping to a new row when one is full. A view marked as a
/// separator (the dot between words) is left out where a row breaks, so no row starts or ends
/// with one.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    struct Separator: LayoutValueKey {
        static let defaultValue = false
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(for: subviews, width: bounds.width)
        let shown = Set(rows.flatMap(\.indices))
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
        // A separator at a break is given no room, which draws nothing.
        for index in subviews.indices where !shown.contains(index) {
            subviews[index].place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: .zero)
        }
    }

    struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        func add(_ index: Int, _ size: CGSize) {
            rows[rows.count - 1].width += rows[rows.count - 1].indices.isEmpty ? size.width : spacing + size.width
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        // A separator waits until the view after it is placed, then goes in only if both fit on the row.
        var pending: (index: Int, size: CGSize)?
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if subviews[index][Separator.self] {
                pending = rows[rows.count - 1].indices.isEmpty ? nil : (index, size)
                continue
            }
            let row = rows[rows.count - 1]
            let extra = (pending.map { spacing + $0.size.width } ?? 0) + (row.indices.isEmpty ? size.width : spacing + size.width)
            if row.width + extra > width, !row.indices.isEmpty {
                rows.append(Row())
            } else if let pending {
                add(pending.index, pending.size)
            }
            pending = nil
            add(index, size)
        }
        return rows
    }
}
#endif
