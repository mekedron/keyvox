import Foundation
import KeyVoxPredictiveKeyboard

/// What the keyboard learned from the user's typing in one language, kept in the app group (see
/// `KeyboardTypingMemoryLocation`), each language in its own file. Only the memory of the language
/// the keyboard types in is loaded (`current`). A file is read and decoded off the main thread ahead
/// of the keyboard asking for it (`prefetch(languages:)`): the language the keyboard types in as the
/// keyboard is made, while its views are built, and the languages it switches to next once it
/// shows, so neither appearing nor switching language decodes a file on the main thread. Saves
/// follow each change after a moment, off the main thread. When the KeyVox app resets what the
/// keyboard learned, in every language or in this one, the memory starts over the next time the
/// keyboard is shown. Use from the main thread.
final class KeyboardTypingMemory {
    /// The memory of the language the keyboard types in, loaded again when the language changes
    /// unless its save is still to be made.
    static var current: KeyboardTypingMemory {
        current(language: KeyboardTypingLanguage.current.identifier)
    }

    /// The memory of `language` as the current one. A memory let go while its save is still to be
    /// made or written is taken back rather than loaded again from its file, which doesn't hold that
    /// change yet.
    static func current(
        language: String,
        load: (String) -> KeyboardTypingMemory = { KeyboardTypingMemory(language: $0) }
    ) -> KeyboardTypingMemory {
        if let loaded = loadedCurrent, loaded.language == language {
            return loaded
        }
        if let released = loadedCurrent, released.isSaving {
            awaitingSave[released.language] = released
        }
        let memory: KeyboardTypingMemory
        if let waiting = awaitingSave.removeValue(forKey: language) {
            // What was read ahead is older than this memory's last change.
            prefetches[language] = nil
            memory = waiting
        } else {
            memory = KeyboardLaunchSignposts.interval("TypingMemoryLoad") { load(language) }
        }
        memory.onLearnedVocabularyChange = { onCurrentLearnedVocabularyChange?() }
        loadedCurrent = memory
        return memory
    }

    /// Called when what suggestions use of the current memory changes.
    static var onCurrentLearnedVocabularyChange: (() -> Void)?

    private static var loadedCurrent: KeyboardTypingMemory?
    /// Memories let go while a save of theirs is still to be made or written, by language, until it
    /// is written.
    private static var awaitingSave: [String: KeyboardTypingMemory] = [:]
    /// Files being read, or read, off the main thread, by language, until a memory takes them.
    private static var prefetches: [String: Prefetch] = [:]
    private static let prefetchQueue = DispatchQueue(label: "org.keyvox.keyboard.typing-memory-prefetch", qos: .userInitiated)

    /// A language's file read off the main thread, with the reset generation it was read under and
    /// when the file was last changed as it was read.
    private final class Prefetch: @unchecked Sendable {
        let url: URL
        let done = DispatchGroup()
        // Written on `prefetchQueue` before `done` is left, and read only after waiting for it.
        var saved = TypingMemory.Saved()
        var resetGeneration: ResetGeneration?
        var fileModificationDate: Date?

        init(url: URL) {
            self.url = url
        }
    }

    /// The original file, in the app group container as the process found it once.
    static var originalFileURL: URL? {
        KeyboardModelAvailability.appGroupContainerURL().map(KeyboardTypingMemoryLocation.fileURL(inContainer:))
    }

    /// Starts reading and decoding the memories of `languages` off the main thread, at `qos`, for
    /// the keyboard to take as it asks for them: each language whose memory is not loaded, waiting
    /// to be saved, or being read already. A memory takes what was read only when its file and the
    /// resets it was read under are as they were (`init(language:fileURL:defaults:)`).
    static func prefetch(
        languages: [String],
        qos: DispatchQoS = .userInitiated,
        originalFileURL: URL? = KeyboardTypingMemory.originalFileURL,
        defaults: UserDefaults? = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID)
    ) {
        guard let originalFileURL else { return }
        for language in languages where loadedCurrent?.language != language
            && awaitingSave[language] == nil && prefetches[language] == nil {
            let prefetch = Prefetch(url: KeyboardTypingMemoryLocation.fileURL(forLanguage: language, besideOriginal: originalFileURL))
            prefetch.done.enter()
            prefetches[language] = prefetch
            nonisolated(unsafe) let defaults = defaults
            prefetchQueue.async(qos: qos) {
                let generation = resetGeneration(of: language, in: defaults)
                // Taken before reading, so a save made since is never mistaken for what was read.
                prefetch.fileModificationDate = modificationDate(of: prefetch.url)
                prefetch.saved = TypingMemoryFile(url: prefetch.url).load(resetGeneration: generation.allLanguages)
                prefetch.resetGeneration = generation
                prefetch.done.leave()
            }
        }
    }

    /// Lets go of the files read ahead, as when memory is short; a language switched to next reads
    /// its file as it is asked for.
    static func releasePrefetches() {
        prefetches.removeAll()
    }

    /// What was read ahead for `language` from `url` under `generation`, waiting for the read to
    /// finish; nil when nothing was, or the file or its resets changed since it was read.
    private static func takePrefetch(language: String, url: URL, generation: ResetGeneration) -> TypingMemory.Saved? {
        guard let prefetch = prefetches.removeValue(forKey: language), prefetch.url == url else { return nil }
        prefetch.done.wait()
        guard prefetch.resetGeneration == generation,
              prefetch.fileModificationDate == modificationDate(of: url) else {
            return nil
        }
        return prefetch.saved
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    /// The typing language whose memory this is.
    let language: String
    let memory: TypingMemory
    /// Called when what suggestions use of the memory changes (`TypingMemory.learnedVocabulary`),
    /// so the keyboard can hand it to its suggestions.
    var onLearnedVocabularyChange: (() -> Void)?

    private static let saveDelay: TimeInterval = 1
    private let file: TypingMemoryFile?
    private let defaults: UserDefaults?
    private let saveQueue = DispatchQueue(label: "org.keyvox.keyboard.typing-memory", qos: .utility)
    private var resetGeneration: ResetGeneration
    private var isSaveScheduled = false
    private var writesInFlight = 0

    /// Whether a change is still to be saved: its save is waiting to be made, or being written.
    private var isSaving: Bool {
        isSaveScheduled || writesInFlight > 0
    }

    /// The resets a memory was loaded under: of every language, and of its own language.
    private struct ResetGeneration: Equatable {
        let allLanguages: Int
        let language: Int
    }

    /// The memory of `language`, from its file beside the original file at `fileURL`.
    init(
        language: String = KeyboardTypingMemoryLocation.originalFileLanguage,
        fileURL: URL? = KeyboardTypingMemory.originalFileURL,
        defaults: UserDefaults? = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID)
    ) {
        self.language = language
        file = fileURL
            .map { KeyboardTypingMemoryLocation.fileURL(forLanguage: language, besideOriginal: $0) }
            .map(TypingMemoryFile.init(url:))
        self.defaults = defaults
        let generation = Self.resetGeneration(of: language, in: defaults)
        resetGeneration = generation
        let prefetched = file.flatMap { Self.takePrefetch(language: language, url: $0.url, generation: generation) }
        memory = TypingMemory(saved: prefetched ?? file?.load(resetGeneration: generation.allLanguages) ?? TypingMemory.Saved())
        memory.onChange = { [weak self] learnedVocabularyChanged in
            self?.scheduleSave()
            if learnedVocabularyChanged {
                self?.onLearnedVocabularyChange?()
            }
        }
    }

    /// Starts over when the KeyVox app reset what the keyboard learned, in every language or in
    /// this one, since this memory was loaded.
    func adoptResetIfNeeded() {
        let generation = currentResetGeneration()
        guard generation != resetGeneration else { return }
        resetGeneration = generation
        memory.clear()
    }

    private func currentResetGeneration() -> ResetGeneration {
        Self.resetGeneration(of: language, in: defaults)
    }

    private static func resetGeneration(of language: String, in defaults: UserDefaults?) -> ResetGeneration {
        let languages = defaults?.dictionary(forKey: UserDefaultsKeys.keyboardTypingMemoryLanguageResetGenerations)
        return ResetGeneration(
            allLanguages: defaults?.integer(forKey: UserDefaultsKeys.keyboardTypingMemoryResetGeneration) ?? 0,
            language: languages?[language] as? Int ?? 0
        )
    }

    private func scheduleSave() {
        guard isSaveScheduled == false else { return }
        isSaveScheduled = true
        // Held until it saves, so a memory let go when the language changes still saves its last
        // change.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay) { [self] in
            isSaveScheduled = false
            // A memory loaded before a reset is never saved over the reset.
            guard let file, currentResetGeneration() == resetGeneration else {
                stopAwaitingSaveIfSaved()
                return
            }
            let saved = memory.saved
            let generation = resetGeneration
            writesInFlight += 1
            saveQueue.async { [self] in
                if currentResetGeneration() == generation {
                    try? file.save(saved, resetGeneration: generation.allLanguages)
                    // The KeyVox app counts a reset before removing the file, so a reset made while
                    // this was written is seen here and what was written is removed too.
                    if currentResetGeneration() != generation {
                        try? FileManager.default.removeItem(at: file.url)
                    }
                }
                DispatchQueue.main.async { [self] in
                    writesInFlight -= 1
                    stopAwaitingSaveIfSaved()
                }
            }
        }
    }

    /// Lets go of this memory, once it is let go as the current one and nothing is left to save,
    /// and reads its file ahead again, saved as it is now, for a switch back to its language.
    private func stopAwaitingSaveIfSaved() {
        guard isSaving == false, Self.awaitingSave[language] === self else { return }
        Self.awaitingSave[language] = nil
        if let file, file.url == Self.originalFileURL.map({ KeyboardTypingMemoryLocation.fileURL(forLanguage: language, besideOriginal: $0) }) {
            Self.prefetch(languages: [language], qos: .utility)
        }
    }
}
