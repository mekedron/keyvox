import Foundation

/// Gets keyboard dictation's microphone capture ready without holding up the keyboard. The
/// capture's web view takes long enough to build on the main thread (about 80 ms for the first in
/// the simulator, a few times that on an iPhone) that building it as the keyboard appears would
/// delay its first frame, and building it right after would hold up the first keys typed. It is
/// built once the keyboard has shown and gone untouched for a moment instead, every key pressed
/// before then putting it off again, or as soon as the microphone is pressed, whichever comes
/// first; a dictation started before either gets ready as it starts.
extension KeyboardViewController {
    /// How long the keys stay untouched after the keyboard appears, or after the last key press,
    /// before the capture is built.
    static let dictationPreparationIdleDelay: TimeInterval = 0.4

    /// Builds the capture once the keyboard has been idle for `dictationPreparationIdleDelay`.
    func scheduleDictationPreparation() {
        dictationPreparation?.cancel()
        dictationPreparation = nil
        guard isPresentationBound, isDictationPrepared == false else { return }
        let preparation = DispatchWorkItem { [weak self] in
            self?.prepareDictationIfIdle()
        }
        dictationPreparation = preparation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dictationPreparationIdleDelay, execute: preparation)
    }

    /// A key was pressed: the capture waits until the keys are idle again.
    func deferDictationPreparation() {
        guard dictationPreparation != nil else { return }
        scheduleDictationPreparation()
    }

    /// Builds the capture now, as when the microphone is pressed.
    func prepareDictationNow() {
        cancelDictationPreparation()
        guard isPresentationBound, isDictationPrepared == false else { return }
        isDictationPrepared = true
        KeyboardPerformanceLog.shared.noteMemory(.dictationPrepare)
        dictationController.prepareStandaloneDictation()
    }

    func cancelDictationPreparation() {
        dictationPreparation?.cancel()
        dictationPreparation = nil
    }

    /// The keyboard went away: the next presentation prepares again.
    func resetDictationPreparation() {
        cancelDictationPreparation()
        isDictationPrepared = false
    }

    private func prepareDictationIfIdle() {
        dictationPreparation = nil
        guard extensionHostIsActive else { return }
        // A finger still on the keys, holding one, swiping, or moving the cursor, or the emoji
        // page, which scrolls and has no microphone, puts it off again.
        if rootContainerView?.keyGridView.touchSessions.isEmpty == false || emojiPanel != .closed {
            scheduleDictationPreparation()
            return
        }
        prepareDictationNow()
    }
}
