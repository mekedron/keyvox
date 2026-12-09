import Foundation

/// The emoji the suggestion bar offers for a word, at most three, in the order to show them, as
/// `Tools/KeyVoxEmojiData/write_emoji_predictions.py` writes them from the emoji search's data;
/// `EmojiSearch` finds them first for that word, so the bar and the search agree. Each typing
/// language has its own.
///
/// The data stays in its file, memory-mapped, so its pages are clean and do not count toward the
/// keyboard's memory: only where each line starts is kept, in the order of the lines' words, and a
/// word's line is found by a binary search over them. Read into a dictionary of strings, Russian's
/// 26,000 words took about 5 MB of the keyboard's memory.
public struct EmojiPredictions: @unchecked Sendable {
    private static let newline = UInt8(ascii: "\n")
    private static let tab = UInt8(ascii: "\t")
    private static let space = UInt8(ascii: " ")

    /// The file, mapped; never written.
    private let data: Data
    /// Where each line starts, in the byte order of the lines' words.
    private let lineStarts: [UInt32]

    /// The bundled emoji for the words of the typing language `language`, a language identifier
    /// such as the keyboard's typing languages have; a regional variant without its own takes its
    /// language's. Throws `EmojiDataError.missingData` for a language the package has none for.
    public static func bundled(language: String) throws -> EmojiPredictions {
        try EmojiPredictions(contentsOf: EmojiDataLocator().url(
            name: "emoji_predictions", extension: "txt", language: language))
    }

    /// Reads data of one line per word: the word and its emoji separated by spaces, split by a tab.
    /// A word on more than one line takes the last line's emoji.
    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        var lines: [(start: UInt32, keyEnd: UInt32)] = []
        var lineCount = 0
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard bytes.count < Int(UInt32.max) else { throw EmojiDataError.invalidPredictions(line: 1) }
            var start = 0
            while start <= bytes.count {
                var end = start
                while end < bytes.count, bytes[end] != Self.newline { end += 1 }
                lineCount += 1
                if end > start {
                    var separator = start
                    var tabs = 0
                    for index in start..<end where bytes[index] == Self.tab {
                        if tabs == 0 { separator = index }
                        tabs += 1
                    }
                    let hasEmoji = tabs == 1 && separator + 1 < end
                    guard separator > start, hasEmoji else {
                        throw EmojiDataError.invalidPredictions(line: lineCount)
                    }
                    lines.append((UInt32(start), UInt32(separator)))
                }
                start = end + 1
            }
            guard lines.isEmpty == false else {
                throw EmojiDataError.invalidPredictions(line: lineCount)
            }
            func key(_ line: (start: UInt32, keyEnd: UInt32)) -> UnsafeRawBufferPointer {
                UnsafeRawBufferPointer(rebasing: bytes[Int(line.start)..<Int(line.keyEnd)])
            }
            // The bundled data is written in this order already; other data is put in it, keeping
            // the last of a word's lines.
            let isOrdered = zip(lines, lines.dropFirst()).allSatisfy { key($0).lexicographicallyPrecedes(key($1)) }
            if isOrdered == false {
                let sorted = lines.enumerated().sorted { first, second in
                    let a = key(first.element), b = key(second.element)
                    return a.lexicographicallyPrecedes(b) || (a.elementsEqual(b) && first.offset < second.offset)
                }.map(\.element)
                lines = []
                for line in sorted {
                    if let last = lines.last, key(last).elementsEqual(key(line)) {
                        lines[lines.count - 1] = line
                    } else {
                        lines.append(line)
                    }
                }
            }
        }
        self.data = data
        lineStarts = lines.map(\.start)
    }

    /// The emoji for `word`, compared without case or accents, as the search compares words; none
    /// for a word without any, or for text that is not one word.
    public func emoji(for word: String) -> [String] {
        let words = EmojiSearch.words(in: word)
        guard words.count == 1, let word = words.first else { return [] }
        let wanted = Array(word.utf8)
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [String] in
            var low = 0
            var high = lineStarts.count
            while low < high {
                let middle = (low + high) / 2
                let start = Int(lineStarts[middle])
                var separator = start
                while separator < bytes.count, bytes[separator] != Self.tab { separator += 1 }
                let key = UnsafeRawBufferPointer(rebasing: bytes[start..<separator])
                if key.elementsEqual(wanted) {
                    var end = separator + 1
                    while end < bytes.count, bytes[end] != Self.newline { end += 1 }
                    return bytes[(separator + 1)..<end]
                        .split(separator: Self.space)
                        .map { String(decoding: $0, as: UTF8.self) }
                }
                if key.lexicographicallyPrecedes(wanted) {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return []
        }
    }
}
