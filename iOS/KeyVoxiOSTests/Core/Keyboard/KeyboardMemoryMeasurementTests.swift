import Foundation
import KeyVoxEmoji
import KeyVoxPredictiveKeyboard
import QuartzCore
import Testing
import UIKit
@testable import KeyVox_iOS

/// Measures the keyboard's memory footprint after each thing that can grow it, the way the device
/// log records it (`KeyboardPerformanceLog`): a keyboard appearing with its suggestions loaded,
/// typing, a swipe, the emoji page and a scroll through every category, the suggestion bar showing
/// many different emoji, a switch to another typing language with typing and a swipe there, many
/// switches back and forth, many presentations each with a controller of its own as the system
/// makes them, and a memory warning.
///
/// A measurement, not a check: it runs only when `KEYVOX_MEASURE_MEMORY` is set, as with
/// `TEST_RUNNER_KEYVOX_MEASURE_MEMORY=1 xcodebuild test … -only-testing:"KeyVox iOSTests/KeyboardMemoryMeasurementTests"`,
/// and prints one `KVMEM` line per step, in megabytes: the footprint and its growth since the
/// test began. Run it alone, so the keyboard's first launch is the process's first.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["KEYVOX_MEASURE_MEMORY"] != nil))
struct KeyboardMemoryMeasurementTests {
    /// Set `KEYVOX_MEASURE_MEMORY` to `hold` to pause after each step for a memory tool.
    private static let holds = ProcessInfo.processInfo.environment["KEYVOX_MEASURE_MEMORY"] == "hold"
    private static let englishText = Array("the quick brown fox jumps over the lazy dog ")
    private static let russianText = Array("съешь же ещё этих мягких французских булок да выпей чаю ")

    nonisolated private static let mode = ProcessInfo.processInfo.environment["KEYVOX_MEASURE_MEMORY"]

    /// A long session, as the keyboard lives through in a messaging app: a new keyboard for each of
    /// many fields, with words typed in two languages in each, the footprint printed as it goes.
    /// Runs when `KEYVOX_MEASURE_MEMORY` is `long`.
    @Test(.enabled(if: mode == "long")) func footprintOverALongSession() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.windowLevel = .alert + 1
        window.isHidden = false
        defer { window.isHidden = true }
        let defaults = try #require(UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID))
        let savedLanguages = defaults.object(forKey: UserDefaultsKeys.keyboardTypingLanguages)
        let savedActiveLanguage = defaults.object(forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        defaults.set(["en", "ru"], forKey: UserDefaultsKeys.keyboardTypingLanguages)
        defaults.set("en", forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        defer {
            defaults.set(savedLanguages, forKey: UserDefaultsKeys.keyboardTypingLanguages)
            defaults.set(savedActiveLanguage, forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        }
        let start = Self.footprint()
        var keys = 0
        for field in 0..<40 {
            let controller = launch(in: window)
            try await Task.sleep(for: .milliseconds(300))
            for round in 0..<4 {
                let text = round % 2 == 0 ? Self.englishText : Self.russianText
                if round > 0 {
                    controller.switchTypingLanguage(by: 1)
                    try await Task.sleep(for: .milliseconds(200))
                }
                for character in text {
                    type(character, on: controller)
                    keys += 1
                    try await Task.sleep(for: .milliseconds(8))
                }
            }
            controller.switchTypingLanguage(by: 1)
            dismiss(controller)
            controller.view.removeFromSuperview()
            if field % 5 == 4 {
                try await Task.sleep(for: .milliseconds(800))
                let now = Self.footprint()
                print(String(format: "KVMEM long fields=%d keys=%d footprint=%.1f growth=%.1f", field + 1, keys, now / 1_048_576, (now - start) / 1_048_576))
            }
        }
    }

    @Test(.enabled(if: mode != "long")) func footprintByFeature() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.windowLevel = .alert + 1
        window.isHidden = false
        defer { window.isHidden = true }

        let defaults = try #require(UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID))
        let savedLanguages = defaults.object(forKey: UserDefaultsKeys.keyboardTypingLanguages)
        let savedActiveLanguage = defaults.object(forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        defaults.set(["en", "ru"], forKey: UserDefaultsKeys.keyboardTypingLanguages)
        defaults.set("en", forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        defer {
            defaults.set(savedLanguages, forKey: UserDefaultsKeys.keyboardTypingLanguages)
            defaults.set(savedActiveLanguage, forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        }

        let start = Self.footprint()
        func step(_ name: String) async {
            // Lets queued work and frees settle first.
            try? await Task.sleep(for: .milliseconds(600))
            let now = Self.footprint()
            print(String(format: "KVMEM %@ footprint=%.1f growth=%.1f", name, now / 1_048_576, (now - start) / 1_048_576))
            if Self.holds {
                // Time for `footprint` or `heap` to look at the process.
                print("KVMEM hold \(name) pid=\(ProcessInfo.processInfo.processIdentifier)")
                try? await Task.sleep(for: .seconds(20))
            }
        }

        let controller = launch(in: window)
        try await Task.sleep(for: .seconds(2))
        await step("launch")

        for _ in 0..<2 {
            for character in Self.englishText {
                type(character, on: controller)
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        await step("typing.en")

        try await swipe(["hello", "world", "there", "quick"], on: controller)
        await step("swipe.en")

        controller.openEmojiPage()
        window.layoutIfNeeded()
        CATransaction.flush()
        await step("emoji.open")
        let collection = try #require(controller.rootContainerView?.emojiPageView.collectionView)
        let width = max(1, collection.bounds.width)
        var offset: CGFloat = 0
        while offset < collection.contentSize.width {
            collection.setContentOffset(CGPoint(x: offset, y: 0), animated: false)
            collection.layoutIfNeeded()
            CATransaction.flush()
            offset += width
            try await Task.sleep(for: .milliseconds(20))
        }
        await step("emoji.scrolledAll")
        controller.emojiPanel = .closed
        controller.symbolPage = .letters
        window.layoutIfNeeded()
        CATransaction.flush()
        await step("emoji.closed")

        let bar = try #require(controller.rootContainerView?.suggestionBarView)
        let emoji = Array(KeyboardEmojiSections.shared.catalog.flatMap(\.emoji).prefix(300))
        for (index, item) in emoji.enumerated() {
            bar.apply(SuggestionBar(
                primary: SuggestionBar.Item(text: "word\(index)", kind: .suggestion),
                leading: nil,
                trailing: nil,
                emoji: [SuggestionBar.Item(text: item.text, kind: .suggestion)]
            ))
            window.layoutIfNeeded()
            CATransaction.flush()
        }
        bar.apply(.empty)
        await step("bar.300emoji")

        controller.switchTypingLanguage(by: 1)
        window.layoutIfNeeded()
        CATransaction.flush()
        try await Task.sleep(for: .seconds(1))
        await step("switch.ru")
        for _ in 0..<2 {
            for character in Self.russianText {
                type(character, on: controller)
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        await step("typing.ru")
        try await swipe(["привет"], on: controller, path: "ghbdtn")
        await step("swipe.ru")

        for _ in 0..<6 {
            controller.switchTypingLanguage(by: 1)
            window.layoutIfNeeded()
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(700))
            for character in "the ".prefix(4) {
                type(character, on: controller)
            }
        }
        await step("switch.x6")

        // A new controller each presentation, as the system makes one for each field in another app.
        dismiss(controller)
        controller.view.removeFromSuperview()
        weak var firstController = controller
        var released: [() -> AnyObject?] = []
        for round in 0..<12 {
            let next = launch(in: window)
            try await Task.sleep(for: .milliseconds(400))
            for character in "the quick ".prefix(10) {
                type(character, on: next)
            }
            try await Task.sleep(for: .milliseconds(200))
            dismiss(next)
            next.view.removeFromSuperview()
            weak var weakNext = next
            released.append { weakNext }
            if round == 0 || round == 5 || round == 11 {
                await step("presentations.\(round + 1)")
            }
        }
        try await Task.sleep(for: .seconds(1))
        let alive = released.filter { $0() != nil }.count + (firstController == nil ? 0 : 1)
        print("KVMEM controllersAlive \(alive) of \(released.count + 1)")

        let last = launch(in: window)
        try await Task.sleep(for: .seconds(1))
        await step("lastLaunch")
        UIApplication.shared.perform(Selector(("_performMemoryWarning")))
        last.didReceiveMemoryWarning()
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
        await step("memoryWarning")
        dismiss(last)
        last.view.removeFromSuperview()

        // Keyboard dictation's microphone capture, a web view each keyboard with Full Access
        // prepares once it shows; the test host has none, so it is made here on its own.
        var captures: [KeyboardMicrophoneCapture] = []
        for index in 0..<3 {
            let capture = KeyboardMicrophoneCapture(
                mount: { window.addSubview($0) },
                microphoneSelection: KeyboardMicrophoneSelection(prefersBuiltInMicrophone: { false })
            )
            capture.prepare()
            captures.append(capture)
            try await Task.sleep(for: .seconds(2))
            await step("dictation.capture\(index + 1)")
        }
        captures.forEach { $0.cancel() }
        captures.removeAll()
        for view in window.subviews { view.removeFromSuperview() }
        try await Task.sleep(for: .seconds(2))
        await step("dictation.released")
    }

    private func swipe(_ words: [String], on controller: KeyboardViewController, path: String? = nil) async throws {
        for word in words {
            let samples = try KeyboardSwipeTestPath.through(path ?? word)
            var done = false
            controller.predictionCoordinator.decodeSwipe(samples, wordCase: .asSpelled) { _ in done = true }
            let deadline = ContinuousClock.now + .seconds(10)
            while done == false, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            controller.predictionCoordinator.finishPendingSwipe()
            type(" ", on: controller)
        }
    }

    private func launch(in window: UIWindow) -> KeyboardViewController {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let view: UIView = controller.view
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: window.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: window.bottomAnchor),
        ])
        window.layoutIfNeeded()
        CATransaction.flush()
        controller.viewDidAppear(false)
        controller.textDidChange(nil)
        return controller
    }

    private func dismiss(_ controller: KeyboardViewController) {
        controller.viewWillDisappear(false)
        controller.view.isHidden = true
        controller.viewDidDisappear(false)
        CATransaction.flush()
    }

    private func type(_ character: Character, on controller: KeyboardViewController) {
        controller.handleKeyActivation(
            KeyboardKeyActivation(
                kind: character == " " ? .space : .character(String(character)),
                location: CGPoint(x: 100, y: 100),
                keyFrame: CGRect(x: 80, y: 80, width: 40, height: 40),
                timestamp: ProcessInfo.processInfo.systemUptime,
                isRepeat: false,
                isHeldKeyChoice: false
            )
        )
        controller.view.window?.layoutIfNeeded()
        CATransaction.flush()
    }

    private static func footprint() -> Double {
        Double(KeyboardPerformanceLog.physicalFootprint()?.current ?? 0)
    }
}
