import Foundation
import Testing
@testable import KeyVox_iOS

@MainActor
struct KeyboardDictationOnlyTests {
    @Test func dictationOnlySettingsDefaultToTypingKeysWithLiveWords() {
        let suiteName = "KeyboardDictationOnlyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let store = KeyboardAppSettingsStore(defaults: defaults)

        #expect(store.isDictationOnlyKeyboardEnabled == false)
        #expect(store.isDictationLivePreviewEnabled)

        defaults.set(true, forKey: UserDefaultsKeys.dictationOnlyKeyboardEnabled)
        defaults.set(false, forKey: UserDefaultsKeys.dictationLivePreviewEnabled)

        #expect(store.isDictationOnlyKeyboardEnabled)
        #expect(store.isDictationLivePreviewEnabled == false)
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
        #expect(KeyboardDictationOnlyStatus.ready.isWarning == false)
    }

    @Test func liveWordsShowOnlyWhileListeningOrTranscribing() {
        #expect(KeyboardDictationOnlyStatus.listening.showsLivePreview)
        #expect(KeyboardDictationOnlyStatus.transcribing.showsLivePreview)
        #expect(KeyboardDictationOnlyStatus.ready.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.inserted.showsLivePreview == false)
        #expect(KeyboardDictationOnlyStatus.starting.showsLivePreview == false)
    }

    @Test func dictationOnlyKeyboardIsShorterThanTheFullKeyboard() {
        let portrait = KeyboardDictationOnlyLayout.keyboardHeight(isLandscape: false)
        let landscape = KeyboardDictationOnlyLayout.keyboardHeight(isLandscape: true)

        #expect(portrait < KeyboardKeysMode.full.keyboardHeight(isLandscape: false))
        #expect(landscape < portrait)
        #expect(
            KeyboardDictationOnlyLayout.keyboardHeight(isLandscape: false, zoom: KeyboardDisplayZoom(sizeScale: 0.9))
                == portrait * 0.9
        )
    }

    @Test func controllerStartsWithTheKeys() {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)

        #expect(controller.isDictationOnly == false)
    }
}
