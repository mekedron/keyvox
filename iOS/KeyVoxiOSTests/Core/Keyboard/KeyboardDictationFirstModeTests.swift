import Foundation
import Testing
@testable import KeyVox_iOS

struct KeyboardDictationFirstModeTests {
    private func enabledMode() -> KeyboardDictationFirstMode {
        var mode = KeyboardDictationFirstMode()
        mode.setEnabled(true)
        return mode
    }

    @Test func offShowsTheKeyboardAndIgnoresEverything() {
        var mode = KeyboardDictationFirstMode()
        #expect(mode.showsDictation == false)

        mode.keyboardAppeared()
        mode.selectionChanged(selectedText: "word", isDictating: false)
        let switched = mode.microphoneTapped(in: .idle)
        #expect(switched == false)
        mode.rescuedDictationOffered(isDictating: false)
        #expect(mode.showsDictation == false)
    }

    @Test func turningOnStartsOnTheDictationScreen() {
        let mode = enabledMode()
        #expect(mode.showsDictation)
        #expect(mode.screen == .dictation)
    }

    @Test func keyboardKeyShowsTheKeyboard() {
        var mode = enabledMode()
        mode.showKeyboard()
        #expect(mode.showsDictation == false)
        #expect(mode.screen == .keyboard)
    }

    @Test func selectingTextShowsTheKeyboardAndClearingItStaysThere() {
        var mode = enabledMode()
        mode.selectionChanged(selectedText: "fix", isDictating: false)
        #expect(mode.screen == .keyboard)

        mode.selectionChanged(selectedText: nil, isDictating: false)
        mode.selectionChanged(selectedText: "", isDictating: false)
        #expect(mode.screen == .keyboard)
    }

    @Test func unknownOrEmptySelectionKeepsTheDictationScreen() {
        var mode = enabledMode()
        mode.selectionChanged(selectedText: nil, isDictating: false)
        mode.selectionChanged(selectedText: "", isDictating: false)
        #expect(mode.showsDictation)
    }

    @Test func selectingWhileDictatingKeepsTheDictationScreen() {
        var mode = enabledMode()
        mode.selectionChanged(selectedText: "word", isDictating: true)
        #expect(mode.showsDictation)
    }

    @Test func microphoneOnTheKeyboardGoesBackToDictating() {
        for state in [KeyboardState.idle, .dictationStartFailed, .recording, .transcribing, .waitingForApp, .startingDictation] {
            var mode = enabledMode()
            mode.showKeyboard()
            let switched = mode.microphoneTapped(in: state)
            #expect(switched, "\(state)")
            #expect(mode.showsDictation, "\(state)")
        }
    }

    @Test func microphoneWhileReadingAloudKeepsTheKeyboard() {
        for state in [KeyboardState.preparingPlayback, .speaking, .pausedSpeaking] {
            var mode = enabledMode()
            mode.showKeyboard()
            let switched = mode.microphoneTapped(in: state)
            #expect(switched == false, "\(state)")
            #expect(mode.screen == .keyboard, "\(state)")
        }
    }

    @Test func microphoneOnTheDictationScreenChangesNothing() {
        var mode = enabledMode()
        let switched = mode.microphoneTapped(in: .idle)
        #expect(switched == false)
        #expect(mode.showsDictation)
    }

    @Test func reappearingGoesBackToTheDictationScreen() {
        var mode = enabledMode()
        mode.showKeyboard()
        mode.keyboardAppeared()
        #expect(mode.showsDictation)
    }

    @Test func rescuedDictationShowsTheKeyboardUnlessDictating() {
        var mode = enabledMode()
        mode.rescuedDictationOffered(isDictating: true)
        #expect(mode.showsDictation)
        mode.rescuedDictationOffered(isDictating: false)
        #expect(mode.screen == .keyboard)
    }

    @Test func settingTheSameValueAgainKeepsTheScreen() {
        var mode = enabledMode()
        mode.showKeyboard()
        mode.setEnabled(true)
        #expect(mode.screen == .keyboard)
        mode.setEnabled(false)
        mode.setEnabled(true)
        #expect(mode.showsDictation)
    }

    @Test func dictatingStates() {
        #expect(KeyboardState.recording.isDictating)
        #expect(KeyboardState.transcribing.isDictating)
        #expect(KeyboardState.startingDictation.isDictating)
        #expect(KeyboardState.waitingForApp.isDictating)
        #expect(KeyboardState.idle.isDictating == false)
        #expect(KeyboardState.speaking.isDictating == false)
    }

    @Test func typeWhileSpeakingDefaultsOffAndNeedsTheWordsWhileSpeaking() {
        let suiteName = "KeyboardDictationFirstModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = KeyboardAppSettingsStore(defaults: defaults)

        defaults.set(true, forKey: UserDefaultsKeys.dictationOnlyKeyboardEnabled)
        #expect(settings.isDictationTypeWhileSpeakingEnabled == false)
        defaults.set(true, forKey: UserDefaultsKeys.dictationTypeWhileSpeakingEnabled)
        #expect(settings.isDictationTypeWhileSpeakingEnabled)
        defaults.set(false, forKey: UserDefaultsKeys.dictationLivePreviewEnabled)
        #expect(settings.isDictationTypeWhileSpeakingEnabled == false)
        defaults.set(true, forKey: UserDefaultsKeys.dictationLivePreviewEnabled)
        defaults.set(false, forKey: UserDefaultsKeys.dictationOnlyKeyboardEnabled)
        #expect(settings.isDictationTypeWhileSpeakingEnabled == false)
    }
}
