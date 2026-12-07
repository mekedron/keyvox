import Foundation

/// The text around the cursor, or around the selection, when a Full-Screen Dictation starts: where
/// its text goes, and what Type While Speaking's words are checked against.
struct KeyboardDictationAnchor: Codable, Equatable {
    /// The text before the cursor or the selection, as far as the host shows it.
    var before: String
    /// The text after the cursor or the selection, as far as the host shows it.
    var after: String
    /// The selected text the dictation replaces; nil for a cursor, including when the host does
    /// not say what is selected.
    var selectedText: String?
}

/// Type While Speaking's words in the field for one dictation.
struct KeyboardLiveDictationText: Codable, Equatable {
    var anchor: KeyboardDictationAnchor
    /// The words as they stand in the field, ending at the cursor.
    var typedText = ""
    /// Whether words went in, which replaced the selection when there was one.
    var hasTyped = false
}

/// Whether the field still looks the way a dictation left it: the text before the cursor ends
/// with the anchor's text and the words typed, the text after starts with the anchor's, and only
/// the selection the dictation is to replace, if any, is selected. Hosts hand over only part of
/// the text around the cursor, so the parts shown are compared where they overlap. Curly quotes
/// and no-break spaces count as their plain forms, which some hosts substitute.
enum KeyboardDictationPlacement {
    /// The least of the words the text before the cursor must show for them to count as there,
    /// when the host shows less than all of them.
    static let minimumCheckedLength = 24

    static func matches(
        _ live: KeyboardLiveDictationText,
        before: String,
        after: String,
        selectedText: String?
    ) -> Bool {
        let selected = selectedText.flatMap { $0.isEmpty ? nil : $0 }
        if !live.hasTyped, let original = live.anchor.selectedText {
            guard let selected, folded(selected) == folded(original) else { return false }
        } else {
            guard selected == nil else { return false }
        }
        guard text(folded(before), endsWith: folded(live.typedText), after: folded(live.anchor.before)) else {
            return false
        }
        let after = folded(after)
        let anchorAfter = folded(live.anchor.after)
        if text(after, startsWith: anchorAfter) {
            return true
        }
        // Some hosts count the selection as text after the cursor; once the first words replace
        // it, the text after starts after it.
        if live.hasTyped, let original = live.anchor.selectedText.map(folded), anchorAfter.hasPrefix(original) {
            return text(after, startsWith: String(anchorAfter.dropFirst(original.count)))
        }
        return false
    }

    /// Whether `context` ends with `typed`, and what comes before `typed` in it matches `anchor`.
    static func text(_ context: String, endsWith typed: String, after anchor: String) -> Bool {
        guard context.count >= typed.count else {
            return typed.hasSuffix(context) && context.count >= min(typed.count, minimumCheckedLength)
        }
        guard context.hasSuffix(typed) else { return false }
        let rest = String(context.dropLast(typed.count))
        // A host may show the text only from the words typed on.
        if rest.isEmpty, !typed.isEmpty {
            return true
        }
        return overlapAtEnd(rest, anchor)
    }

    /// Whether `context` starts with `anchor`, as far as both show.
    static func text(_ context: String, startsWith anchor: String) -> Bool {
        if context.isEmpty || anchor.isEmpty {
            return context.isEmpty == anchor.isEmpty
        }
        return context.hasPrefix(anchor) || anchor.hasPrefix(context)
    }

    private static func overlapAtEnd(_ first: String, _ second: String) -> Bool {
        if first.isEmpty || second.isEmpty {
            return first.isEmpty == second.isEmpty
        }
        return first.hasSuffix(second) || second.hasSuffix(first)
    }

    static func folded(_ text: String) -> String {
        guard text.contains(where: { foldedCharacters[$0] != nil }) else { return text }
        return String(text.map { foldedCharacters[$0] ?? $0 })
    }

    private static let foldedCharacters: [Character: Character] = [
        "\u{2018}": "'", "\u{2019}": "'", "\u{201B}": "'",
        "\u{201C}": "\"", "\u{201D}": "\"", "\u{201E}": "\"",
        "\u{00A0}": " ",
    ]
}

/// One Full-Screen Dictation, from the mic tap until its text goes in or it stops. Kept in the App
/// Group so it outlives the keyboard being dismissed or torn down and created again, as when the
/// mic opens KeyVox to record.
struct KeyboardDictationSessionRecord: Codable, Equatable {
    /// The screen the dictation started from, which it returns to.
    enum Origin: String, Codable, Equatable {
        case keyboard
        case dictationScreen
    }

    var id = UUID()
    var startedAt: Date
    /// The field the dictation started in, when the host says.
    var documentIdentifier: UUID?
    var origin: Origin
    /// Whether the dictation started outside the keyboard, with Back Tap or Control Center.
    var isExternal = false
    /// Type While Speaking's words; nil without it.
    var live: KeyboardLiveDictationText?

    var typesWhileSpeaking: Bool { live != nil }
}

protocol KeyboardDictationSessionStoring: AnyObject {
    func load() -> KeyboardDictationSessionRecord?
    func save(_ record: KeyboardDictationSessionRecord?)
}

/// Keeps the dictation in progress in the App Group, for a keyboard created again to pick it up.
final class KeyboardDictationSessionStore: KeyboardDictationSessionStoring {
    /// A dictation older than this is not picked up again.
    static let maximumAge: TimeInterval = 15 * 60

    private let defaults: UserDefaults?
    private let now: () -> Date

    init(
        defaults: UserDefaults? = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID),
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.now = now
    }

    func load() -> KeyboardDictationSessionRecord? {
        guard let data = defaults?.data(forKey: UserDefaultsKeys.keyboardDictationSession),
              let record = try? JSONDecoder().decode(KeyboardDictationSessionRecord.self, from: data),
              now().timeIntervalSince(record.startedAt) < Self.maximumAge else {
            return nil
        }
        return record
    }

    func save(_ record: KeyboardDictationSessionRecord?) {
        guard let record, let data = try? JSONEncoder().encode(record) else {
            defaults?.removeObject(forKey: UserDefaultsKeys.keyboardDictationSession)
            return
        }
        defaults?.set(data, forKey: UserDefaultsKeys.keyboardDictationSession)
    }
}

/// Runs the text side of one Full-Screen Dictation: where its text goes, Type While Speaking's
/// words, and how it ends.
///
/// - E1, E2: the text goes in at the cursor, or in place of the selection, composed for the text
///   on both sides (`KeyboardTextInputController.composedDictationText`).
/// - E3: with Type While Speaking, the field must keep looking the way the dictation left it;
///   once the user or the host moves the cursor, selects, changes the text, or switches fields,
///   the dictation stops without its text going in and the words typed stay. Without Type While
///   Speaking nothing was typed, so the text goes wherever the cursor is when it is ready.
/// - E4: the record is kept in the App Group and picked up by a keyboard created again. A field
///   takes a new identifier each time it takes focus, so a picked-up dictation is checked
///   against the text around the cursor, and takes the field's new identifier once it matches.
/// - E5: the transcript replaces the words typed, only where it differs; an empty one restores
///   the field.
final class KeyboardDictationSessionController {
    enum Placement: Equatable {
        /// The field looks the way the dictation left it, or it does not have to.
        case inPlace
        /// The cursor, the selection, the text, or the field changed under Type While Speaking.
        case moved
    }

    enum Ending: Equatable {
        case inserted(KeyboardTextInsertionResult)
        /// The transcript was empty, or there was none; the field is as it was.
        case nothingInserted
        /// The field changed under Type While Speaking; nothing went in.
        case stoppedWithoutInserting
    }

    enum Resumption: Equatable {
        /// No dictation to pick up.
        case none
        /// The dictation goes on in this field.
        case continued(KeyboardDictationSessionRecord.Origin)
        /// The field changed under Type While Speaking, so the dictation stops.
        case stopped
        /// The dictation ended while the keyboard was away.
        case ended(Ending)
        /// The dictation finished in the background, and its words typed wait for its transcript.
        case awaitingTranscript
    }

    private let textInputController: KeyboardTextInputController
    private let store: any KeyboardDictationSessionStoring
    private let now: () -> Date

    private(set) var record: KeyboardDictationSessionRecord? {
        didSet {
            guard record != oldValue else { return }
            store.save(record)
        }
    }

    /// Whether the dictation is over and its words typed wait for its transcript.
    private(set) var awaitsTranscript = false

    init(
        textInputController: KeyboardTextInputController,
        store: any KeyboardDictationSessionStoring,
        now: @escaping () -> Date = Date.init
    ) {
        self.textInputController = textInputController
        self.store = store
        self.now = now
    }

    var isActive: Bool { record != nil }
    var typesWhileSpeaking: Bool { record?.typesWhileSpeaking ?? false }

    /// The dictation kept in the App Group, without picking it up.
    func keptRecord() -> KeyboardDictationSessionRecord? {
        store.load()
    }

    /// Starts a dictation at the cursor or the selection as they are now.
    func begin(
        origin: KeyboardDictationSessionRecord.Origin,
        typesWhileSpeaking: Bool,
        documentIdentifier: UUID?,
        isExternal: Bool = false
    ) {
        awaitsTranscript = false
        record = KeyboardDictationSessionRecord(
            startedAt: now(),
            documentIdentifier: documentIdentifier,
            origin: origin,
            isExternal: isExternal,
            live: typesWhileSpeaking
                ? KeyboardLiveDictationText(anchor: textInputController.captureDictationAnchor())
                : nil
        )
    }

    /// Whether the field still looks the way the dictation left it, which matters only with Type
    /// While Speaking. A dictation picked up again takes the field's identifier once the text
    /// matches.
    func placement(documentIdentifier: UUID?) -> Placement {
        guard var record, let live = record.live else { return .inPlace }
        if let started = record.documentIdentifier, let documentIdentifier, started != documentIdentifier {
            return .moved
        }
        guard textInputController.isLiveDictationInPlace(live) else { return .moved }
        if record.documentIdentifier == nil, let documentIdentifier {
            record.documentIdentifier = documentIdentifier
            self.record = record
        }
        return .inPlace
    }

    /// Types the words recorded so far with Type While Speaking.
    func receiveLiveWords(_ words: String, documentIdentifier: UUID?) -> Placement {
        guard record?.live != nil else { return .inPlace }
        guard placement(documentIdentifier: documentIdentifier) == .inPlace,
              var record, let live = record.live,
              let typed = textInputController.typeLiveDictationWords(words, into: live) else {
            return .moved
        }
        record.live = typed
        self.record = record
        return .inPlace
    }

    /// Puts the transcript in and ends the dictation. With Type While Speaking the field is
    /// checked once more first, and the transcript replaces the words typed; without it, the
    /// transcript goes in wherever the cursor or the selection is now.
    func finish(with transcript: String, documentIdentifier: UUID?) -> Ending {
        awaitsTranscript = false
        guard let record, record.live != nil else {
            self.record = nil
            return ending(textInputController.insertTranscriptionWithResult(transcript))
        }
        guard placement(documentIdentifier: documentIdentifier) == .inPlace,
              let live = self.record?.live else {
            self.record = nil
            return .stoppedWithoutInserting
        }
        self.record = nil
        return ending(textInputController.finishLiveDictation(transcript, replacing: live))
    }

    /// Ends a dictation that brought no transcript (cancelled, no speech, or failed): Type While
    /// Speaking's words go and the selected text they replaced comes back, when still in place.
    func end(documentIdentifier: UUID?) {
        awaitsTranscript = false
        guard let live = record?.live, live.hasTyped,
              placement(documentIdentifier: documentIdentifier) == .inPlace else {
            record = nil
            return
        }
        record = nil
        textInputController.restoreLiveDictation(live)
    }

    /// Forgets the dictation without touching the text, for a dictation stopped because the field
    /// changed: the words typed stay as they are.
    func abandon() {
        awaitsTranscript = false
        record = nil
    }

    /// Picks up the dictation kept from before the keyboard went away or the host left the front,
    /// once the field can be read. `isDictationRunning` says whether it still records or is
    /// transcribed, and `rescuedTranscript` is the transcript of a dictation finished in the
    /// background, which replaces the words typed for it.
    func resume(isDictationRunning: Bool, rescuedTranscript: String?) -> Resumption {
        awaitsTranscript = false
        guard var kept = store.load() else {
            record = nil
            return .none
        }
        // The field took a new identifier if it took focus again; the text tells.
        kept.documentIdentifier = nil
        record = kept
        if isDictationRunning {
            guard placement(documentIdentifier: nil) == .inPlace else {
                abandon()
                return .stopped
            }
            return .continued(kept.origin)
        }
        // Without words typed there is nothing to fix; a transcript finished in the background
        // stays offered in the suggestion bar, as any rescued dictation is.
        guard let live = kept.live, live.hasTyped else {
            record = nil
            return .ended(.nothingInserted)
        }
        if let rescuedTranscript {
            return .ended(finish(with: rescuedTranscript, documentIdentifier: nil))
        }
        guard placement(documentIdentifier: nil) == .inPlace else {
            abandon()
            return .stopped
        }
        awaitsTranscript = true
        return .awaitingTranscript
    }

    private func ending(_ insertion: KeyboardTextInsertionResult?) -> Ending {
        insertion.map(Ending.inserted) ?? .nothingInserted
    }
}
