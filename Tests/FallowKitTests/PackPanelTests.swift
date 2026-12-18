import AppKit
import Testing
@testable import FallowCore
@testable import FallowKit

/// The pack tabs' logic: which pack the panel opens on, the "Now:" line, and trying a locked
/// pack's sounds without choosing them.
@Suite @MainActor struct PackPanelTests {
    let tests = LibraryTests()

    static let fresh = Pack(id: "fresh", title: "Fresh", scenes: [Scenery(id: "freshScene", title: "Fresh Scene", light: LibraryTests.sample.light, dark: LibraryTests.sample.dark)], isNew: true)

    /// A new pack's tab has a dot until its page is opened; the sound button has one until the
    /// panel is opened. Both are remembered, and older packs never get one (D66).
    @Test func newPackDotsLastUntilSeen() {
        let (library, _) = tests.lockedLibrary()
        let settings = tests.settings()
        library.register(Self.fresh)
        #expect(library.packs.last?.isNew == true)
        #expect(library.hasUnnoticedPack(settings))

        let panel = AtmospherePanel(settings: settings, library: library)
        _ = panel.view
        #expect(panel.tabs.marked == [2])
        #expect(panel.tabs.buttons[2].accessibilityLabel() == "Fresh, new")
        panel.viewWillAppear()
        #expect(!library.hasUnnoticedPack(settings))
        #expect(panel.tabs.marked == [2])

        panel.tabs.buttons[2].performClick(nil)
        #expect(panel.tabs.marked.isEmpty && settings.openedPacks == ["fresh"])
        let again = AtmospherePanel(settings: settings, library: library)
        _ = again.view
        #expect(again.tabs.marked.isEmpty)
    }

    /// The sound button's dot shows while a new pack waits, and goes once the panel has been opened.
    @Test func soundButtonDotFollowsTheNewPack() {
        _ = NSApplication.shared
        let (library, _) = tests.lockedLibrary()
        library.register(Self.fresh)
        let settings = tests.settings()
        let controller = WriterWindowController(settings: settings)
        controller.writerView.backgroundView.library = library
        settings.fontSize = settings.fontSize + 1  // any change refreshes the window
        #expect(!controller.writerView.newPackDot.isHidden)
        library.noticeNewPacks(settings)
        #expect(controller.writerView.newPackDot.isHidden)
    }

    @Test func noDotWithoutTabs() {
        let library = Library()
        let settings = tests.settings()
        #expect(!library.hasUnnoticedPack(settings))
    }

    @Test func tabsShowOnlyWithMoreThanFallow() {
        #expect(!Library().showsPackTabs)
        #expect(tests.lockedLibrary().0.showsPackTabs)
    }

    /// The scene's pack, since the scene is the choice most in view; Drift opens on Fallow's.
    @Test func opensOnTheScenesPack() {
        let (library, access) = tests.lockedLibrary()
        let settings = tests.settings()
        access.unlocked.insert("extra")
        settings.sceneChoice = "sample"
        settings.ambientChoice = "lowField"
        #expect(library.openingPack(settings).id == "extra")
        settings.sceneChoice = Library.driftID
        #expect(library.openingPack(settings).id == "fallow")
        // A locked scene falls back to Paper, so the panel opens where Paper is.
        access.unlocked.remove("extra")
        settings.sceneChoice = "sample"
        #expect(library.openingPack(settings).id == "fallow")
    }

    @Test func nowLineNamesWhatsInUse() {
        let (library, access) = tests.lockedLibrary()
        let settings = tests.settings()
        access.unlocked.insert("extra")
        settings.sceneChoice = "sample"
        settings.ambientChoice = "hum"
        settings.ambientSound = true
        settings.keystrokeSounds = false
        #expect(library.nowPlaying(settings) == "Sample · Hum · Keystrokes off")
        settings.sceneChoice = Library.driftID
        settings.ambientSound = false
        settings.keystrokeSounds = true
        settings.keystrokeChoice = "click"
        #expect(library.nowPlaying(settings) == "Drift · Ambient off · Click")
    }

    /// A try plays the locked sound and changes nothing that's saved.
    @Test func tryingChangesNoSettings() {
        let (library, access) = tests.lockedLibrary()
        let settings = tests.settings()
        settings.ambientSound = false
        let before = (settings.ambientChoice, settings.ambientSound, settings.keystrokeChoice, settings.keystrokeSounds)
        library.startTrial("hum", in: settings)
        #expect(library.trial?.id == "hum")
        #expect(library.playingAmbience(settings)?.id == "hum")
        #expect(library.trialEnds.map { $0.timeIntervalSinceNow > 25 } == true)
        library.startTrial("click", in: settings)
        #expect(library.trial?.kind == .keystrokes)
        #expect(library.playingAmbience(settings) == nil)
        #expect(library.triedKeystrokes?.id == "click")
        library.endTrial()
        #expect(library.trial == nil && library.triedKeystrokes == nil)
        #expect((settings.ambientChoice, settings.ambientSound, settings.keystrokeChoice, settings.keystrokeSounds) == before)
        #expect(access.requested.isEmpty)
    }

    /// Only locked sounds can be tried: an unlocked one, a scene or an unknown id does nothing.
    @Test func onlyLockedSoundsCanBeTried() {
        let (library, _) = tests.lockedLibrary()
        let settings = tests.settings()
        for id in ["lowField", "marimba", "sample", "nope"] {
            library.startTrial(id, in: settings)
            #expect(library.trial == nil)
        }
    }

    /// Buying the pack during a try keeps what was being tried, as the choice.
    @Test func buyingDuringATryChoosesIt() {
        let (library, access) = tests.lockedLibrary()
        let settings = tests.settings()
        settings.ambientSound = false
        library.startTrial("hum", in: settings)
        access.unlocked.insert("extra")
        library.changed()
        #expect(library.trial == nil)
        #expect(settings.ambientChoice == "hum" && settings.ambientSound)
    }

    @Test func trialsPostWhenTheyStartAndEnd() {
        let (library, _) = tests.lockedLibrary()
        let settings = tests.settings()
        var posts = 0
        let token = NotificationCenter.default.addObserver(forName: Library.trialDidChange, object: library, queue: nil) { _ in posts += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        library.startTrial("hum", in: settings)
        library.endTrial()
        library.endTrial()
        #expect(posts == 2)
    }

    @Test func demoTypesASentence() {
        let steps = SoundEngine.demo
        #expect(steps.count > 20)
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.1 < $1.1 })
        #expect(steps.last!.1 < 8)
    }
}
