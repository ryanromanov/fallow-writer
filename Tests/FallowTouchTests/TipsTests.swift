#if os(iOS)
import SwiftUI
import Testing
@testable import FallowTouch

/// The tips page and the line shown once on first launch.
@Suite @MainActor struct TipsTests {
    func freshDefaults() -> UserDefaults {
        let name = "FallowTouchTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// A screen whose hint is in the state `defaults` says. UIKit shows the controller as if it
    /// had appeared, which would schedule the real hint, so it's put on screen with the hint
    /// done and the state put back afterwards; each test then asks for the hint itself.
    func screen(_ defaults: UserDefaults) -> (WriterViewController, UIWindow) {
        let hint = FirstRunHint(defaults: defaults)
        let wasNeeded = hint.isNeeded
        hint.markDone()
        let controller = WriterViewController(settings: freshSettings(), hintDefaults: defaults)
        let window = onScreen(controller.view)
        if wasNeeded { hint.reset() }
        return (controller, window)
    }

    @Test func tipsSayWhatTheScreenDoesNot() {
        let text = Tips.all(device: "iPhone", inICloud: true).map(\.text).joined(separator: " ")
        #expect(text.contains("saves as you write"))
        #expect(text.contains("two fingers"))
        #expect(text.contains("Keyboard Feedback"))
    }

    @Test func tipsNameWhereDocumentsAre() {
        let inICloud = Tips.all(device: "iPad", inICloud: true).first { $0.title == "Your documents" }?.text
        #expect(inICloud?.contains("iCloud Drive › Fallow") == true)
        let onDevice = Tips.all(device: "iPad", inICloud: false).first { $0.title == "Your documents" }?.text
        #expect(onDevice?.contains("On My iPad › Fallow") == true)
        #expect(onDevice?.contains("iCloud") == false)
    }

    @Test func tipsPageFitsAPhone() {
        let page = UIHostingController(rootView: TipsView(
            settings: freshSettings(), tips: Tips.all(device: "iPhone", inICloud: true), done: {}))
        let height = page.sizeThatFits(in: CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude)).height
        #expect(height > 300)
    }

    /// It appears once, and counts as shown from then on, even at the next launch.
    @Test func hintShowsOnce() async throws {
        let defaults = freshDefaults()
        let (controller, window) = screen(defaults)
        controller.showFirstRunHint(after: 0, staying: 60)
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.hintLabel?.text == FirstRunHint.text)
        #expect(!FirstRunHint(defaults: defaults).isNeeded)

        let (next, nextWindow) = screen(defaults)
        next.showFirstRunHint(after: 0, staying: 60)
        try await Task.sleep(for: .milliseconds(200))
        #expect(next.hintLabel == nil)
        _ = (window, nextWindow)
    }

    /// Typing before it appears keeps it away this time, but not for good.
    @Test func typingFirstSkipsItThisTime() async throws {
        let defaults = freshDefaults()
        let (controller, window) = screen(defaults)
        controller.showFirstRunHint(after: 0.3, staying: 60)
        controller.textView.text = "A"
        controller.textViewDidChange(controller.textView)
        try await Task.sleep(for: .milliseconds(600))
        #expect(controller.hintLabel == nil)
        #expect(FirstRunHint(defaults: defaults).isNeeded)
        _ = window
    }

    /// Typing while it shows takes it away.
    @Test func typingTakesItAway() async throws {
        let (controller, window) = screen(freshDefaults())
        controller.showFirstRunHint(after: 0, staying: 60)
        try await Task.sleep(for: .milliseconds(200))
        #expect(controller.hintLabel != nil)
        controller.textView.text = "A"
        controller.textViewDidChange(controller.textView)
        #expect(controller.hintLabel == nil)
        _ = window
    }

    /// Someone who has swiped is never shown it.
    @Test func swipingMeansNoHint() async throws {
        let defaults = freshDefaults()
        let (controller, window) = screen(defaults)
        controller.showFirstRunHint(after: 0.3, staying: 60)
        controller.dismissHint(markingDone: true)
        try await Task.sleep(for: .milliseconds(600))
        #expect(controller.hintLabel == nil)
        #expect(!FirstRunHint(defaults: defaults).isNeeded)
        _ = window
    }
}
#endif
