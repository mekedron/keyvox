import Foundation
import KeyVoxPredictiveKeyboard
import QuartzCore
import Testing
import UIKit
@testable import KeyVox_iOS

/// Times the main thread's share of the key presses the device profile found slowest, each on a
/// warm keyboard at an iPhone's width, laid out and committed as a frame after every press: letters
/// typed in English and in Russian, Shift turning every letter over, the page key going to 123 and
/// back, the suggestion bar showing new words and emoji, the Vibes button reading its style, and a
/// switch between two typing languages, with the memory that keeping both letter layouts takes.
///
/// A measurement, not a check: it runs only when `KEYVOX_MEASURE_KEY_PRESSES` is set, as with
/// `TEST_RUNNER_KEYVOX_MEASURE_KEY_PRESSES=1 xcodebuild test … -only-testing:"KeyVox iOSTests/KeyboardKeyPressPerformanceTests"`,
/// and prints one `KVPRESS` line per figure, in milliseconds.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["KEYVOX_MEASURE_KEY_PRESSES"] != nil))
struct KeyboardKeyPressPerformanceTests {
    /// Set to `profile` to press Shift and the page key many more times, for a profiler to sample.
    private static let isProfiling = ProcessInfo.processInfo.environment["KEYVOX_MEASURE_KEY_PRESSES"] == "profile"
    private static let englishText = Array("the quick brown fox jumps over the lazy dog ")
    private static let russianText = Array("съешь же ещё этих мягких французских булок да выпей чаю ")

    @Test func keyPressTimes() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.windowLevel = .alert + 1
        window.isHidden = false
        defer { window.isHidden = true }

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
        try await Task.sleep(for: .seconds(2))

        let defaults = try #require(UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID))
        let savedLanguages = defaults.object(forKey: UserDefaultsKeys.keyboardTypingLanguages)
        let savedActiveLanguage = defaults.object(forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        defer {
            defaults.set(savedLanguages, forKey: UserDefaultsKeys.keyboardTypingLanguages)
            defaults.set(savedActiveLanguage, forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
            controller.adoptTypingLanguageSettings()
        }
        defaults.set(["en", "ru"], forKey: UserDefaultsKeys.keyboardTypingLanguages)
        defaults.set("en", forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        controller.adoptTypingLanguageSettings()
        try await Task.sleep(for: .seconds(1))

        if Self.isProfiling {
            // Time for a profiler to attach.
            print("KVPRESS profiling.pid \(ProcessInfo.processInfo.processIdentifier)")
            try await Task.sleep(for: .seconds(6))
        }

        // Letters, in each language, at a fast typist's pace.
        let letterRounds = Self.isProfiling ? 12 : 3
        report("letters.en", try await typeText(Self.englishText, rounds: letterRounds, on: controller))
        controller.switchTypingLanguage(by: 1)
        try await Task.sleep(for: .seconds(1))
        report("letters.ru", try await typeText(Self.russianText, rounds: letterRounds, on: controller))
        controller.switchTypingLanguage(by: 1)
        try await Task.sleep(for: .seconds(1))

        // Shift turning the letters over and back.
        var shiftTimes: [Double] = []
        for _ in 0..<(Self.isProfiling ? 400 : 40) {
            shiftTimes.append(press(.shift, on: controller))
            try await Task.sleep(for: .milliseconds(60))
        }
        report("shift", shiftTimes)

        // The page key: to 123 and back to the letters.
        var toNumbers: [Double] = []
        var toLetters: [Double] = []
        for _ in 0..<(Self.isProfiling ? 300 : 30) {
            toNumbers.append(press(.numberSymbols, on: controller))
            try await Task.sleep(for: .milliseconds(60))
            toLetters.append(press(.abc, on: controller))
            try await Task.sleep(for: .milliseconds(60))
        }
        report("page.toNumbers", toNumbers)
        report("page.toLetters", toLetters)

        // The suggestion bar showing new words, then words with emoji.
        let bar = try #require(controller.rootContainerView?.suggestionBarView)
        let words = ["the", "they", "then", "there", "these", "this", "that", "than", "thank", "think",
                     "привет", "приветствие", "международный", "здравствуйте", "пожалуйста"]
        let emoji = ["😀", "❤️", "👍", "🎉", "🔥", "🙏", "😂", "🥰"]
        var barTimes: [Double] = []
        var emojiBarTimes: [Double] = []
        for index in 0..<120 {
            let item = { (offset: Int, kind: SuggestionBar.Kind) in
                SuggestionBar.Item(text: words[(index + offset) % words.count], kind: kind)
            }
            let withEmoji = index % 2 == 1
            let next = SuggestionBar(
                primary: item(1, index % 3 == 0 ? .autocorrection : .suggestion),
                leading: item(0, .typed),
                trailing: item(2, .suggestion),
                emoji: withEmoji ? [SuggestionBar.Item(text: emoji[index % emoji.count], kind: .suggestion)] : []
            )
            let start = CACurrentMediaTime()
            bar.apply(next)
            window.layoutIfNeeded()
            CATransaction.flush()
            let time = (CACurrentMediaTime() - start) * 1000
            if withEmoji { emojiBarTimes.append(time) } else { barTimes.append(time) }
            try await Task.sleep(for: .milliseconds(5))
        }
        report("bar.words", barTimes)
        report("bar.wordsAndEmoji", emojiBarTimes)

        // The Vibes button's style, read at every key press.
        var vibeTimes: [Double] = []
        for _ in 0..<100 {
            let start = CACurrentMediaTime()
            _ = controller.dictationChangeController.displayedVibeStyle
            vibeTimes.append((CACurrentMediaTime() - start) * 1000)
            try await Task.sleep(for: .milliseconds(1))
        }
        report("vibeStyle", vibeTimes)

        // Switching languages, the keys turning over into the other layout.
        let footprintBefore = Self.physicalFootprint()
        var switchTimes: [Double] = []
        for _ in 0..<8 {
            let start = CACurrentMediaTime()
            controller.switchTypingLanguage(by: 1)
            window.layoutIfNeeded()
            CATransaction.flush()
            switchTimes.append((CACurrentMediaTime() - start) * 1000)
            try await Task.sleep(for: .milliseconds(700))
        }
        report("languageSwitch", switchTimes)
        print(String(format: "KVPRESS languageSwitch.footprintGrowthMB %.2f", Double(Int64(Self.physicalFootprint()) - Int64(footprintBefore)) / 1_048_576))

        controller.viewWillDisappear(false)
        controller.view.isHidden = true
        controller.viewDidDisappear(false)
        controller.view.removeFromSuperview()
    }

    private func typeText(_ text: [Character], rounds: Int, on controller: KeyboardViewController) async throws -> [Double] {
        var times: [Double] = []
        for _ in 0..<rounds {
            for character in text {
                try await Task.sleep(for: .milliseconds(90))
                times.append(press(character == " " ? .space : .character(String(character)), on: controller))
            }
        }
        return times
    }

    /// Presses `kind` and returns how long the keyboard took to take it and to lay out and commit
    /// what it changed, in milliseconds.
    private func press(_ kind: KeyboardKeyKind, on controller: KeyboardViewController) -> Double {
        let start = CACurrentMediaTime()
        controller.handleKeyActivation(
            KeyboardKeyActivation(
                kind: kind,
                location: CGPoint(x: 100, y: 100),
                keyFrame: CGRect(x: 80, y: 80, width: 40, height: 40),
                timestamp: ProcessInfo.processInfo.systemUptime,
                isRepeat: false,
                isHeldKeyChoice: false
            )
        )
        controller.view.window?.layoutIfNeeded()
        CATransaction.flush()
        return (CACurrentMediaTime() - start) * 1000
    }

    private func report(_ name: String, _ times: [Double]) {
        let sorted = times.sorted()
        guard sorted.isEmpty == false else { return }
        print(String(
            format: "KVPRESS %@ n=%d p50=%.3f p90=%.3f max=%.3f",
            name, sorted.count, sorted[sorted.count / 2], sorted[sorted.count * 9 / 10], sorted[sorted.count - 1]
        ))
    }

    private static func physicalFootprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
