import CoreGraphics
import Foundation

/// A scene behind the text: a light and a dark palette, so Fallow keeps following the Mac's
/// appearance. A night-only scene instead turns its window dark while it shows.
public struct Scenery {
    /// Stable and saved in user defaults: never change one once it has shipped.
    public let id: String
    public let title: String
    public let light: ScenePalette
    public let dark: ScenePalette
    /// Something moving over the colors, or nil for a still scene.
    public let motion: SceneMotion?
    /// Shown only at night: while it's chosen, its window is dark (text included) even in light
    /// mode, and Drift leaves it out in light mode. Its `light` palette is never shown.
    public let nightOnly: Bool
    /// A small still of the scene, light or dark, shown on the page of a pack not yet unlocked.
    /// Nil there falls back to the scene's name.
    public let preview: ((_ dark: Bool) -> CGImage?)?

    public init(id: String, title: String, light: ScenePalette, dark: ScenePalette, motion: SceneMotion? = nil,
                nightOnly: Bool = false, preview: ((_ dark: Bool) -> CGImage?)? = nil) {
        self.id = id
        self.title = title
        self.light = light
        self.dark = dark
        self.motion = motion
        self.nightOnly = nightOnly
        self.preview = preview
    }

    /// A night-only scene, with its one palette.
    public init(id: String, title: String, night: ScenePalette, motion: SceneMotion? = nil,
                preview: ((_ dark: Bool) -> CGImage?)? = nil) {
        self.init(id: id, title: title, light: night, dark: night, motion: motion, nightOnly: true, preview: preview)
    }

    public func palette(dark isDark: Bool) -> ScenePalette { isDark ? dark : light }
}

/// An ambient soundscape, made fresh each time it starts playing.
public struct Ambience {
    public let id: String
    public let title: String
    /// Makes the generator for a sample rate. It renders on the audio thread (see `AmbientScene`).
    public let make: (_ sampleRate: Double) -> AmbientScene

    public init(id: String, title: String, make: @escaping (_ sampleRate: Double) -> AmbientScene) {
        self.id = id
        self.title = title
        self.make = make
    }
}

/// A set of keystroke sounds.
public struct KeystrokeSet {
    /// Every sound is mono, at this rate.
    public static let sampleRate = 44_100.0

    public let id: String
    public let title: String
    /// Every variant for one kind of key, as mono samples at `sampleRate`. A different variant
    /// plays each time, so a few slight variations keep repeated keys from sounding mechanical.
    public let sounds: (KeyClass) -> [[Float]]

    public init(id: String, title: String, sounds: @escaping (KeyClass) -> [[Float]]) {
        self.id = id
        self.title = title
        self.sounds = sounds
    }
}

/// A bundle of scenes and sounds. Fallow's own content is a pack too, and goes through the same
/// path as any other.
public struct Pack {
    public let id: String
    public let title: String
    public let scenes: [Scenery]
    public let ambiences: [Ambience]
    public let keystrokeSets: [KeystrokeSet]
    /// Added in this release: the panel marks it with a dot until its page has been opened, and
    /// the sound button until the panel has been opened. Cleared when the next pack comes.
    public let isNew: Bool

    public init(id: String, title: String, scenes: [Scenery] = [], ambiences: [Ambience] = [], keystrokeSets: [KeystrokeSet] = [],
                isNew: Bool = false) {
        self.id = id
        self.title = title
        self.scenes = scenes
        self.ambiences = ambiences
        self.keystrokeSets = keystrokeSets
        self.isNew = isNew
    }
}

/// Decides which packs can be used. By default every pack is open.
public protocol PackAccess: AnyObject {
    func isUnlocked(_ pack: Pack) -> Bool
    /// Someone chose something from a locked pack.
    func requestUnlock(_ pack: Pack)
    /// A sentence on what a locked pack holds, for its page in the sound and scene panel.
    func summary(of pack: Pack) -> String?
}

extension PackAccess {
    public func summary(of pack: Pack) -> String? { nil }
}

/// Every pack is open.
final class OpenAccess: PackAccess {
    func isUnlocked(_ pack: Pack) -> Bool { true }
    func requestUnlock(_ pack: Pack) {}
}

/// Every scene and sound Fallow knows about, from every registered pack, in order. Choices are
/// saved by id; one that's missing or locked falls back to Fallow's default, so a saved choice
/// can never leave the window without a background or the sound without a scene.
public final class Library {
    public static let shared = Library()
    /// Posted when packs are added or something is unlocked.
    public static let didChange = Notification.Name("FallowLibraryDidChange")
    /// Drift isn't a scene of its own: it moves through every available scene.
    public static let driftID = "drift"

    public private(set) var packs: [Pack]
    public var access: PackAccess = OpenAccess() {
        didSet { changed() }
    }

    package init(packs: [Pack] = [BuiltIn.pack]) {
        self.packs = packs
    }

    /// Adds a pack after Fallow's own, keeping ids unique: an id that's already taken is skipped.
    /// Main thread only.
    public func register(_ pack: Pack) {
        var taken = Set(packs.flatMap { $0.scenes.map(\.id) + $0.ambiences.map(\.id) + $0.keystrokeSets.map(\.id) })
        taken.insert(Self.driftID)
        func fresh<Item>(_ items: [Item], _ id: KeyPath<Item, String>) -> [Item] {
            items.filter { taken.insert($0[keyPath: id]).inserted }
        }
        packs.append(Pack(
            id: pack.id, title: pack.title, scenes: fresh(pack.scenes, \.id),
            ambiences: fresh(pack.ambiences, \.id), keystrokeSets: fresh(pack.keystrokeSets, \.id), isNew: pack.isNew))
        changed()
    }

    /// Call when something is unlocked, so menus, panels and backgrounds update. Main thread only.
    public func changed() {
        dispatchPrecondition(condition: .onQueue(.main))
        // Bought during a try: what was being tried becomes the choice.
        if let trial, isAvailable(trial.id) {
            endTrial()
            switch trial.kind {
            case .ambience: chooseAmbience(trial.id, in: trial.settings)
            case .keystrokes: chooseKeystrokes(trial.id, in: trial.settings)
            }
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: Trying

    /// A sound from a locked pack, playing for a short while without being chosen.
    public struct Trial {
        public enum Kind { case ambience, keystrokes }
        public let kind: Kind
        public let id: String
        /// Where it becomes the choice if the pack is bought meanwhile.
        let settings: WriterSettings
    }

    /// How long a try lasts, in seconds.
    public static let trialLength: TimeInterval = 30
    /// Posted when a try starts or ends.
    public static let trialDidChange = Notification.Name("FallowLibraryTrialDidChange")

    /// The sound being tried, if any. Nothing in the settings changes while it plays.
    public private(set) var trial: Trial? {
        get { trialState?.trial }
        set { trialState = newValue.map { (trial: $0, ends: Date().addingTimeInterval(Self.trialLength)) } }
    }

    /// When the current try ends.
    public var trialEnds: Date? { trialState?.ends }
    private var trialState: (trial: Trial, ends: Date)?
    private var trialTimer: Timer?

    /// Plays a locked ambience or keystroke set for `trialLength`, then goes back to the chosen
    /// sound. Trying another, or the same one again, starts over. Ids that are unlocked or
    /// unknown are ignored. Main thread only.
    package func startTrial(_ id: String, in settings: WriterSettings) {
        guard !isAvailable(id) else { return }
        let kind: Trial.Kind
        if ambiences.contains(where: { $0.id == id }) { kind = .ambience }
        else if keystrokeSets.contains(where: { $0.id == id }) { kind = .keystrokes }
        else { return }
        trialTimer?.invalidate()
        trial = Trial(kind: kind, id: id, settings: settings)
        let timer = Timer(timeInterval: Self.trialLength, repeats: false) { [weak self] _ in self?.endTrial() }
        RunLoop.main.add(timer, forMode: .common)
        trialTimer = timer
        NotificationCenter.default.post(name: Self.trialDidChange, object: self)
    }

    /// Ends the try, if one is playing. Main thread only.
    package func endTrial() {
        trialTimer?.invalidate()
        trialTimer = nil
        guard trialState != nil else { return }
        trialState = nil
        NotificationCenter.default.post(name: Self.trialDidChange, object: self)
    }

    /// The ambience to play now: the one being tried, else the chosen one, or nil for none.
    package func playingAmbience(_ settings: WriterSettings) -> Ambience? {
        if let trial, trial.kind == .ambience, let tried = ambiences.first(where: { $0.id == trial.id }) { return tried }
        return settings.ambientSound ? ambience(for: settings.ambientChoice) : nil
    }

    /// The keystroke set being tried, if any.
    package var triedKeystrokes: KeystrokeSet? {
        guard let trial, trial.kind == .keystrokes else { return nil }
        return keystrokeSets.first { $0.id == trial.id }
    }

    // MARK: Packs in the panel

    /// Whether the panel shows a row of pack tabs: only once there's more than Fallow's own.
    package var showsPackTabs: Bool { packs.count > 1 }

    /// Whether a pack's tab carries the new-pack dot: it's new, and its page hasn't been opened.
    package func marksNew(_ pack: Pack, _ settings: WriterSettings) -> Bool {
        showsPackTabs && pack.isNew && !settings.openedPacks.contains(pack.id)
    }

    /// Whether the sound button carries the dot: a new pack the panel hasn't been opened on since.
    package func hasUnnoticedPack(_ settings: WriterSettings) -> Bool {
        showsPackTabs && packs.contains { $0.isNew && !settings.noticedPacks.contains($0.id) }
    }

    /// The panel opened: its new packs have been noticed, so the sound button's dot goes.
    package func noticeNewPacks(_ settings: WriterSettings) {
        let new = Set(packs.filter(\.isNew).map(\.id))
        if !new.isSubset(of: settings.noticedPacks) { settings.noticedPacks.formUnion(new) }
    }

    /// A pack's page was opened: its tab's dot goes.
    package func openedPage(of pack: Pack, _ settings: WriterSettings) {
        if pack.isNew, !settings.openedPacks.contains(pack.id) { settings.openedPacks.insert(pack.id) }
    }

    /// The pack the panel opens on: the chosen scene's, or Fallow's own for Drift.
    package func openingPack(_ settings: WriterSettings) -> Pack {
        pack(containing: resolvedSceneID(settings.sceneChoice)) ?? packs[0]
    }

    /// The panel's "Now:" line: the scene, ambient sound and keystroke sounds in use, from any pack.
    package func nowPlaying(_ settings: WriterSettings) -> String {
        let scene = scene(for: settings.sceneChoice)?.title ?? "Drift"
        let ambient = settings.ambientSound ? ambience(for: settings.ambientChoice).title : "Ambient off"
        let keys = settings.keystrokeSounds ? keystrokeSet(for: settings.keystrokeChoice).title : "Keystrokes off"
        return [scene, ambient, keys].joined(separator: " · ")
    }

    // MARK: Lookup

    public func isUnlocked(_ pack: Pack) -> Bool { access.isUnlocked(pack) }

    /// The pack an item id belongs to.
    public func pack(containing id: String) -> Pack? {
        packs.first { pack in
            pack.scenes.contains { $0.id == id } || pack.ambiences.contains { $0.id == id }
                || pack.keystrokeSets.contains { $0.id == id }
        }
    }

    /// Whether an item can be chosen: it exists and its pack is unlocked. Drift always can.
    public func isAvailable(_ id: String) -> Bool {
        if id == Self.driftID { return true }
        return pack(containing: id).map(isUnlocked) ?? false
    }

    /// Every scene, ambience and keystroke set, locked ones included, for menus.
    public var scenes: [Scenery] { packs.flatMap(\.scenes) }
    public var ambiences: [Ambience] { packs.flatMap(\.ambiences) }
    public var keystrokeSets: [KeystrokeSet] { packs.flatMap(\.keystrokeSets) }

    /// The scenes Drift moves through: every unlocked one.
    package var driftScenes: [Scenery] {
        let available = scenes.filter { isAvailable($0.id) }
        return available.isEmpty ? [BuiltIn.paper] : available
    }

    /// The scene to show for a saved id, or Fallow's default. Nil means Drift.
    /// Whether a saved id shows a night-only scene, so its window should be dark.
    public func isNightOnly(_ id: String) -> Bool { scene(for: id)?.nightOnly ?? false }

    package func scene(for id: String) -> Scenery? {
        if id == Self.driftID { return nil }
        return scenes.first { $0.id == id && isAvailable(id) } ?? BuiltIn.paper
    }

    package func ambience(for id: String) -> Ambience {
        ambiences.first { $0.id == id && isAvailable(id) } ?? BuiltIn.lowField
    }

    package func keystrokeSet(for id: String) -> KeystrokeSet {
        keystrokeSets.first { $0.id == id && isAvailable(id) } ?? BuiltIn.marimba
    }

    /// The id a saved choice actually plays as, after falling back.
    package func resolvedSceneID(_ id: String) -> String { scene(for: id)?.id ?? Self.driftID }
}

// MARK: Choosing

extension Library {
    /// Chooses a scene, or Drift. One from a locked pack isn't chosen; its pack is offered instead.
    package func chooseScene(_ id: String, in settings: WriterSettings) {
        guard unlockIfNeeded(id) else { return }
        settings.sceneChoice = id
    }

    /// Chooses an ambient sound and turns ambient sound on, or turns it off for nil.
    package func chooseAmbience(_ id: String?, in settings: WriterSettings) {
        guard let id else { settings.ambientSound = false; return }
        guard unlockIfNeeded(id) else { return }
        settings.ambientChoice = id
        settings.ambientSound = true
    }

    /// Chooses keystroke sounds and turns them on, or turns them off for nil.
    package func chooseKeystrokes(_ id: String?, in settings: WriterSettings) {
        guard let id else { settings.keystrokeSounds = false; return }
        guard unlockIfNeeded(id) else { return }
        settings.keystrokeChoice = id
        settings.keystrokeSounds = true
    }

    /// The scene after the chosen one (or before it, for a step of -1) among those that can be
    /// chosen, with Drift last. Wraps around.
    package func scene(after id: String, by step: Int) -> String {
        let ids = scenes.map(\.id).filter(isAvailable) + [Self.driftID]
        return Self.cycle(ids, from: resolvedSceneID(id), by: step)
    }

    /// The ambient sound after the one playing (nil when it's off) among those that can be
    /// chosen, with Off last. Wraps around.
    package func ambience(after id: String?, by step: Int) -> String? {
        let ids: [String?] = ambiences.map(\.id).filter(isAvailable) + [nil]
        return Self.cycle(ids, from: id.map { ambience(for: $0).id }, by: step)
    }

    private static func cycle<ID: Equatable>(_ ids: [ID], from current: ID, by step: Int) -> ID {
        let index = ids.firstIndex(of: current) ?? 0
        return ids[((index + step) % ids.count + ids.count) % ids.count]
    }

    /// True if the item can be used now; otherwise asks for its pack to be unlocked.
    private func unlockIfNeeded(_ id: String) -> Bool {
        if isAvailable(id) { return true }
        if let pack = pack(containing: id) { access.requestUnlock(pack) }
        return false
    }
}
