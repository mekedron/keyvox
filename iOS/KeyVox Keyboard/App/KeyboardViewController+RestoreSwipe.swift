import Foundation

/// Swipe to restore words: after delete deleted something, a finger sliding right from Shift puts
/// the deleted words back, live, the last deleted first, one more for each step farther right, with
/// a light haptic for each, and sliding back left deletes them again (`KeyboardRestoreSwipeTracker`,
/// `KeyboardRestoreSwipeSession`). What delete deleted is remembered by the text input controller
/// (`KeyboardDeletedText`) only until anything else edits the field, and a finger on Shift may swipe
/// only while the same field has the keyboard and the text before the cursor still reads as the
/// deletion left it; otherwise what is remembered is forgotten and Shift is only Shift. Lifting, the system taking the touch, or another
/// finger landing keeps what is put back, and what is left can come back with the next swipe. With
/// the setting off, with nothing deleted to put back, in the emoji search, while the field may not be
/// read yet, while a change to the latest dictation lands, or while the microphone records with its
/// strip or panel showing, a finger on Shift works as it always has.
extension KeyboardViewController {
    func handleRestoreSwipe(_ event: KeyboardRestoreSwipeEvent) -> Bool {
        switch event {
        case .armed:
            return armRestoreSwipe()
        case let .began(words):
            return beginRestoreSwipe(words: words)
        case let .words(words):
            changeRestoreSwipe(toWords: words)
            return true
        case .ended:
            endRestoreSwipe()
            return true
        }
    }

    /// Ends the restore swipe under way, keeping what it put back, and, unless the keyboard is going
    /// away, brings typing up to date with the text it left: suggestions, autocorrection, the shift
    /// state, and the latest dictation's state.
    func endRestoreSwipe(updatesTyping: Bool = true) {
        guard let restoreSwipe else { return }
        self.restoreSwipe = nil
        restoreSwipe.commit()
        if updatesTyping, restoreSwipe.hasBegun {
            handleTypingContextChange()
        }
    }

    private func restoreSwipeIsAllowed(isEnabled: Bool) -> Bool {
        KeyboardDeleteSwipe.isAllowed(
            isEnabled: isEnabled,
            canReadField: awaitsFieldState == false,
            isApplyingDictationChange: dictationChangeController.isApplyingChange,
            isRecordingWithMicrophone: micRecording.showsHoldStrip || micRecording.showsPanel
        )
    }

    /// A finger landed on Shift: readies a swipe that puts back what delete deleted. Returns false,
    /// leaving Shift as it was, when there is nothing to put back; with nothing remembered the field
    /// is not read at all.
    private func armRestoreSwipe() -> Bool {
        endRestoreSwipe()
        guard textInputController.deletedText != nil,
              emojiPanel != .searching,
              restoreSwipeIsAllowed(isEnabled: appSettingsStore.isRestoreSwipeEnabled) else {
            return false
        }
        // A swiped word still being decoded goes in first, which forgets what delete deleted.
        finishPendingSwipe()
        guard let deletedText = textInputController.restorableDeletedText(),
              let session = KeyboardRestoreSwipeSession(text: textInputController, deletedText: deletedText) else {
            return false
        }
        restoreSwipe = session
        // Read as each finger lands, as the delete swipe reads them, so distances changed in the
        // KeyVox app apply to the next one.
        rootContainerView?.keyGridView.restoreSwipeDistances = appSettingsStore.deleteSwipeDistances
        return true
    }

    /// The finger slid far enough right: puts back the first words. Returns false, changing
    /// nothing, when it cannot now, and the finger stays a press of Shift.
    private func beginRestoreSwipe(words: Int) -> Bool {
        guard let restoreSwipe, restoreSwipeIsAllowed(isEnabled: true),
              let restored = restoreSwipe.begin(words: words) else {
            self.restoreSwipe = nil
            return false
        }
        dismissRescuedDictation()
        if restored > 0 {
            interactionHaptics.emitLightIfEnabled()
        }
        return true
    }

    /// Puts back words, or deletes again the last put back, until the swipe puts back `words`. A
    /// dictation change landing or the microphone recording meanwhile ends the swipe where it is.
    private func changeRestoreSwipe(toWords words: Int) {
        guard let restoreSwipe else { return }
        guard restoreSwipeIsAllowed(isEnabled: true) else {
            endRestoreSwipe()
            return
        }
        if restoreSwipe.setRestoredWords(words) > 0 {
            interactionHaptics.emitLightIfEnabled()
        }
    }
}
