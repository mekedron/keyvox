import Foundation
import KeyVoxKeyboardThemes
import Testing
import UIKit
@testable import KeyVox_iOS

/// The dictation settings the keyboard reads, and Full-Screen Dictation's panel: its status,
/// layout, and fill, and how the keyboard shows it.
@MainActor
struct KeyboardDictationOnlyTests {
    @Test func fullScreenDictationAndTypeWhileSpeakingAreTwoIndependentSettings() {
        let suiteName = "KeyboardDictationOnlyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let store = KeyboardAppSettingsStore(defaults: defaults)

        #expect(store.isFullScreenDictationEnabled)
        #expect(store.isDictationTypeWhileSpeakingEnabled == false)

        defaults.set(true, forKey: UserDefaultsKeys.dictationTypeWhileSpeakingEnabled)
        #expect(store.isDictationTypeWhileSpeakingEnabled)

        // Type While Speaking works with Full-Screen Dictation off.
        defaults.set(false, forKey: UserDefaultsKeys.fullScreenDictationEnabled)
        #expect(store.isFullScreenDictationEnabled == false)
        #expect(store.isDictationTypeWhileSpeakingEnabled)

        // The retired settings change nothing.
        defaults.set(false, forKey: UserDefaultsKeys.retiredDictationLivePreviewEnabled)
        defaults.set(true, forKey: UserDefaultsKeys.retiredDictationOnlyKeyboardEnabled)
        #expect(store.isDictationTypeWhileSpeakingEnabled)
        #expect(store.isFullScreenDictationEnabled == false)
    }

    @Test func statusFollowsTheDictation() {
        #expect(KeyboardDictationOnlyStatus.resolve(state: .idle) == .starting)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .waitingForApp) == .starting)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .startingDictation) == .starting)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .recording) == .listening)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .transcribing) == .transcribing)
        #expect(KeyboardDictationOnlyStatus.resolve(state: .dictationStartFailed) == .startFailed)

        #expect(KeyboardDictationOnlyStatus.startFailed.isWarning)
        #expect(KeyboardDictationOnlyStatus.stoppedTextMoved.isWarning)
        #expect(KeyboardDictationOnlyStatus.listening.isWarning == false)
    }

    @Test func liveWordsShowOnlyWhileListeningOrTranscribing() {
        #expect(KeyboardDictationOnlyStatus.listening.showsLivePreview)
        #expect(KeyboardDictationOnlyStatus.transcribing.showsLivePreview)
        #expect(KeyboardDictationOnlyStatus.starting.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.startFailed.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.stoppedTextMoved.showsLivePreview == false)
    }

    // MARK: - E10: the panel follows the keyboard's size

    @Test func panelMeasurementsFollowItsHeight() {
        #expect(KeyboardDictationOnlyLayout.keyRowHeight(height: 260) == KeyboardDictationOnlyLayout.keyRowHeight)
        #expect(KeyboardDictationOnlyLayout.keyRowHeight(height: 170) == KeyboardDictationOnlyLayout.compactKeyRowHeight)
        #expect(KeyboardDictationOnlyLayout.microphoneDiameter(room: 400) == KeyboardDictationOnlyLayout.largestMicrophoneDiameter)
        #expect(KeyboardDictationOnlyLayout.microphoneDiameter(room: 20) == KeyboardDictationOnlyLayout.smallestMicrophoneDiameter)
        #expect(KeyboardDictationOnlyLayout.cancelDiameter(microphoneDiameter: 84) < 84)
        #expect(KeyboardDictationOnlyLayout.cancelDiameter(microphoneDiameter: 44) == KeyboardDictationOnlyLayout.smallestCancelDiameter)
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
            for showsGlobe in [false, true] {
                view.frame = CGRect(origin: .zero, size: size)
                view.apply(KeyboardDictationOnlyView.Content(
                    status: .listening,
                    showsCancel: true,
                    showsNextKeyboardKey: showsGlobe,
                    sizeScale: scale
                ))
                view.applyLivePreview("one two three four five six seven eight nine ten eleven twelve")
                view.layoutIfNeeded()
                for subview in view.subviews where !subview.isHidden {
                    #expect(view.bounds.contains(subview.frame.integral.insetBy(dx: 1, dy: 1)), "\(type(of: subview)) at \(size)")
                }
                let keys = view.visibleRowKeys
                for (key, next) in zip(keys, keys.dropFirst()) {
                    #expect(key.frame.maxX <= next.frame.minX, "keys overlap at \(size)")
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

    // MARK: - The panel

    @Test func panelKeepsDeleteSpaceAndReturnWhileDictating() {
        let view = KeyboardDictationOnlyView()
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 291)
        for status in [KeyboardDictationOnlyStatus.starting, .listening, .transcribing] {
            view.apply(KeyboardDictationOnlyView.Content(status: status, showsCancel: true, showsNextKeyboardKey: false))
            view.layoutIfNeeded()
            #expect(view.visibleRowKeys.count == 3, "\(status)")
            #expect(view.visibleRowKeys.contains { $0 === view.nextKeyboardKey } == false)
        }

        view.apply(KeyboardDictationOnlyView.Content(status: .listening, showsCancel: true, showsNextKeyboardKey: true))
        view.layoutIfNeeded()
        #expect(view.visibleRowKeys.count == 4)
        #expect(view.visibleRowKeys.first === view.nextKeyboardKey)
    }

    @Test func cancelSitsBesideTheStopButtonOnItsLine() {
        let view = KeyboardDictationOnlyView()
        for size in [CGSize(width: 390, height: 291), CGSize(width: 844, height: 207), CGSize(width: 1024, height: 398)] {
            view.frame = CGRect(origin: .zero, size: size)
            view.apply(KeyboardDictationOnlyView.Content(status: .listening, showsCancel: true))
            view.layoutIfNeeded()
            let cancel = view.cancelFrame
            let microphone = view.microphoneFrame

            #expect(abs(cancel.midY - microphone.midY) < 0.5, "\(size)")
            #expect(cancel.maxX < microphone.minX, "\(size)")
            #expect(cancel.width < microphone.width, "\(size)")
            #expect(cancel.width == cancel.height)
            // Below the status, which stays along the top.
            #expect(cancel.minY > 28, "\(size)")
        }
    }

    @Test func panelIsOpaqueInLightAndDarkForEveryTheme() throws {
        let view = KeyboardDictationOnlyView()
        var resolved: [UIColor] = []
        for style in [UIUserInterfaceStyle.light, .dark] {
            for theme in KeyboardThemeID.allCases {
                let traits = UITraitCollection { traits in
                    traits.userInterfaceStyle = style
                    traits.keyboardTheme = theme
                }
                let color = try #require(view.backgroundColor).resolvedColor(with: traits)
                var alpha: CGFloat = 0
                color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
                #expect(alpha == 1, "\(style) \(theme)")
                resolved.append(color)
            }
        }
        // Light and dark differ.
        #expect(resolved.first != resolved.last)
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

    // MARK: - The keyboard

    @Test func keyboardOpensWithTheKeys() {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)

        #expect(controller.showsDictationPanel == false)
        #expect(controller.rootContainerView?.isHidden == false)
        #expect(controller.dictationOnlyView?.isHidden == true)
    }

    @Test func panelHidesTheKeysAndToolbarUnderItAndTakesTheirTouches() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let root = try #require(controller.rootContainerView)
        let panel = try #require(controller.dictationOnlyView)

        controller.showsDictationPanel = true

        #expect(root.isHidden)
        #expect(root.isUserInteractionEnabled == false)
        #expect(controller.popupOverlayView?.isHidden == true)
        #expect(panel.isHidden == false)
        #expect(controller.view.subviews.last === panel)

        controller.showsDictationPanel = false

        #expect(root.isHidden == false)
        #expect(root.isUserInteractionEnabled)
        #expect(panel.isHidden)
    }
}
