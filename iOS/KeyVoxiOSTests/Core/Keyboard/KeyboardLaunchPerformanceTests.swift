import Foundation
import KeyVoxPredictiveKeyboard
import QuartzCore
import Testing
import UIKit
@testable import KeyVox_iOS

/// Times the keyboard's launch path the way the system drives it: a controller is made, its view
/// loads and appears in a window at an iPhone's width, is laid out and committed as a frame, the
/// field's state is handed over, and the suggestions' engines finish loading. The first launch in
/// the test process is the cold one, before anything the keyboard loads once per process is
/// loaded; warm launches follow, both reopening the same controller and making a new one in the
/// same process, as the system does when the keyboard comes back in another app or after another
/// keyboard. Then letters and spaces are typed on the warm keyboard.
///
/// A measurement, not a check: it runs only when `KEYVOX_MEASURE_KEYBOARD_LAUNCH` is set, as with
/// `TEST_RUNNER_KEYVOX_MEASURE_KEYBOARD_LAUNCH=1 xcodebuild test … -only-testing:"KeyVox iOSTests/KeyboardLaunchPerformanceTests"`,
/// and prints one `KVPERF` line per figure, in milliseconds. Run it alone, so its cold launch is
/// the process's first keyboard.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["KEYVOX_MEASURE_KEYBOARD_LAUNCH"] != nil))
struct KeyboardLaunchPerformanceTests {
    /// Set to `profile` to wait a few seconds before the cold launch, for a profiler to attach,
    /// and to launch warm many more times, or to `profile-typing` to wait as long and then type
    /// many more keys.
    private static let mode = ProcessInfo.processInfo.environment["KEYVOX_MEASURE_KEYBOARD_LAUNCH"]
    private static let isProfiling = mode == "profile" || mode == "profile-typing"
    private static let warmLaunchCount = mode == "profile" ? 300 : mode == "profile-typing" ? 3 : 30
    private static let typingRounds = mode == "profile-typing" ? 10 : 3
    private static let typedText = Array("the quick brown fox jumps over the lazy dog ")

    @Test func launchAndTypingTimes() async throws {
        let window = try makeWindow()
        defer { window.isHidden = true }
        if Self.isProfiling {
            print("KVPERF profiling.pid \(ProcessInfo.processInfo.processIdentifier)")
            try await Task.sleep(for: .seconds(6))
        }

        let footprintBefore = Self.physicalFootprint()
        let (cold, coldController) = launch(in: window)
        report("cold", cold)
        let suggestionsReady = await waitForSuggestions(of: coldController, since: cold.start)
        print("KVPERF cold.suggestionsReady \(Self.milliseconds(suggestionsReady))")
        print("KVPERF cold.footprintGrowthMB \(Double(Self.physicalFootprint() - footprintBefore) / 1_048_576)")

        // The same controller shown again, as in another field of the same app.
        var reopens: [Phases] = []
        for _ in 0..<Self.warmLaunchCount {
            dismiss(coldController)
            reopens.append(reopen(coldController, in: window))
        }
        report("reopen", Phases.median(reopens))

        // A new controller in the running process, as in another app or after another keyboard.
        dismiss(coldController)
        unmount(coldController)
        var warm: [Phases] = []
        var previous: KeyboardViewController?
        for _ in 0..<Self.warmLaunchCount {
            let (phases, controller) = launch(in: window)
            warm.append(phases)
            dismiss(controller)
            unmount(controller)
            previous = controller
        }
        report("warm", Phases.median(warm))
        _ = previous

        // Typing on a warm keyboard whose suggestions are loaded: first at a fast typist's pace,
        // with the main thread free between keys for the suggestions to arrive, then in a burst
        // with no pause at all, the worst case.
        let (_, typingController) = launch(in: window)
        _ = await waitForSuggestions(of: typingController, since: ContinuousClock.now)
        var letterTimes: [Duration] = []
        var spaceTimes: [Duration] = []
        for _ in 0..<Self.typingRounds {
            for character in Self.typedText {
                try await Task.sleep(for: .milliseconds(90))
                let time = type(character, on: typingController)
                if character == " " {
                    spaceTimes.append(time)
                } else {
                    letterTimes.append(time)
                }
            }
        }
        reportKeys("key.letter", letterTimes)
        reportKeys("key.space", spaceTimes)
        var burstTimes: [Duration] = []
        for _ in 0..<3 {
            for character in Self.typedText {
                burstTimes.append(type(character, on: typingController))
            }
        }
        reportKeys("key.burst", burstTimes)

        // The same text tapped through the key grid's touches, as fingers type it, at a fast
        // typist's pace, timed by the keyboard's own performance log from each touch to the end of
        // the main thread's turn that showed it.
        KeyboardPerformanceLog.shared.reset()
        let grid = try #require(typingController.rootContainerView?.keyGridView)
        for _ in 0..<Self.typingRounds {
            for character in Self.typedText {
                try await tap(character, on: grid)
            }
        }
        try await Task.sleep(for: .milliseconds(300))
        reportLog("touch")

        // Switching between two typing languages, as the language key does: the keys turning over
        // into the other layout and the suggestions starting over in the other language, timed until
        // the switch is laid out and committed, with time between switches for the engines to load.
        let defaults = try #require(UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID))
        let savedLanguages = defaults.object(forKey: UserDefaultsKeys.keyboardTypingLanguages)
        let savedActiveLanguage = defaults.object(forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        defaults.set(["en", "ru"], forKey: UserDefaultsKeys.keyboardTypingLanguages)
        typingController.adoptTypingLanguageSettings()
        try await Task.sleep(for: .milliseconds(500))
        var switchTimes: [Duration] = []
        for _ in 0..<(Self.isProfiling ? 20 : 8) {
            let start = ContinuousClock.now
            typingController.switchTypingLanguage(by: 1)
            typingController.view.window?.layoutIfNeeded()
            CATransaction.flush()
            switchTimes.append(ContinuousClock.now - start)
            try await Task.sleep(for: .milliseconds(700))
        }
        reportKeys("languageSwitch", switchTimes)
        defaults.set(savedLanguages, forKey: UserDefaultsKeys.keyboardTypingLanguages)
        defaults.set(savedActiveLanguage, forKey: UserDefaultsKeys.keyboardActiveTypingLanguage)
        typingController.adoptTypingLanguageSettings()
        print("KVPERF footprintMB \(Double(Self.physicalFootprint()) / 1_048_576)")
        dismiss(typingController)
        unmount(typingController)

        // The microphone capture's web view, which a keyboard with Full Access prepares; the test
        // host has no Full Access, so it is timed here on its own: the first web view of the
        // process, as in a keyboard's first, then another, as each new keyboard controller makes.
        let prepared = makeCapture(in: window)
        var start = ContinuousClock.now
        prepared.prepare()
        print("KVPERF dictation.capturePrepare \(Self.milliseconds(ContinuousClock.now - start))")
        let second = makeCapture(in: window)
        start = ContinuousClock.now
        second.prepare()
        print("KVPERF dictation.capturePrepareAgain \(Self.milliseconds(ContinuousClock.now - start))")
        second.cancel()

        // A press to the capture answering it, by recording or, where the device cannot record
        // (the simulator), by reporting it could not: with the page prepared ahead, and with a
        // capture that has not prepared, which builds its web view and loads its page first.
        try await Task.sleep(for: .seconds(3))
        reportPress("prepared", await timeToAnswer(prepared))
        prepared.cancel()
        try await Task.sleep(for: .seconds(1))
        let unprepared = makeCapture(in: window)
        reportPress("unprepared", await timeToAnswer(unprepared))
        unprepared.cancel()
    }

    private func reportPress(_ name: String, _ answer: (time: Duration, recorded: Bool)?) {
        print("KVPERF mic.pressToAnswer.\(name) \(answer.map { Self.milliseconds($0.time) } ?? "-1")")
        print("KVPERF mic.recorded.\(name) \(answer?.recorded == true ? 1 : 0)")
    }

    private func makeCapture(in window: UIWindow) -> KeyboardMicrophoneCapture {
        KeyboardMicrophoneCapture(
            mount: { window.addSubview($0) },
            microphoneSelection: KeyboardMicrophoneSelection(prefersBuiltInMicrophone: { false })
        )
    }

    /// Starts `capture` and returns how long it took to answer, and whether it is recording; nil
    /// when it never answered.
    private func timeToAnswer(_ capture: KeyboardMicrophoneCapture) async -> (time: Duration, recorded: Bool)? {
        var answer: (at: ContinuousClock.Instant, recorded: Bool)?
        capture.onStarted = { answer = (ContinuousClock.now, true) }
        capture.onFailure = { answer = (ContinuousClock.now, false) }
        capture.onBusy = { answer = (ContinuousClock.now, false) }
        let start = ContinuousClock.now
        capture.start()
        let deadline = start + .seconds(10)
        while answer == nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        return answer.map { ($0.at - start, $0.recorded) }
    }

    private struct Phases {
        var start = ContinuousClock.now
        var initialize = Duration.zero
        var viewDidLoad = Duration.zero
        var viewWillAppear = Duration.zero
        var layout = Duration.zero
        var firstFrame = Duration.zero
        var viewDidAppear = Duration.zero
        var fieldReady = Duration.zero

        /// From being asked for to the first frame committed.
        var toFirstFrame: Duration {
            initialize + viewDidLoad + viewWillAppear + layout + firstFrame
        }

        /// From being asked for to taking keys in the field.
        var toInteractive: Duration {
            toFirstFrame + viewDidAppear + fieldReady
        }

        static func median(_ all: [Phases]) -> Phases {
            func median(_ path: KeyPath<Phases, Duration>) -> Duration {
                let sorted = all.map { $0[keyPath: path] }.sorted()
                return sorted[sorted.count / 2]
            }
            var result = Phases()
            result.initialize = median(\.initialize)
            result.viewDidLoad = median(\.viewDidLoad)
            result.viewWillAppear = median(\.viewWillAppear)
            result.layout = median(\.layout)
            result.firstFrame = median(\.firstFrame)
            result.viewDidAppear = median(\.viewDidAppear)
            result.fieldReady = median(\.fieldReady)
            return result
        }
    }

    private func launch(in window: UIWindow) -> (Phases, KeyboardViewController) {
        var phases = Phases()
        var lap = ContinuousClock.now
        phases.start = lap
        func next() -> Duration {
            let now = ContinuousClock.now
            defer { lap = now }
            return now - lap
        }

        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        phases.initialize = next()
        controller.loadViewIfNeeded()
        phases.viewDidLoad = next()
        controller.viewWillAppear(false)
        phases.viewWillAppear = next()
        mount(controller, in: window)
        window.layoutIfNeeded()
        phases.layout = next()
        CATransaction.flush()
        phases.firstFrame = next()
        controller.viewDidAppear(false)
        phases.viewDidAppear = next()
        controller.textDidChange(nil)
        phases.fieldReady = next()
        return (phases, controller)
    }

    private func reopen(_ controller: KeyboardViewController, in window: UIWindow) -> Phases {
        var phases = Phases()
        var lap = ContinuousClock.now
        phases.start = lap
        func next() -> Duration {
            let now = ContinuousClock.now
            defer { lap = now }
            return now - lap
        }

        controller.viewWillAppear(false)
        phases.viewWillAppear = next()
        controller.view.isHidden = false
        window.layoutIfNeeded()
        phases.layout = next()
        CATransaction.flush()
        phases.firstFrame = next()
        controller.viewDidAppear(false)
        phases.viewDidAppear = next()
        controller.textDidChange(nil)
        phases.fieldReady = next()
        return phases
    }

    /// Types `character` and returns how long the keyboard took to take it and to lay out and
    /// commit what it changed.
    private func type(_ character: Character, on controller: KeyboardViewController) -> Duration {
        let kind: KeyboardKeyKind = character == " " ? .space : .character(String(character))
        let start = ContinuousClock.now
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
        return ContinuousClock.now - start
    }

    /// A finger on the screen at `point`, in the key grid's coordinates, at `time`.
    private final class Finger: UITouch {
        var point: CGPoint
        var time: TimeInterval
        weak var grid: UIView?

        init(point: CGPoint, time: TimeInterval, grid: UIView) {
            self.point = point
            self.time = time
            self.grid = grid
            super.init()
        }

        override func location(in view: UIView?) -> CGPoint {
            guard let view, let grid, view !== grid else { return point }
            return grid.convert(point, to: view)
        }

        override var timestamp: TimeInterval { time }
        override var view: UIView? { grid }
    }

    /// Taps `character`'s key, or the space bar, at its center: lands, holds as a quick tap does,
    /// lifts, and waits as a fast typist does before the next key, the main thread free meanwhile.
    private func tap(_ character: Character, on grid: KeyboardKeyGridView) async throws {
        let key = try #require(grid.keyViews.first { keyView in
            switch keyView.model.kind {
            case .space: character == " "
            case let .character(value): value.lowercased() == String(character)
            default: false
            }
        })
        let frame = key.convert(key.bounds, to: grid)
        let finger = Finger(point: CGPoint(x: frame.midX, y: frame.midY), time: CACurrentMediaTime(), grid: grid)
        grid.touchRouter.onTouchesBegan?([finger], UIEvent())
        try await Task.sleep(for: .milliseconds(40))
        finger.time = CACurrentMediaTime()
        grid.touchRouter.onTouchesEnded?([finger], UIEvent())
        try await Task.sleep(for: .milliseconds(60))
    }

    /// Prints the 50th and 95th percentile and the maximum of every kind the performance log timed.
    private func reportLog(_ name: String) {
        for (kind, summary) in KeyboardPerformanceLog.shared.summaries().sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            print(String(
                format: "KVPERF %@.%@ n=%d p50=%.3f p95=%.3f max=%.3f",
                name, kind.rawValue, summary.count, summary.p50, summary.p95, summary.max
            ))
        }
    }

    private func reportKeys(_ name: String, _ times: [Duration]) {
        let sorted = times.sorted()
        print("KVPERF \(name).median \(Self.milliseconds(sorted[sorted.count / 2]))")
        print("KVPERF \(name).p90 \(Self.milliseconds(sorted[sorted.count * 9 / 10]))")
        print("KVPERF \(name).max \(Self.milliseconds(sorted[sorted.count - 1]))")
    }

    private func dismiss(_ controller: KeyboardViewController) {
        controller.viewWillDisappear(false)
        controller.view.isHidden = true
        controller.viewDidDisappear(false)
        CATransaction.flush()
    }

    private func mount(_ controller: KeyboardViewController, in window: UIWindow) {
        let view: UIView = controller.view
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: window.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: window.bottomAnchor),
        ])
    }

    private func unmount(_ controller: KeyboardViewController) {
        controller.view.removeFromSuperview()
    }

    /// Waits until the suggestion bar first shows a suggestion, the sign the suggestions' engine
    /// has loaded, and returns how long after `start` it did.
    private func waitForSuggestions(of controller: KeyboardViewController, since start: ContinuousClock.Instant) async -> Duration {
        let shown = controller.predictionCoordinator.onBarChange
        var readyAt: ContinuousClock.Instant?
        controller.predictionCoordinator.onBarChange = { bar in
            shown?(bar)
            if bar != .empty, readyAt == nil {
                readyAt = ContinuousClock.now
            }
        }
        controller.predictionCoordinator.refresh(allowsAutocorrection: true)
        let deadline = ContinuousClock.now + .seconds(20)
        while readyAt == nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        controller.predictionCoordinator.onBarChange = shown
        return (readyAt ?? deadline) - start
    }

    private func makeWindow() throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // An iPhone 17 Pro in portrait.
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.windowLevel = .alert + 1
        window.isHidden = false
        return window
    }

    private func report(_ name: String, _ phases: Phases) {
        let figures: [(String, Duration)] = [
            ("init", phases.initialize),
            ("viewDidLoad", phases.viewDidLoad),
            ("viewWillAppear", phases.viewWillAppear),
            ("layout", phases.layout),
            ("firstFrameCommit", phases.firstFrame),
            ("viewDidAppear", phases.viewDidAppear),
            ("fieldReady", phases.fieldReady),
            ("toFirstFrame", phases.toFirstFrame),
            ("toInteractive", phases.toInteractive),
        ]
        for (figure, duration) in figures {
            print("KVPERF \(name).\(figure) \(Self.milliseconds(duration))")
        }
    }

    private static func milliseconds(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        return String(format: "%.3f", Double(seconds) * 1000 + Double(attoseconds) / 1e15)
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
