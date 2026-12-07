import Foundation

extension KeyboardDraftRecord {
    /// `draft` as it is saved, at `updatedAt`.
    init(draft: KeyboardDraft, updatedAt: Date) {
        self.init(text: draft.text, caretUTF16Offset: draft.caret, updatedAt: updatedAt, fieldEdit: draft.fieldEdit)
    }

    /// The draft as saved, its caret kept inside its text and between whole characters.
    var draft: KeyboardDraft {
        KeyboardDraft(text: text, caret: caretUTF16Offset, fieldEdit: fieldEdit)
    }
}

/// Keeps the keyboard's draft.
protocol KeyboardDraftStoring: AnyObject {
    func load() -> KeyboardDraftRecord?
    /// Saves `record`, or removes the draft for nil.
    func save(_ record: KeyboardDraftRecord?)
}

/// The draft in the App Group's defaults, under `KeyVox.Keyboard.Draft`, in the format
/// `KeyboardDraftRecord` documents; Edit Field writes there too.
final class KeyboardDraftStore: KeyboardDraftStoring {
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID)) {
        self.defaults = defaults
    }

    func load() -> KeyboardDraftRecord? {
        defaults.flatMap(KeyboardDraftRecord.read(from:))
    }

    func save(_ record: KeyboardDraftRecord?) {
        guard let defaults else { return }
        guard let record, record.write(to: defaults) else {
            defaults.removeObject(forKey: KeyboardDraftRecord.defaultsKey)
            return
        }
    }
}
