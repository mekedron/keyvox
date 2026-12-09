import Foundation

/// The wording for the KeyVox keyboard's settings screen and the Keyboard row that opens it.
enum KeyboardSettingsCopy {
    static let screenTitle = String(localized: "Keyboard", comment: "Title of the KeyVox keyboard settings screen and of the Settings row that opens it.")
    static let screenDescription = String(localized: "Corrections, predictions, and layout for the KeyVox keyboard.", comment: "Description under the Keyboard row in Settings.")
    static let autoCapitalizationTitle = String(localized: "Auto-Capitalization", comment: "Keyboard settings toggle. Use the term the system keyboard settings use in this language.")
    static let autoCorrectionTitle = String(localized: "Auto-Correction", comment: "Keyboard settings toggle. Use the term the system keyboard settings use in this language.")
    static let capsLockTitle = String(localized: "Enable Caps Lock", comment: "Keyboard settings toggle. Use the term the system keyboard settings use in this language.")
    static let predictiveTextTitle = String(localized: "Predictive Text", comment: "Keyboard settings toggle. Use the term the system keyboard settings use in this language.")
    static let swipeTypingTitle = String(localized: "Swipe Typing", comment: "Keyboard settings toggle that lets the user type a word by sliding a finger across its letters.")
    static let adaptiveKeyTargetsTitle = String(localized: "Adaptive Key Targets", comment: "Keyboard settings toggle: the keyboard quietly makes the keys of letters the user is likely to type next a little easier to hit, without changing how the keys look.")
    static let adaptiveKeyTargetsDescription = String(localized: "Letters you’re likely to type next are a little easier to hit near the edges of their keys. The keys look the same. Delete a letter and the keys go back to normal until the word ends.", comment: "Description under the Adaptive Key Targets toggle: while typing a word, a tap near the edge between two letter keys goes to the letter the keyboard expects next, so those keys are slightly easier to hit; nothing on the keyboard looks different. After the user deletes a letter in a word, this stops until the word is finished.")
    static let deleteSwipeTitle = String(localized: "Swipe to Delete Words", comment: "Keyboard settings toggle that lets the user delete whole words by sliding a finger left from the keyboard's delete key.")
    static let deleteSwipeDescription = String(localized: "Slide left from the delete key to delete whole words, one more as you go. Slide back to bring them back.", comment: "Description under the Swipe to Delete Words toggle: sliding a finger left from the keyboard's delete key deletes the words before the cursor, one more word the farther the finger goes, and sliding back to the right restores them.")
    static let deleteSwipeStartTitle = String(localized: "Start After", comment: "Title of the Swipe to Delete Words slider that sets how far a finger slides left from the delete key before the first word is deleted.")
    static let deleteSwipeStartDescription = String(localized: "How far to slide before the first word goes. Longer keeps a press on delete from swiping by accident.", comment: "Description under the Start After slider of Swipe to Delete Words: the distance a finger slides left from the delete key before the first word is deleted; a longer distance keeps an ordinary press on delete from turning into a swipe by accident.")
    static let deleteSwipeWordTitle = String(localized: "Each Next Word", comment: "Title of the Swipe to Delete Words slider that sets how much farther a finger slides left for each further word deleted.")
    static let deleteSwipeWordDescription = String(localized: "How much farther to slide for each next word.", comment: "Description under the Each Next Word slider of Swipe to Delete Words: how much farther the finger slides left to delete one more word.")
    static let deleteSwipeResetTitle = String(localized: "Reset Distances", comment: "Button under the Swipe to Delete Words sliders that puts both distances back to the standard ones.")
    static let deleteSwipeSamplePlaceholder = String(localized: "Try it here", comment: "Placeholder of the field under the Swipe to Delete Words sliders where the user tries swiping from the keyboard's delete key.")
    static let deleteSwipeSample = String(localized: "Try swiping left from delete to remove these words one by one", comment: "Sample text in the field under the Swipe to Delete Words sliders, for the user to delete by sliding a finger left from the keyboard's delete key.")
    static let restoreSwipeTitle = String(localized: "Swipe to Restore Words", comment: "Keyboard settings toggle that lets the user bring back words they just deleted by sliding a finger right from the keyboard's Shift key.")
    static let restoreSwipeDescription = String(localized: "Deleted something by mistake? Slide right from Shift to bring the words back, one more as you go. Works until you type or move the cursor.", comment: "Description under the Swipe to Restore Words toggle: right after deleting text with the keyboard's delete key, sliding a finger right from the Shift key puts the deleted words back, one more word the farther the finger goes. It stops working once the user types something else or moves the cursor.")

    /// A swipe distance in points, as the sliders show it, such as “40 pt”.
    static func deleteSwipeDistanceValue(_ points: Double) -> String {
        String(localized: "\(Int(points.rounded())) pt", comment: "A distance in points on the Swipe to Delete Words sliders, such as “40 pt”. pt is the abbreviation for points.")
    }
    static let splitKeyboardTitle = String(localized: "Split Keyboard", comment: "Keyboard settings toggle, shown on foldable iPhones, that lets the keyboard split in two on the open inner display. Use the term the system keyboard settings use in this language.")
    static let splitKeyboardDescription = String(localized: "With your iPhone unfolded and sideways, spread two fingers on the keys to split them. Pinch to join them again.", comment: "Description under the Split Keyboard toggle: on an unfolded foldable iPhone held in landscape, spreading two fingers apart on the keys splits the keyboard in two, and pinching them together joins it again.")
    static let emojiKeyTitle = String(localized: "Emoji Key", comment: "Keyboard settings toggle that shows or hides the emoji key next to the 123 key on the keyboard's bottom row. The emoji keyboard itself stays available either way.")
    static let emojiKeyDescription = String(localized: "When it’s off, hold 123 to open emoji.", comment: "Description under the Emoji Key toggle: without the emoji key on the keyboard, pressing and holding the 123 key shows a small menu where the user picks emoji to open the emoji keyboard. 123 is the keyboard's numbers key label and stays as written.")
    static let periodShortcutTitle = String(localized: "“.” Shortcut", comment: "Keyboard settings toggle for typing a period by double-tapping the space bar. Use the term the system keyboard settings use in this language.")
    static let periodShortcutDescription = String(localized: "Double tap the space bar to type a period followed by a space.", comment: "Description under the period shortcut toggle in keyboard settings.")
    static let hapticsTitle = String(localized: "Keyboard Haptics", comment: "Keyboard settings toggle for vibration feedback on key taps.")
    static let hapticsDescription = String(localized: "Get haptic feedback from KeyVox keyboard.", comment: "Description under the Keyboard Haptics toggle.")
    static let leftHandedNumberPadTitle = String(localized: "Left-Handed Number Pad", comment: "Keyboard settings toggle, shown on foldable iPhones under Split Keyboard, that puts the number pad at the left edge of the split keyboard instead of the right.")
    static let classicThemeTitle = String(localized: "Classic Theme", comment: "Keyboard settings toggle that switches the keyboard to neutral key colors.")
    static let classicThemeDescription = String(localized: "Use neutral keys instead of KeyVox colors.", comment: "Description under the Classic Theme toggle.")
    static let compactKeysTitle = "Compact Keys"
    static let compactKeysDescription = String(localized: "Long-press #+= to use a shorter keyboard.", comment: "Description under the Compact Keys toggle. Compact Keys is a KeyVox feature name and stays in English. #+= is the keyboard's symbols key label and stays as written.")
    static let openOnNumberPageTitle = String(localized: "Open on 123", comment: "Keyboard settings toggle. 123 is the keyboard's numbers key label and stays as written.")
    static let openOnNumberPageDescription = String(localized: "Show numbers and symbols when the keyboard opens. Tap ABC for letters.", comment: "Description under the Open on 123 toggle. ABC is the keyboard's letters key label and stays as written.")
    static let resetLearnedWordsTitle = String(localized: "Reset Learned Words", comment: "Keyboard settings button that clears words the keyboard has learned.")
    static let resetLearnedWordsAllLanguagesTitle = String(localized: "All Languages", comment: "Choice in the Reset Learned Words menu of keyboard settings that clears what the keyboard learned in every language.")
    static let resetLearnedWordsHint = String(localized: "To forget a single word, press and hold it in the suggestion bar.", comment: "Hint under the Reset Learned Words button.")
    static let languagesScreenTitle = String(localized: "Keyboard Languages", comment: "Title of the screen that chooses the languages the KeyVox keyboard types in.")
    static let languagesDoneTitle = String(localized: "Done", comment: "Button on the keyboard languages screen that saves the chosen languages.")
}
