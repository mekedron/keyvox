import Foundation

/// The keyboard's draft as it is saved: JSON in the App Group defaults under
/// `KeyVox.Keyboard.Draft`, as UTF-8 `Data`.
///
/// ```json
/// {
///   "text": "Hello there",
///   "caretUTF16Offset": 11,
///   "updatedAt": "2026-12-07T10:15:00Z",
///   "fieldEdit": {
///     "originalText": "Hello",
///     "isSelection": false,
///     "originalCaretUTF16Offset": 5,
///     "documentIdentifier": "6F1C…"
///   }
/// }
/// ```
///
/// `fieldEdit` is there only for a draft Edit Field began from a field's text, and
/// `documentIdentifier` only when the host handed one over; both are left out otherwise. Dates are
/// ISO 8601, read with or without fractional seconds. The draft editor's store owns the key; Edit
/// Field writes a new draft through `write(to:)`.
struct KeyboardDraftRecord: Codable, Equatable {
    static let defaultsKey = "KeyVox.Keyboard.Draft"

    /// Where a draft came from when Edit Field began it from a field's text, which lets Insert
    /// replace that text (`KeyboardFieldTextReplacer`) instead of inserting next to it.
    struct FieldEdit: Codable, Equatable {
        /// The field's whole text, or the selected text, exactly as it was read.
        var originalText: String
        var isSelection: Bool
        /// Where the cursor sat in `originalText`, in UTF-16 code units; the end of a selection.
        var originalCaretUTF16Offset: Int
        /// The host's identifier for the field's document, when it handed one over. A field gets a
        /// new one each time it takes focus, so it never tells a field apart on its own.
        var documentIdentifier: String?

        /// Whether the field held content the keyboard cannot see, such as an image or a mention,
        /// so Insert puts the edited text in at the cursor and never replaces the field's text.
        var containsAttachments: Bool {
            KeyboardFieldText.containsAttachments(originalText)
        }

        /// The text the draft began with: `originalText` without the characters that stand for
        /// content the keyboard cannot see.
        var draftText: String {
            KeyboardFieldText.removingAttachments(from: originalText, utf16Offset: 0).text
        }
    }

    var text: String
    /// Where the cursor sits in `text`, in UTF-16 code units.
    var caretUTF16Offset: Int
    var updatedAt: Date
    var fieldEdit: FieldEdit?

    /// A draft holding what Edit Field read, with the cursor where it sat in the field, or after the
    /// selected text. Characters that stand for content the keyboard cannot see are left out of the
    /// draft's text, and kept in `fieldEdit`.
    init(fieldRead result: KeyboardFieldTextReader.Result, documentIdentifier: UUID?, updatedAt: Date) {
        let draft = KeyboardFieldText.removingAttachments(from: result.text, utf16Offset: result.caretUTF16Offset)
        text = draft.text
        caretUTF16Offset = draft.utf16Offset
        self.updatedAt = updatedAt
        fieldEdit = FieldEdit(
            originalText: result.text,
            isSelection: result.scope == .selection,
            originalCaretUTF16Offset: result.caretUTF16Offset,
            documentIdentifier: documentIdentifier?.uuidString
        )
    }

    init(text: String, caretUTF16Offset: Int, updatedAt: Date, fieldEdit: FieldEdit? = nil) {
        self.text = text
        self.caretUTF16Offset = caretUTF16Offset
        self.updatedAt = updatedAt
        self.fieldEdit = fieldEdit
    }

    /// Whether the draft holds text the user would lose if a new draft took its place: any text for
    /// a plain draft, and changes for a draft begun from a field.
    var holdsUserText: Bool {
        guard let fieldEdit else { return text.isEmpty == false }
        return KeyboardFieldText.equal(text, fieldEdit.draftText) == false
    }

    // MARK: JSON

    func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    static func decoded(from data: Data) -> KeyboardDraftRecord? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = try? Date(value, strategy: .iso8601) {
                return date
            }
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(value)")
        }
        return try? decoder.decode(KeyboardDraftRecord.self, from: data)
    }

    // MARK: Defaults

    /// The draft saved in `defaults`, saved as JSON data or a JSON string.
    static func read(from defaults: UserDefaults) -> KeyboardDraftRecord? {
        switch defaults.object(forKey: defaultsKey) {
        case let data as Data:
            return decoded(from: data)
        case let string as String:
            return decoded(from: Data(string.utf8))
        default:
            return nil
        }
    }

    @discardableResult
    func write(to defaults: UserDefaults) -> Bool {
        guard let data = encoded() else { return false }
        defaults.set(data, forKey: Self.defaultsKey)
        return true
    }
}

/// Shows the keyboard's draft editor. The keyboard view controller adopts it, and the draft editor
/// implements `presentDraftEditor(expanded:)` there; until it does, the default does nothing, and Edit
/// Field only saves the draft.
@MainActor
protocol KeyboardDraftPresenting: AnyObject {
    /// Shows the draft editor, as tall as the keyboard can be when `expanded`.
    func presentDraftEditor(expanded: Bool)
}

extension KeyboardDraftPresenting {
    func presentDraftEditor(expanded: Bool) {}
}
