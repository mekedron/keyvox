import Foundation
import KeyVoxPredictiveKeyboard
import Testing
@testable import KeyVox_iOS

/// What the keyboard learned is read off the main thread ahead of the keyboard asking for it, and a
/// memory made from what was read ahead holds just what it would have read itself: the file as it is
/// when the memory is made, under the resets made by then.
@MainActor
struct KeyboardTypingMemoryPrefetchTests {
    /// A language's memory file with one learned word, written twice, under reset generation 2.
    private static func file(learning word: String) -> Data {
        Data("""
        {"resetGeneration":2,"memory":{"rejections":[],"wordUses":[{"firstForm":"\(word)","lowercaseUses":0,"capitalUses":2,"previousWords":{},"lastUsed":786000000}],"capitals":[]}}
        """.utf8)
    }

    @Test func aMemoryReadAheadHoldsWhatItsFileHolds() throws {
        let (folder, original, defaults, suiteName) = try makeStore()
        defer { cleanUp(folder, defaults, suiteName) }
        let languageFile = KeyboardTypingMemoryLocation.fileURL(forLanguage: "xa", besideOriginal: original)
        try Self.file(learning: "Zorblat").write(to: languageFile)

        KeyboardTypingMemory.prefetch(languages: ["xa"], originalFileURL: original, defaults: defaults)
        let memory = KeyboardTypingMemory(language: "xa", fileURL: original, defaults: defaults)

        #expect(memory.memory.saved == TypingMemoryFile(url: languageFile).load(resetGeneration: 2))
        #expect(memory.memory.learnedVocabulary.keys == ["zorblat"])
    }

    @Test func aFileChangedAfterItWasReadAheadIsReadAgain() throws {
        let (folder, original, defaults, suiteName) = try makeStore()
        defer { cleanUp(folder, defaults, suiteName) }
        let languageFile = KeyboardTypingMemoryLocation.fileURL(forLanguage: "xb", besideOriginal: original)
        try Self.file(learning: "Zorblat").write(to: languageFile)

        KeyboardTypingMemory.prefetch(languages: ["xb"], originalFileURL: original, defaults: defaults)
        try Self.file(learning: "Quexil").write(to: languageFile)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(5)],
            ofItemAtPath: languageFile.path
        )
        let memory = KeyboardTypingMemory(language: "xb", fileURL: original, defaults: defaults)

        #expect(memory.memory.learnedVocabulary.keys == ["quexil"])
    }

    @Test func aResetMadeAfterTheFileWasReadAheadStartsOver() throws {
        let (folder, original, defaults, suiteName) = try makeStore()
        defer { cleanUp(folder, defaults, suiteName) }
        let languageFile = KeyboardTypingMemoryLocation.fileURL(forLanguage: "xc", besideOriginal: original)
        try Self.file(learning: "Zorblat").write(to: languageFile)

        KeyboardTypingMemory.prefetch(languages: ["xc"], originalFileURL: original, defaults: defaults)
        defaults.set(3, forKey: UserDefaultsKeys.keyboardTypingMemoryResetGeneration)
        let memory = KeyboardTypingMemory(language: "xc", fileURL: original, defaults: defaults)

        #expect(memory.memory.saved == TypingMemory.Saved())
    }

    /// A folder for the original file, and defaults at reset generation 2.
    private func makeStore() throws -> (folder: URL, original: URL, defaults: UserDefaults, suiteName: String) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suiteName = "KeyboardTypingMemoryPrefetchTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.set(2, forKey: UserDefaultsKeys.keyboardTypingMemoryResetGeneration)
        return (folder, folder.appendingPathComponent("typing-memory.json"), defaults, suiteName)
    }

    private func cleanUp(_ folder: URL, _ defaults: UserDefaults, _ suiteName: String) {
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: suiteName)
    }
}
