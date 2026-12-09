import Foundation
import KeyVoxPredictiveKeyboard
import UIKit

enum KeyboardSymbolPage {
    case letters
    case primary
    case alternate
    /// The number pad a numbers-only field shows in place of every other page.
    case numberPad

    /// Whether the toolbar's row shows above the keys: on every page but the number pad, which
    /// shows nothing above its keys, as the system's number pad shows no bar.
    var showsToolbar: Bool {
        self != .numberPad
    }

    /// Whether the toolbar's row keeps its place above the keys: where the page shows the toolbar,
    /// and while the emoji page or search is open, whose field takes the row's place on any page.
    func keepsToolbarRow(emojiPanel: KeyboardEmojiPanel) -> Bool {
        showsToolbar || emojiPanel != .closed
    }
}

enum KeyboardKeyKind: Equatable {
    case character(String)
    case delete
    case space
    case returnKey
    case abc
    case alternateSymbols
    case numberSymbols
    case emoji
    /// Ends the emoji search, in the return key's place while searching.
    case emojiSearchDone
    case restoreFullKeyboard
    case shift
    /// Moves on to the next keyboard, or lists them while held, on an iPhone that shows no globe
    /// under the keyboard.
    case nextKeyboard
    /// Switches to the next typing language, or lists them to pick from while held, beside the
    /// space bar while the keyboard has more than one (`KeyboardLanguageSwitching`).
    case typingLanguage
}

extension KeyboardKeyKind {
    /// Whether the key types into or deletes from the text, rather than changing the keyboard.
    var editsText: Bool {
        switch self {
        case .character, .delete, .space, .returnKey:
            return true
        case .abc, .alternateSymbols, .numberSymbols, .emoji, .emojiSearchDone, .restoreFullKeyboard, .shift,
             .nextKeyboard, .typingLanguage:
            return false
        }
    }
}

struct KeyboardKeyModel: Equatable {
    /// What holding a key offers.
    enum HeldOffer: Equatable {
        /// What the bundled list offers for the key's own character.
        case ownCharacter
        /// The web endings, as a web address field's dot offers them.
        case webEndings
        /// The emoji keyboard beside the key's own page, as the bottom row's page key offers it
        /// outside the emoji search (`KeyboardPageKeyMenu`).
        case emojiKeyboard
        /// Nothing.
        case none
    }

    let kind: KeyboardKeyKind
    let widthUnits: CGFloat
    /// Shown by the shift key; letter keys carry their case in their character.
    var letterCase: KeyboardLetterCase = .lowercase
    /// The return key's look for the focused field.
    var returnKeyStyle: KeyboardReturnKeyStyle = .standard
    /// Whether the key is on the number pad, which draws its characters larger and shows no
    /// bubble while pressed.
    var isNumberPadKey = false
    /// The letters a number pad digit carries under it, as on a phone keypad; empty for a digit
    /// without letters, which still sits as high as those with them.
    var subtitle: String?
    var heldOffer: HeldOffer = .ownCharacter
    /// Whether the language key shares its row with the globe that moves on to the next keyboard,
    /// so it shows another sign than the globe.
    var sharesRowWithNextKeyboardKey = false
    /// Whether ABC shows the symbol pages locked by a quick double tap on 123, while 123 works like
    /// Shift: lit like a letter key, its title underlined as caps lock underlines Shift's arrow.
    var isLockedPageKey = false

    var title: String {
        switch kind {
        case let .character(value):
            return value
        case .delete:
            return ""
        case .space:
            return ""
        case .returnKey:
            return returnKeyStyle.systemImageName == nil ? "⏎" : ""
        case .abc:
            return "ABC"
        case .alternateSymbols:
            return "#+="
        case .numberSymbols:
            return "123"
        case .emoji, .emojiSearchDone, .restoreFullKeyboard, .shift, .nextKeyboard, .typingLanguage:
            return ""
        }
    }

    var systemImageName: String? {
        switch kind {
        case .delete:
            return "delete.left"
        case .restoreFullKeyboard:
            return "keyboard"
        case .shift:
            switch letterCase {
            case .lowercase:
                return "shift"
            case .shifted:
                return "shift.fill"
            case .capsLocked:
                return "capslock.fill"
            }
        case .emoji:
            return "face.smiling"
        case .emojiSearchDone:
            return "checkmark"
        case .nextKeyboard:
            return "globe"
        case .typingLanguage:
            return sharesRowWithNextKeyboardKey ? "character.bubble" : "globe"
        case .returnKey:
            return returnKeyStyle.systemImageName
        default:
            return nil
        }
    }

    var accessibilityLabel: String {
        switch kind {
        case let .character(value):
            return value
        case .delete:
            return String(localized: "Delete", comment: "VoiceOver label for the keyboard's delete key. Use the name the system keyboard uses in this language.")
        case .space:
            return String(localized: "Space", comment: "VoiceOver label for the keyboard's space bar. Use the name the system keyboard uses in this language.")
        case .returnKey:
            return returnKeyStyle.accessibilityLabel
        case .abc:
            return "ABC"
        case .alternateSymbols:
            return String(localized: "Alternate Symbols", comment: "VoiceOver label for the keyboard key that shows the second page of symbols.")
        case .numberSymbols:
            return String(localized: "Number Symbols", comment: "VoiceOver label for the keyboard key that shows numbers and symbols.")
        case .emoji:
            return String(localized: "Emoji", comment: "VoiceOver label for the keyboard key that opens the emoji keyboard.")
        case .emojiSearchDone:
            // Named as the system keyboard names its key.
            return String(localized: "done", comment: "VoiceOver label for the key that ends emoji search. Use the name the system keyboard uses for this key in this language.")
        case .restoreFullKeyboard:
            return String(localized: "Full Keyboard", comment: "VoiceOver label for the key that switches from compact keys back to the full keyboard.")
        case .shift:
            return String(localized: "Shift", comment: "VoiceOver label for the keyboard's shift key. Use the name the system keyboard uses in this language.")
        case .nextKeyboard:
            // Named as the system keyboard names its key.
            return String(localized: "Next keyboard", comment: "VoiceOver label for the key that switches to the next keyboard. Use the name the system keyboard uses in this language.")
        case .typingLanguage:
            return String(localized: "Next language", comment: "VoiceOver label for the key beside the space bar that switches the KeyVox keyboard to the next of the user's typing languages, such as from English to Russian. Holding it lists the languages to pick from.")
        }
    }

    var allowsPopup: Bool {
        switch kind {
        case .character:
            return isNumberPadKey == false
        case .delete, .space, .returnKey, .abc, .alternateSymbols, .numberSymbols, .emoji, .emojiSearchDone,
             .restoreFullKeyboard, .shift, .nextKeyboard, .typingLanguage:
            return false
        }
    }

    var isSpecialKey: Bool {
        switch kind {
        case .character:
            return false
        case .delete, .space, .returnKey, .abc, .alternateSymbols, .numberSymbols, .emoji, .emojiSearchDone,
             .restoreFullKeyboard, .shift, .nextKeyboard, .typingLanguage:
            return true
        }
    }

    /// The same key showing `letterCase`: letters switch case and the shift key its symbol.
    func applying(_ letterCase: KeyboardLetterCase) -> KeyboardKeyModel {
        switch kind {
        case let .character(value) where value.count == 1 && value.lowercased() != value.uppercased():
            let cased = letterCase.usesUppercaseLetters ? value.uppercased() : value.lowercased()
            return KeyboardKeyModel(kind: .character(cased), widthUnits: widthUnits)
        case .shift:
            return KeyboardKeyModel(kind: .shift, widthUnits: widthUnits, letterCase: letterCase)
        default:
            return self
        }
    }

    var popupText: String? {
        guard case let .character(value) = kind else { return nil }
        return value
    }

    /// The bundled list's key for what holding the key offers, or nil when holding it offers nothing.
    var heldOfferKey: String? {
        switch heldOffer {
        case .ownCharacter:
            return popupText
        case .webEndings:
            return KeyboardFieldKeys.commonWebEnding
        case .emojiKeyboard, .none:
            return nil
        }
    }

    /// Whether the key is solid blue, as the system keyboard draws the key that finishes a field:
    /// the emoji search's done key and an action return key.
    var isActionKey: Bool {
        kind == .emojiSearchDone || (kind == .returnKey && returnKeyStyle.isAction)
    }

    var titleFont: UIFont {
        if isNumberPadKey {
            return KeyboardStyle.numberPadKeyFont
        }
        switch kind {
        case .character("•"):
            return UIFont.systemFont(ofSize: KeyboardStyle.keyFont.pointSize, weight: .black)
        case .returnKey:
            return KeyboardStyle.specialKeyFont.withSize(KeyboardStyle.specialKeyFont.pointSize * 1.5)
        default:
            return isSpecialKey ? KeyboardStyle.specialKeyFont : KeyboardStyle.keyFont
        }
    }

    var titleBaselineOffset: CGFloat {
        switch kind {
        case .character("•"), .character("("), .character(")"), .character(";"), .character(":"), .character("-"), .character("/"), .character("\\"), .character("|"), .character("~"), .character("<"), .character(">"), .character("["), .character("]"), .character("{"), .character("}"), .character("+"), .character("="):
            return 6
        default:
            return 0
        }
    }

    func attributedTitle(for text: String? = nil) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [.baselineOffset: titleBaselineOffset]
        if isLockedPageKey {
            attributes[.underlineStyle] = NSUnderlineStyle.thick.rawValue
        }
        return NSAttributedString(string: text ?? title, attributes: attributes)
    }

    /// Whether the key is filled as the special keys are; a locked ABC is lit like a letter key.
    var usesSpecialKeyFill: Bool {
        isSpecialKey && isLockedPageKey == false
    }

    /// The same key showing the symbol pages `locked` when it is ABC; any other key as it is.
    func showingSymbolPages(locked: Bool) -> KeyboardKeyModel {
        guard kind == .abc, locked != isLockedPageKey else { return self }
        var model = self
        model.isLockedPageKey = locked
        return model
    }
}

enum KeyboardSymbolLayout {
    /// The system keyboard's bottom row on an iPhone with a Home button, which shows no globe under
    /// the keyboard, in top-row keys, measured with Tools/AppleKeyboardBaseline on a 375-point-wide
    /// iPhone SE: 123 and the globe 46 points each, then dictation 37, as wide as a letter, the
    /// space bar 147, and return 92 (`KeyboardSwitchKeyProbeTests`); the emoji search's row is the
    /// same with done for return (`EmojiFrequentlyUsedProbeTests`).
    enum HomeButtonRowMeasured {
        static let pageKeyWidth: CGFloat = 1.25
        static let nextKeyboardWidth: CGFloat = 1.25
        /// The dictation key's width, which the emoji key takes in its place.
        static let emojiWidth: CGFloat = 1
    }

    /// The rows of `page`; while the emoji search shows, the bottom row is the system emoji
    /// keyboard's search row: the page key, the emoji key, which goes back to the emoji page, space,
    /// and done, measured on the iOS 26.5 simulator (Tools/AppleKeyboardBaseline,
    /// `EmojiLanguageProbeTests`). Otherwise the bottom row has the keys
    /// the focused field asks for (`KeyboardFieldKeys`) and its return key looks as the field asks.
    /// Without `showsEmojiKey`, the bottom row has no emoji key, except in the emoji search, whose
    /// emoji key is its way back to the emoji page; with `showsLanguageKey`, it has the language key
    /// just before the space bar, or before the keys a field shows in its place; with
    /// `showsNextKeyboardKey`, it has the globe after its page key. Outside the emoji search, the
    /// page key, 123 or ABC, lists the emoji keyboard beside its own page while held
    /// (`KeyboardPageKeyMenu`). The number pad lays out its own rows (`KeyboardNumberPadLayout`),
    /// with no language key, as it has no space bar, and no page key.
    static func rows(
        for page: KeyboardSymbolPage,
        keysMode: KeyboardKeysMode = .full,
        isEmojiSearch: Bool = false,
        showsEmojiKey: Bool = true,
        showsLanguageKey: Bool = false,
        showsNextKeyboardKey: Bool = false,
        fieldKeys: KeyboardFieldKeys = .standard
    ) -> [[KeyboardKeyModel]] {
        if page == .numberPad {
            return KeyboardNumberPadLayout.rows(
                for: fieldKeys.numberPad ?? .digits,
                showsNextKeyboardKey: showsNextKeyboardKey
            )
        }
        var rows = baseRows(for: page, keysMode: keysMode, isEmojiSearch: isEmojiSearch)
        let fieldBottomRow = fieldKeys.bottomRow(on: page, keysMode: keysMode, isEmojiSearch: isEmojiSearch)
        if let bottomRow = rows.indices.last {
            rows[bottomRow] = KeyboardFieldBottomRowKeys.row(rows[bottomRow], showing: fieldBottomRow)
        }
        rows = rows.map { row in
            row.map { key in
                guard key.kind == .returnKey else { return key }
                var styledKey = key
                styledKey.returnKeyStyle = fieldKeys.returnKey
                return styledKey
            }
        }
        if showsEmojiKey == false, isEmojiSearch == false, let bottomRow = rows.indices.last {
            rows[bottomRow] = removingEmojiKey(from: rows[bottomRow])
        }
        if showsLanguageKey, let bottomRow = rows.indices.last {
            rows[bottomRow] = addingLanguageKey(
                to: rows[bottomRow],
                before: KeyboardLayoutGeometry.BottomRowLayout.trailingKeyCount(of: fieldBottomRow)
            )
        }
        if showsNextKeyboardKey, let bottomRow = rows.indices.last {
            rows[bottomRow] = addingNextKeyboardKey(to: rows[bottomRow])
        }
        if isEmojiSearch == false, let bottomRow = rows.indices.last {
            rows[bottomRow] = offeringEmojiKeyboard(from: rows[bottomRow])
        }
        return rows
    }

    private static func baseRows(
        for page: KeyboardSymbolPage,
        keysMode: KeyboardKeysMode,
        isEmojiSearch: Bool
    ) -> [[KeyboardKeyModel]] {
        var rows: [[KeyboardKeyModel]]
        switch page {
        case .letters:
            rows = letterRows
        case .primary:
            rows = primaryRows
        case .alternate:
            rows = alternateRows
        case .numberPad:
            // `rows(for:)` takes the number pad's rows from `KeyboardNumberPadLayout`.
            rows = []
        }
        if isEmojiSearch, keysMode == .full {
            rows[rows.count - 1] = [
                key(page == .letters ? .numberSymbols : .abc, width: 1.25),
                key(.emoji, width: 1.25),
                key(.space, width: 5.0),
                key(.emojiSearchDone, width: 2.5),
            ]
        }

        switch keysMode {
        case .full:
            return rows
        case .compact:
            var compactRows = Array(primaryRows.suffix(keysMode.visibleRowCount))
            guard compactRows.isEmpty == false, compactRows[0].isEmpty == false else {
                return compactRows
            }
            let compactToggleWidth = compactRows[0][0].widthUnits
            compactRows[0][0] = key(.restoreFullKeyboard, width: compactToggleWidth)
            return compactRows
        }
    }

    /// The typing language's letter rows (`KeyboardLetterRows`) over the bottom row.
    private static var letterRows: [[KeyboardKeyModel]] {
        KeyboardLetterRows.current.rows.map(\.keys) + [
            [
                key(.numberSymbols, width: 1.25),
                key(.emoji, width: 1.25),
                key(.space, width: 5.0),
                key(.returnKey, width: 2.5),
            ],
        ]
    }

    private static let primaryRows: [[KeyboardKeyModel]] = [
        characterRow(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]),
        characterRow(["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]),
        [
            key(.alternateSymbols, width: 1.45),
            key(.character(".")),
            key(.character(",")),
            key(.character("?")),
            key(.character("!")),
            key(.character(SmartQuotes.apostrophe)),
            key(.delete, width: 1.45),
        ],
        [
            key(.abc, width: 1.25),
            key(.emoji, width: 1.25),
            key(.space, width: 5.0),
            key(.returnKey, width: 2.5),
        ],
    ]

    private static let alternateRows: [[KeyboardKeyModel]] = [
        characterRow(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]),
        characterRow(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]),
        [
            key(.numberSymbols, width: 1.45),
            key(.character(".")),
            key(.character(",")),
            key(.character("?")),
            key(.character("!")),
            key(.character(SmartQuotes.apostrophe)),
            key(.delete, width: 1.45),
        ],
        [
            key(.abc, width: 1.25),
            key(.emoji, width: 1.25),
            key(.space, width: 5.0),
            key(.returnKey, width: 2.5),
        ],
    ]

    /// `row`, a bottom row, without its emoji key: the page key as wide as return, the space bar
    /// taking what the other keys leave.
    private static func removingEmojiKey(from row: [KeyboardKeyModel]) -> [KeyboardKeyModel] {
        guard row.contains(where: { $0.kind == .emoji }), let pageKey = row.first else { return row }
        let returnWidth = row.first { $0.kind == .returnKey }?.widthUnits ?? pageKey.widthUnits
        let keys = [key(pageKey.kind, width: returnWidth)] + row.dropFirst().filter { $0.kind != .emoji }
        let rowWidth = row.reduce(0) { $0 + $1.widthUnits }
        let otherKeysWidth = keys.filter { $0.kind != .space }.reduce(0) { $0 + $1.widthUnits }
        return keys.map { $0.kind == .space ? key(.space, width: rowWidth - otherKeysWidth) : $0 }
    }

    /// `row`, a bottom row, with its page key, 123 or ABC, listing the emoji keyboard beside its own
    /// page while held.
    private static func offeringEmojiKeyboard(from row: [KeyboardKeyModel]) -> [KeyboardKeyModel] {
        guard var pageKey = row.first, pageKey.kind == .numberSymbols || pageKey.kind == .abc else { return row }
        pageKey.heldOffer = .emojiKeyboard
        return [pageKey] + row.dropFirst()
    }

    /// `row`, a bottom row, with the language key a letter key wide before its last
    /// `trailingKeyCount` keys, the space bar and the keys after it or the keys a field shows in
    /// their place, the space bar giving up the language key's room.
    private static func addingLanguageKey(to row: [KeyboardKeyModel], before trailingKeyCount: Int) -> [KeyboardKeyModel] {
        guard row.count >= trailingKeyCount else { return row }
        var keys = row.map { $0.kind == .space ? key(.space, width: $0.widthUnits - languageKeyWidth) : $0 }
        keys.insert(key(.typingLanguage, width: languageKeyWidth), at: row.count - trailingKeyCount)
        return keys
    }

    /// The language key's width: one letter key.
    private static let languageKeyWidth: CGFloat = 1

    /// `row`, a bottom row, as the system keyboard shows it on an iPhone with a Home button: the
    /// globe after the page key and the emoji key in the dictation key's place, the space bar taking
    /// what the other keys leave; a language key there shows another sign than the globe.
    private static func addingNextKeyboardKey(to row: [KeyboardKeyModel]) -> [KeyboardKeyModel] {
        guard let pageKey = row.first else { return row }
        let keys = [
            key(pageKey.kind, width: HomeButtonRowMeasured.pageKeyWidth),
            key(.nextKeyboard, width: HomeButtonRowMeasured.nextKeyboardWidth),
        ] + row.dropFirst().map { key -> KeyboardKeyModel in
            switch key.kind {
            case .emoji:
                return Self.key(.emoji, width: HomeButtonRowMeasured.emojiWidth)
            case .typingLanguage:
                var languageKey = key
                languageKey.sharesRowWithNextKeyboardKey = true
                return languageKey
            default:
                return key
            }
        }
        let rowWidth = row.reduce(0) { $0 + $1.widthUnits }
        let otherKeysWidth = keys.filter { $0.kind != .space }.reduce(0) { $0 + $1.widthUnits }
        return keys.map { $0.kind == .space ? key(.space, width: rowWidth - otherKeysWidth) : $0 }
    }

    static func characterRow(_ characters: [String]) -> [KeyboardKeyModel] {
        characters.map { key(.character($0)) }
    }

    static func key(_ kind: KeyboardKeyKind, width: CGFloat = 1.0) -> KeyboardKeyModel {
        KeyboardKeyModel(kind: kind, widthUnits: width)
    }
}
