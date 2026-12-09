import KeyVoxPredictiveKeyboard

/// What the page key lists while held: its own page by the title it shows, 123 or ABC, over the key
/// and selected, then the emoji keyboard, drawn as the face the emoji key shows, so the emoji
/// keyboard is a hold and a short slide away whether or not the bottom row has the emoji key.
nonisolated struct KeyboardPageKeyMenu: Equatable {
    /// The SF Symbol the emoji cell is drawn as, the emoji key's own face; the popup draws it in
    /// place of text (`KeyboardHeldKeyPopupView`).
    static let emojiSymbolName = "face.smiling"

    /// The page key: 123 on the letter page, ABC on the number and symbol pages and in Compact Keys.
    let pageKey: KeyboardKeyKind
    /// The title the page key shows.
    let title: String

    /// The popup's cells: the page key's title over the key, then the emoji keyboard's face.
    var offer: HeldKeyCharacters.Offer {
        HeldKeyCharacters.Offer(characters: [title, Self.emojiSymbolName], direction: .centered, ownIndex: 0)
    }

    /// The cells drawn as SF Symbols rather than as text.
    var symbolCells: Set<String> {
        [Self.emojiSymbolName]
    }

    /// The key a finger lifting on the cell at `index` presses: the page key on its own cell, as a
    /// tap would, and the emoji key on the emoji cell; nil for no cell of the list.
    func key(at index: Int) -> KeyboardKeyKind? {
        switch index {
        case 0:
            return pageKey
        case 1:
            return .emoji
        default:
            return nil
        }
    }
}
