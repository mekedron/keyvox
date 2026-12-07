import Foundation
import Testing
import UIKit
@testable import KeyVox_iOS

/// Full-Screen Dictation's settings, panel status, layout, and screens.
@MainActor
struct KeyboardDictationOnlyTests {
    @Test func fullScreenDictationIsOnAndItsOptionsFollowIt() {
        let suiteName = "KeyboardDictationOnlyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let store = KeyboardAppSettingsStore(defaults: defaults)

        #expect(store.isFullScreenDictationEnabled)
        #expect(store.isDictationLivePreviewEnabled)
        #expect(store.isDictationTypeWhileSpeakingEnabled == false)
        #expect(store.isDictationOnlyKeyboardEnabled == false)

        defaults.set(true, forKey: UserDefaultsKeys.dictationOnlyKeyboardEnabled)
        defaults.set(true, forKey: UserDefaultsKeys.dictationTypeWhileSpeakingEnabled)
        #expect(store.isDictationOnlyKeyboardEnabled)
        #expect(store.isDictationTypeWhileSpeakingEnabled)

        // Type While Speaking needs the words while speaking.
        defaults.set(false, forKey: UserDefaultsKeys.dictationLivePreviewEnabled)
        #expect(store.isDictationTypeWhileSpeakingEnabled == false)
        defaults.set(true, forKey: UserDefaultsKeys.dictationLivePreviewEnabled)

        // Both options need Full-Screen Dictation.
        defaults.set(false, forKey: UserDefaultsKeys.fullScreenDictationEnabled)
        #expect(store.isDictationOnlyKeyboardEnabled == false)
        #expect(store.isDictationTypeWhileSpeakingEnabled == false)
    }

    @Test func statusFollowsTheDictation() {
        #expect(KeyboardDictationOnlyStatus.resolve(state: .idle, warningText: nil, showsInsertedConfirmation: false) == .ready)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .waitingForApp, warningText: nil, showsInsertedConfirmation: false) == .starting)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .startingDictation, warningText: nil, showsInsertedConfirmation: false) == .starting)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .recording, warningText: nil, showsInsertedConfirmation: false) == .listening)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .transcribing, warningText: nil, showsInsertedConfirmation: false) == .transcribing)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .dictationStartFailed, warningText: nil, showsInsertedConfirmation: false) == .startFailed)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .speaking, warningText: nil, showsInsertedConfirmation: false) == .speaking)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .idle, warningText: nil, showsInsertedConfirmation: true) == .inserted)
    }

    @Test func warningShowsOnlyWhileIdleAndComesBeforeTheDoneConfirmation() {
        #expect(
            KeyboardDictationOnlyStatus.resolve(state: .idle, warningText: "Install", showsInsertedConfirmation: true)
                == .warning("Install")
        )
        #expect(
            KeyboardDictationOnlyStatus.resolve(state: .recording, warningText: "Install", showsInsertedConfirmation: false)
                == .listening
        )
        #expect(KeyboardDictationOnlyStatus.warning("Install").title == "Install")
        #expect(KeyboardDictationOnlyStatus.warning("Install").isWarning)
        #expect(KeyboardDictationOnlyStatus.startFailed.isWarning)
        #expect(KeyboardDictationOnlyStatus.stoppedTextMoved.isWarning)
        #expect(KeyboardDictationOnlyStatus.ready.isWarning == false)
    }

    @Test func liveWordsShowOnlyWhileListeningOrTranscribing() {
        #expect(KeyboardDictationOnlyStatus.listening.showsLivePreview)
        #expect(KeyboardDictationOnlyStatus.transcribing.showsLivePreview)
        #expect(KeyboardDictationOnlyStatus.ready.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.inserted.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.starting.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.stoppedTextMoved.showsLivePreview == false)
    }

    // MARK: - E10: the panel follows the keyboard's size

    @Test func panelMeasurementsFollowItsHeight() {
        #expect(KeyboardDictationOnlyLayout.keyRowHeight(height: 260) == KeyboardDictationOnlyLayout.keyRowHeight)
        #expect(KeyboardDictationOnlyLayout.keyRowHeight(height: 170) == KeyboardDictationOnlyLayout.compactKeyRowHeight)
        #expect(KeyboardDictationOnlyLayout.microphoneDiameter(room: 400) == KeyboardDictationOnlyLayout.largestMicrophoneDiameter)
        #expect(KeyboardDictationOnlyLayout.microphoneDiameter(room: 20) == KeyboardDictationOnlyLayout.smallestMicrophoneDiameter)
        #expect(KeyboardDictationOnlyLayout.previewLineCount(room: 10, lineHeight: 20) == 1)
        #expect(KeyboardDictationOnlyLayout.previewLineCount(room: 65, lineHeight: 20) == 3)
        #expect(KeyboardDictationOnlyLayout.previewLineCount(room: 900, lineHeight: 20) == KeyboardDictationOnlyLayout.maximumPreviewLineCount)
    }

    @Test func panelFitsEveryKeyboardSize() {
        let view = KeyboardDictationOnlyView()
        // Upright, on its side, under Display Zoom, and on iPad.
        let sizes: [(CGSize, CGFloat)] = [
            (CGSize(width: 390, height: 291), 1),
            (CGSize(width: 844, height: 207), 1),
            (CGSize(width: 320, height: 262), 0.9),
            (CGSize(width: 1024, height: 398), 1),
        ]
        for (size, scale) in sizes {
            for mode in [KeyboardDictationOnlyView.Mode.home, .session] {
                view.frame = CGRect(origin: .zero, size: size)
                view.apply(KeyboardDictationOnlyView.Content(
                    mode: mode,
                    status: mode == .session ? .listening : .ready,
                    showsCancel: mode == .session,
                    showsNextKeyboardKey: true,
                    sizeScale: scale
                ))
                view.applyLivePreview("one two three four five six seven eight nine ten eleven twelve")
                view.layoutIfNeeded()
                for subview in view.subviews where !subview.isHidden {
                    #expect(view.bounds.contains(subview.frame.integral.insetBy(dx: 1, dy: 1)), "\(type(of: subview)) at \(size) in \(mode)")
                }
            }
        }
    }

    @Test func latestLinesOfTheWordsShowWithAnEllipsis() {
        let font = UIFont.systemFont(ofSize: 17)
        let words = (1...60).map { "word\($0)" }.joined(separator: " ")

        let shown = KeyboardDictationPreviewText.latestLines(of: words, width: 200, lineCount: 2, font: font)

        #expect(shown.hasPrefix(KeyboardDictationPreviewText.ellipsis))
        #expect(shown.hasSuffix("word60"))
        let height = (shown as NSString).boundingRect(
            with: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: font],
            context: nil
        ).height
        #expect(ceil(height) <= ceil(font.lineHeight * 2) + 1)
        #expect(KeyboardDictationPreviewText.latestLines(of: "Short words", width: 200, lineCount: 2, font: font) == "Short words")
        let longWord = String(repeating: "a", count: 300)
        let shownWord = KeyboardDictationPreviewText.latestLines(of: longWord, width: 100, lineCount: 1, font: font)
        #expect(shownWord.hasPrefix(KeyboardDictationPreviewText.ellipsis))
        #expect(shownWord.count < longWord.count)
    }

    @Test func sessionPanelHidesTheKeysThatEditText() {
        let view = KeyboardDictationOnlyView()
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 291)
        view.apply(KeyboardDictationOnlyView.Content(mode: .session, status: .listening, showsCancel: true, showsNextKeyboardKey: false))
        view.layoutIfNeeded()
        let visibleKeys = view.subviews.compactMap { $0 as? KeyboardDictationOnlyKeyButton }.filter { !$0.isHidden }
        #expect(visibleKeys.isEmpty)

        view.apply(KeyboardDictationOnlyView.Content(mode: .session, status: .listening, showsCancel: true, showsNextKeyboardKey: true))
        view.layoutIfNeeded()
        let keys = view.subviews.compactMap { $0 as? KeyboardDictationOnlyKeyButton }.filter { !$0.isHidden }
        #expect(keys.count == 1)
        #expect(keys.first === view.nextKeyboardKey)

        view.apply(KeyboardDictationOnlyView.Content(mode: .home, status: .ready))
        view.layoutIfNeeded()
        #expect(view.subviews.compactMap { $0 as? KeyboardDictationOnlyKeyButton }.filter { !$0.isHidden }.count == 4)
    }

    // MARK: - Screens

    @Test func dictationScreenOpensOnlyWithFullScreenDictationAndTheOptionOn() {
        var mode = KeyboardDictationPanelMode()
        mode.configure(isFullScreenEnabled: true, opensOnDictationScreen: false)
        #expect(mode.showsPanel == false)
        #expect(mode.currentOrigin == .keyboard)

        mode.configure(isFullScreenEnabled: true, opensOnDictationScreen: true)
        #expect(mode.showsDictationScreen)
        #expect(mode.currentOrigin == .dictationScreen)

        mode.configure(isFullScreenEnabled: false, opensOnDictationScreen: true)
        #expect(mode.showsPanel == false)
    }

    @Test func sessionReturnsToTheScreenItStartedFromOrTheKeyboardAfterAStop() {
        var mode = KeyboardDictationPanelMode()
        mode.configure(isFullScreenEnabled: true, opensOnDictationScreen: true)

        mode.sessionBegan(from: .dictationScreen)
        #expect(mode.showsPanel)
        #expect(mode.showsDictationScreen == false)
        mode.sessionEnded(returningTo: .origin)
        #expect(mode.showsDictationScreen)

        mode.showKeyboard()
        mode.sessionBegan(from: .keyboard)
        mode.sessionEnded(returningTo: .origin)
        #expect(mode.showsPanel == false)

        mode.keyboardAppeared()
        mode.sessionBegan(from: .dictationScreen)
        mode.sessionEnded(returningTo: .keyboard)
        #expect(mode.showsPanel == false)
    }

    @Test func selectingTextOrARescuedDictationShowsTheKeyboard() {
        var mode = KeyboardDictationPanelMode()
        mode.configure(isFullScreenEnabled: true, opensOnDictationScreen: true)
        mode.selectionChanged(selectedText: nil)
        #expect(mode.showsDictationScreen)
        mode.selectionChanged(selectedText: "word")
        #expect(mode.showsDictationScreen == false)

        mode.keyboardAppeared()
        mode.rescuedDictationOffered()
        #expect(mode.showsDictationScreen == false)

        // Offered during a dictation from the dictation screen, the keyboard shows once it ends.
        mode.keyboardAppeared()
        mode.sessionBegan(from: .dictationScreen)
        mode.rescuedDictationOffered()
        #expect(mode.showsPanel)
        mode.sessionEnded(returningTo: .origin)
        #expect(mode.showsPanel == false)
    }

    @Test func micTapGateIgnoresTapsWhileTranscribingAndRightAfterAnother() {
        var gate = KeyboardMicTapGate()
        let start = gate.allowsTap(in: .idle, at: 10)
        let secondTapOfADoubleTap = gate.allowsTap(in: .recording, at: 10.2)
        let stop = gate.allowsTap(in: .recording, at: 11)
        let whileTranscribing = gate.allowsTap(in: .transcribing, at: 13)
        let nextStart = gate.allowsTap(in: .idle, at: 14)

        #expect(start)
        #expect(secondTapOfADoubleTap == false)
        #expect(stop)
        #expect(whileTranscribing == false)
        #expect(nextStart)
    }

    @Test func controllerStartsWithTheKeys() {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)

        #expect(controller.showsDictationPanel == false)
    }
}
