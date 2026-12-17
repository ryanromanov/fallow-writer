import AppKit
import Testing
@testable import FallowCore
@testable import FallowKit

/// Locks every pack but Fallow's own until it's unlocked, and records what was offered.
final class TestAccess: PackAccess {
    var unlocked: Set<String> = ["fallow"]
    var requested: [String] = []

    func isUnlocked(_ pack: Pack) -> Bool { unlocked.contains(pack.id) }
    func requestUnlock(_ pack: Pack) { requested.append(pack.id) }
}

@Suite @MainActor struct LibraryTests {

    static let sample = Scenery(
        id: "sample", title: "Sample",
        light: ScenePalette(top: 0xF4F6F8, middle: 0xEAEEF2, bottom: 0xDDE3EA, glow: 0xFFFFFF, glowAlpha: 0.4),
        dark: ScenePalette(top: 0x1C2128, middle: 0x161A20, bottom: 0x101318, glow: 0xC8DCFF, glowAlpha: 0.08))
    static let hum = Ambience(id: "hum", title: "Hum") { LowField(sampleRate: $0) }
    static let click = KeystrokeSet(id: "click", title: "Click") { _ in [[0.1, 0.05, 0]] }
    static let extra = Pack(id: "extra", title: "Extra", scenes: [sample], ambiences: [hum], keystrokeSets: [click])

    func settings() -> WriterSettings {
        let name = "FallowLibrary-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return WriterSettings(defaults: defaults)
    }

    func lockedLibrary() -> (Library, TestAccess) {
        let library = Library()
        let access = TestAccess()
        library.access = access
        library.register(Self.extra)
        return (library, access)
    }

    /// A night-only scene darkens its window only once it can be shown.
    @Test func nightOnlyNeedsItsPack() {
        let night = Scenery(id: "night", title: "Night", night: Self.sample.dark)
        #expect(night.nightOnly && night.light == night.dark)
        #expect(!Self.sample.nightOnly)
        let library = Library()
        let access = TestAccess()
        library.access = access
        library.register(Pack(id: "nights", title: "Nights", scenes: [night]))
        #expect(!library.isNightOnly("night"))
        access.unlocked.insert("nights")
        #expect(library.isNightOnly("night"))
        #expect(!library.isNightOnly("paper"))
        #expect(!library.isNightOnly(Library.driftID))
    }

    /// Earlier versions saved these ids; they must keep meaning the same things.
    @Test func builtInIDsNeverChange() {
        let library = Library()
        #expect(library.scenes.map(\.id) == ["paper", "dusk", "mist", "meadow"])
        #expect(library.ambiences.map(\.id) == ["lowField", "wind"])
        #expect(library.keystrokeSets.map(\.id) == ["marimba"])
        #expect(Library.driftID == "drift")
    }

    @Test func scenesCycleThroughWhatCanBeChosenThenDrift() {
        let (library, access) = lockedLibrary()
        #expect(library.scene(after: "meadow", by: 1) == Library.driftID)
        #expect(library.scene(after: Library.driftID, by: 1) == "paper")
        #expect(library.scene(after: "paper", by: -1) == Library.driftID)
        access.unlocked.insert("extra")
        #expect(library.scene(after: "meadow", by: 1) == "sample")
        #expect(library.scene(after: "sample", by: -1) == "meadow")
    }

    @Test func ambiencesCycleThroughOff() {
        let (library, access) = lockedLibrary()
        #expect(library.ambience(after: "lowField", by: 1) == "wind")
        #expect(library.ambience(after: "wind", by: 1) == nil)
        #expect(library.ambience(after: nil, by: 1) == "lowField")
        #expect(library.ambience(after: nil, by: -1) == "wind")
        access.unlocked.insert("extra")
        #expect(library.ambience(after: "wind", by: 1) == "hum")
    }

    @Test func everythingIsOpenByDefault() {
        let library = Library()
        library.register(Self.extra)
        #expect(library.isAvailable("sample") && library.isAvailable("hum") && library.isAvailable("click"))
        #expect(library.driftScenes.map(\.id) == ["paper", "dusk", "mist", "meadow", "sample"])
    }

    @Test func lockedChoicesFallBack() {
        let (library, _) = lockedLibrary()
        #expect(!library.isAvailable("sample"))
        #expect(library.scene(for: "sample")?.id == "paper")
        #expect(library.ambience(for: "hum").id == "lowField")
        #expect(library.keystrokeSet(for: "click").id == "marimba")
        #expect(library.scene(for: "gone")?.id == "paper")
        #expect(library.scene(for: Library.driftID) == nil)
        #expect(!library.driftScenes.contains { $0.id == "sample" })
    }

    @Test func choosingLockedOffersThePack() {
        let (library, access) = lockedLibrary()
        let settings = settings()
        library.chooseScene("sample", in: settings)
        library.chooseAmbience("hum", in: settings)
        #expect(settings.sceneChoice == "paper" && settings.ambientChoice == "lowField")
        #expect(access.requested == ["extra", "extra"])

        access.unlocked.insert("extra")
        library.changed()
        library.chooseScene("sample", in: settings)
        library.chooseKeystrokes("click", in: settings)
        #expect(settings.sceneChoice == "sample" && settings.keystrokeChoice == "click")
        #expect(library.driftScenes.last?.id == "sample")
    }

    @Test func takenIDsAreSkipped() {
        let library = Library()
        library.register(Pack(id: "copy", title: "Copy", scenes: [
            Scenery(id: "paper", title: "Other Paper", light: Self.sample.light, dark: Self.sample.dark),
            Scenery(id: Library.driftID, title: "Fake Drift", light: Self.sample.light, dark: Self.sample.dark),
        ]))
        #expect(library.scenes.map(\.title) == ["Paper", "Dusk", "Mist", "Meadow"])
    }

    /// A locked pack's page offers it: its scenes offer the pack, its sounds are tried without
    /// being chosen, and once it's bought the page chooses from it, keeping what was being tried.
    @Test func panelOffersLockedPacksAndUpdatesOnUnlock() {
        let (library, access) = lockedLibrary()
        let settings = settings()
        let panel = AtmospherePanel(settings: settings, library: library)
        _ = panel.view
        #expect(!panel.tabs.isHidden && panel.tabs.buttons.map(\.name) == ["Fallow", "Extra"])
        #expect(panel.shownPack.id == "fallow" && panel.tabs.buttons[0].isChosen)
        #expect(panel.sceneChoices.buttons.map(\.name) == ["Paper", "Dusk", "Mist", "Meadow", "Drift"])
        #expect(panel.nowLabel.stringValue == "Now: Paper · Low Field · Marimba")

        panel.tabs.buttons[1].performClick(nil)
        #expect(panel.shownPack.id == "extra" && panel.showsLockedPage)
        #expect(!panel.unlockButton.isHidden && panel.unlockButton.title == "Unlock")
        #expect(panel.unlockMenu().items.map(\.title) == ["Extra", "Everything"])
        #expect(panel.ambientChoices.buttons.map(\.name) == ["Hum"])
        #expect(panel.sceneChoices.buttons.allSatisfy { !$0.isLocked && !$0.isChosen })
        // No still for Sample, so its name stands in, and choosing it offers the pack.
        #expect(panel.previews.isHidden && !panel.sceneChoices.isHidden)
        panel.sceneChoices.buttons[0].performClick(nil)
        #expect(access.requested == ["extra"])
        #expect(settings.sceneChoice == "paper")

        panel.ambientChoices.buttons[0].performClick(nil)
        #expect(library.trial?.id == "hum")
        #expect(settings.ambientChoice == "lowField")
        #expect(panel.ambientChoices.buttons[0].isChosen && !panel.tryingLabel.isHidden)
        #expect(panel.tryingLabel.stringValue.hasPrefix("Trying Hum · 0:"))
        panel.unlockMenu().performActionForItem(at: 0)
        #expect(access.requested == ["extra", "extra"])

        access.unlocked.insert("extra")
        library.changed()
        #expect(!panel.showsLockedPage && panel.unlockButton.superview!.isHidden && panel.tryingLabel.isHidden)
        #expect(settings.ambientChoice == "hum" && panel.ambientChoices.buttons[0].isChosen)
        #expect(panel.ambientChoices.buttons.map(\.name) == ["Hum", "Off"])
        panel.sceneChoices.buttons[0].performClick(nil)
        #expect(settings.sceneChoice == "sample" && panel.sceneChoices.buttons[0].isChosen)
        #expect(panel.nowLabel.stringValue == "Now: Sample · Hum · Marimba")
    }

    /// Switching tabs or closing the panel ends a try; reopening opens on the scene's pack.
    @Test func triesEndWithThePage() {
        let (library, _) = lockedLibrary()
        let settings = settings()
        let panel = AtmospherePanel(settings: settings, library: library)
        _ = panel.view
        panel.tabs.buttons[1].performClick(nil)
        panel.keysChoices.buttons[0].performClick(nil)
        #expect(library.trial?.id == "click")
        panel.tabs.buttons[0].performClick(nil)
        #expect(library.trial == nil && panel.shownPack.id == "fallow")
        panel.tabs.buttons[1].performClick(nil)
        panel.keysChoices.buttons[0].performClick(nil)
        panel.viewWillDisappear()
        #expect(library.trial == nil)
    }

    /// The offer's alert closes the popover; a try keeps playing behind it, so buying keeps it.
    @Test func tryOutlastsThePanelWhileOffered() {
        let (library, access) = lockedLibrary()
        let settings = settings()
        let panel = AtmospherePanel(settings: settings, library: library)
        _ = panel.view
        panel.tabs.buttons[1].performClick(nil)
        panel.ambientChoices.buttons[0].performClick(nil)
        panel.unlockMenu().performActionForItem(at: 0)
        panel.viewWillDisappear()
        #expect(library.trial?.id == "hum")
        access.unlocked.insert("extra")
        library.changed()
        #expect(settings.ambientChoice == "hum" && settings.ambientSound)
    }

    /// Switching to a taller page grows the panel's size, which the popover follows. (A real
    /// popover in a test quits the test process early while reporting success, so none is shown.)
    @Test func panelSizeFollowsThePage() {
        let (library, _) = lockedLibrary()
        let panel = AtmospherePanel(settings: settings(), library: library)
        _ = panel.view
        let owned = panel.preferredContentSize
        panel.tabs.buttons[1].performClick(nil)
        let locked = panel.preferredContentSize
        #expect(locked.height > owned.height + 20)
        #expect(locked.width == owned.width)
        // Laid out at the tall page's size, as the popover leaves it, the short page still asks
        // for its own height.
        panel.view.setFrameSize(locked)
        panel.view.layoutSubtreeIfNeeded()
        panel.tabs.buttons[0].performClick(nil)
        #expect(panel.preferredContentSize == owned)
    }

    /// With the store's prices, the page buys the pack or everything directly.
    @Test func lockedPageShowsPricesAndBuys() async throws {
        final class Priced: PackAccess {
            var bought: [(String, Bool)] = []
            var offered = 0
            func isUnlocked(_ pack: Pack) -> Bool { pack.id == "fallow" }
            func requestUnlock(_ pack: Pack) { offered += 1 }
            func prices(for pack: Pack) async -> PackPrices? { PackPrices(pack: "$0.99", everything: "$2.99") }
            func buy(_ pack: Pack, everything: Bool) { bought.append((pack.id, everything)) }
        }
        let library = Library()
        let access = Priced()
        library.access = access
        library.register(Self.extra)
        let panel = AtmospherePanel(settings: settings(), library: library)
        _ = panel.view
        panel.tabs.buttons[1].performClick(nil)
        for _ in 0..<50 where panel.prices == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(panel.unlockButton.title == "Unlock")
        let menu = panel.unlockMenu()
        #expect(menu.items.map(\.title) == ["Extra · $0.99", "Everything · $2.99"])
        menu.performActionForItem(at: 0)
        menu.performActionForItem(at: 1)
        #expect(access.bought.map(\.0) == ["extra", "extra"] && access.bought.map(\.1) == [false, true])
        #expect(access.offered == 0)
    }

    /// Back on a shorter page, the panel asks for less room again, so the popover shrinks.
    @Test func panelShrinksBackForAShorterPage() {
        let (library, _) = lockedLibrary()
        let panel = AtmospherePanel(settings: settings(), library: library)
        _ = panel.view
        let short = panel.preferredContentSize
        #expect(short.height > 0)
        panel.tabs.buttons[1].performClick(nil)
        #expect(panel.preferredContentSize.height > short.height + 20)
        panel.tabs.buttons[0].performClick(nil)
        #expect(panel.preferredContentSize == short)
    }

    /// For a pack not yet on sale, the menu still prices Everything; choosing the pack offers it.
    @Test func everythingShowsWithoutThePacksPrice() async throws {
        final class Half: PackAccess {
            var offered = 0
            var bought: [Bool] = []
            func isUnlocked(_ pack: Pack) -> Bool { pack.id == "fallow" }
            func requestUnlock(_ pack: Pack) { offered += 1 }
            func prices(for pack: Pack) async -> PackPrices? { PackPrices(pack: nil, everything: "$2.99") }
            func buy(_ pack: Pack, everything: Bool) { bought.append(everything) }
        }
        let library = Library()
        let access = Half()
        library.access = access
        library.register(Self.extra)
        let panel = AtmospherePanel(settings: settings(), library: library)
        _ = panel.view
        panel.tabs.buttons[1].performClick(nil)
        for _ in 0..<50 where panel.prices == nil { try await Task.sleep(for: .milliseconds(20)) }
        let menu = panel.unlockMenu()
        #expect(menu.items.map(\.title) == ["Extra", "Everything · $2.99"])
        menu.performActionForItem(at: 0)
        menu.performActionForItem(at: 1)
        #expect(access.offered == 1 && access.bought == [true])
    }

    /// With only Fallow's own pack, there are no tabs and no "Now:" line: the panel as before.
    @Test func noTabsWithOnlyFallow() {
        let library = Library()
        let panel = AtmospherePanel(settings: settings(), library: library)
        _ = panel.view
        #expect(panel.tabs.isHidden && panel.nowLabel.isHidden)
        #expect(panel.unlockButton.superview!.isHidden && panel.previews.isHidden)
    }

    /// A locked pack whose scenes all have stills shows them in place of the scenes' names.
    @Test func lockedPageShowsStills() {
        let still = CGContext(data: nil, width: 264, height: 176, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        let scene = Scenery(id: "still", title: "Still", light: Self.sample.light, dark: Self.sample.dark, preview: { _ in still })
        let library = Library()
        library.access = TestAccess()
        library.register(Pack(id: "stills", title: "Stills", scenes: [scene, scene], ambiences: [Self.hum]))
        let panel = AtmospherePanel(settings: settings(), library: library)
        _ = panel.view
        panel.tabs.buttons[1].performClick(nil)
        // Only one of the two kept: the second shares the first's id.
        #expect(panel.previews.arrangedSubviews.count == 1)
        #expect(!panel.previews.isHidden && panel.sceneChoices.isHidden)
    }

    @Test func soundEngineLoadsTheChosenKeystrokeSet() throws {
        let library = Library()
        library.register(Self.extra)
        let settings = settings()
        settings.ambientSound = false
        settings.keystrokeChoice = "click"
        let sound = SoundEngine(settings: settings, library: library, offline: true)
        #expect(sound.keystrokeSetID == "click")
        settings.keystrokeChoice = "marimba"
        #expect(sound.keystrokeSetID == "marimba")
    }
}
