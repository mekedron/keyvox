import Foundation

/// Swipe to delete words: a finger sliding left from delete deletes whole words before the cursor,
/// live, one more for each step farther left, with a light haptic for each, and sliding back right
/// puts them back in order (`KeyboardDeleteSwipeTracker`, `KeyboardDeleteSwipeSession`). The swipe
/// takes over from the delete key's press, putting back what the press deleted, and lifting, the
/// system taking the touch, or another finger landing keeps what is deleted then; a host offers no
/// undo to the keyboard, so a swipe never leaves words half taken. While searching emoji it works on
/// the search's text, as delete does there. With the setting off, while the field may not be read
/// yet, while a change to the latest dictation lands, or while the microphone records with its strip
/// or panel showing, a finger on delete only deletes and repeats.
extension KeyboardViewController {
    func handleDeleteSwipe(_ event: KeyboardDeleteSwipeEvent) -> Bool {
        switch event {
        case .armed:
            return armDeleteSwipe()
        case let .began(words):
            return beginDeleteSwipe(words: words)
        case let .words(words):
            changeDeleteSwipe(toWords: words)
            return true
        case .ended:
            endDeleteSwipe()
            return true
        }
    }

    /// Ends the delete swipe under way, keeping what it deleted, and, unless the keyboard is going
    /// away, brings typing up to date with the text it left: suggestions, autocorrection, the shift
    /// state, and the latest dictation's state, as a held delete's word deletion does.
    func endDeleteSwipe(updatesTyping: Bool = true) {
        guard let deleteSwipe else { return }
        self.deleteSwipe = nil
        deleteSwipe.session.commit()
        if updatesTyping, deleteSwipe.editsField, deleteSwipe.session.hasBegun {
            handleTypingContextChange()
        }
    }

    private func deleteSwipeIsAllowed(isEnabled: Bool) -> Bool {
        KeyboardDeleteSwipe.isAllowed(
            isEnabled: isEnabled,
            canReadField: awaitsFieldState == false,
            isApplyingDictationChange: dictationChangeController.isApplyingChange,
            isRecordingWithMicrophone: micRecording.showsHoldStrip || micRecording.showsPanel
        )
    }

    /// A finger landed on delete: reads the text its press is about to delete from, the field's or
    /// the emoji search's. Returns false when the finger may not swipe, leaving delete as it was.
    private func armDeleteSwipe() -> Bool {
        endDeleteSwipe()
        guard deleteSwipeIsAllowed(isEnabled: appSettingsStore.isDeleteSwipeEnabled) else { return false }
        let editsField = emojiPanel != .searching
        let text: any KeyboardDeleteSwipeText
        if editsField {
            // A swiped word still being decoded goes in before the text is read, as it does before
            // the press deletes.
            finishPendingSwipe()
            // Delete takes a selection away whole, which no word puts back.
            guard textInputController.selectedText?.isEmpty ?? true else { return false }
            text = textInputController
        } else {
            text = KeyboardEmojiSearchDeleteSwipeText(controller: self)
        }
        guard let session = KeyboardDeleteSwipeSession(text: text) else { return false }
        deleteSwipe = (session, editsField)
        // Read as each finger lands, so distances changed in the KeyVox app apply to the next one.
        rootContainerView?.keyGridView.deleteSwipeDistances = appSettingsStore.deleteSwipeDistances
        return true
    }

    /// The finger slid far enough left: the swipe takes over from the press. Returns false, changing
    /// nothing, when it cannot.
    private func beginDeleteSwipe(words: Int) -> Bool {
        guard let deleteSwipe, deleteSwipeIsAllowed(isEnabled: true) else {
            self.deleteSwipe = nil
            return false
        }
        if deleteSwipe.editsField {
            // As for a held delete's word deletion, a swipe being decided or decoded goes in first.
            finishPendingSwipe()
        }
        guard let deleted = deleteSwipe.session.begin(words: words) else {
            self.deleteSwipe = nil
            return false
        }
        if deleteSwipe.editsField {
            dismissRescuedDictation()
        }
        if deleted > 0 {
            interactionHaptics.emitLightIfEnabled()
        }
        return true
    }

    /// Deletes or puts back words until the swipe deletes `words`. A dictation change landing or the
    /// microphone recording meanwhile ends the swipe where it is.
    private func changeDeleteSwipe(toWords words: Int) {
        guard let deleteSwipe else { return }
        guard deleteSwipeIsAllowed(isEnabled: true) else {
            endDeleteSwipe()
            return
        }
        if deleteSwipe.session.setDeletedWords(words) > 0 {
            interactionHaptics.emitLightIfEnabled()
        }
    }
}

/// The emoji search's text, which delete edits while searching, for a delete swipe made there.
private final class KeyboardEmojiSearchDeleteSwipeText: KeyboardDeleteSwipeText {
    private weak var controller: KeyboardViewController?

    init(controller: KeyboardViewController) {
        self.controller = controller
    }

    var textBeforeCursor: String? {
        controller?.emojiSearchText
    }

    func deleteCharactersBackward(_ count: Int) {
        guard let controller else { return }
        controller.setEmojiSearchText(String(controller.emojiSearchText.dropLast(count)))
    }

    func insertExactly(_ text: String) {
        guard let controller else { return }
        controller.setEmojiSearchText(controller.emojiSearchText + text)
    }
}
