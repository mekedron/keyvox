import KeyVoxPredictiveKeyboard

/// The typing languages the language key lists while held: the short codes the space bar shows for
/// them, in the order the keyboard switches through them, with the language it types in over the
/// key and selected, as the web address endings are laid out, and how far each is from that one.
nonisolated struct KeyboardLanguageKeyMenu: Equatable {
    /// Each language's short code, such as `EN`, in switching order.
    let codes: [String]
    /// Where in `codes` the language the keyboard types in is.
    let currentIndex: Int

    /// The user's languages as the keyboard types now. Use from the main thread.
    static var current: KeyboardLanguageKeyMenu {
        let identifiers = KeyboardTypingLanguage.selection.identifiers
        return KeyboardLanguageKeyMenu(
            codes: identifiers.map { KeyboardTypingLanguageName.shortCode(for: $0, among: identifiers) },
            currentIndex: identifiers.firstIndex(of: KeyboardTypingLanguage.current.identifier) ?? 0
        )
    }

    /// The popup's cells: every code in order, the current one over the key.
    var offer: HeldKeyCharacters.Offer {
        HeldKeyCharacters.Offer(characters: codes, direction: .centered, ownIndex: currentIndex)
    }

    /// How many places from the language the keyboard types in the language at `index` of the list
    /// is, back for one before it and forward for one after it; nil for no language of the list.
    func offset(toLanguageAt index: Int) -> Int? {
        codes.indices.contains(index) ? index - currentIndex : nil
    }
}
