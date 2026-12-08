import Foundation

/// Splits the emoji data's text by its ASCII separators, line breaks, tabs, and spaces, on its
/// UTF-8 bytes rather than its characters, which finds the same pieces in the data's text: none of
/// its separators joins a character before or after it. Splitting into characters took a third of
/// the time Russian's search data, a megabyte, takes to read (147 ms against 95 ms on a Mac).
enum EmojiDataText {
    typealias Piece = Substring.UTF8View

    /// The text of the file at `url`, read as UTF-8, failing as `String(contentsOf:encoding:)` does
    /// for anything else, split into its lines.
    static func lines(of url: URL) throws -> [Piece] {
        let text = try String(contentsOf: url, encoding: .utf8)
        return Substring(text).utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
    }

    /// A line's fields, split by tabs, empty ones kept.
    static func fields(of line: Piece) -> [Piece] {
        line.split(separator: UInt8(ascii: "\t"), omittingEmptySubsequences: false)
    }

    /// A field's words, split by spaces, without empty ones.
    static func words(of field: Piece) -> [Piece] {
        field.split(separator: UInt8(ascii: " "))
    }

    static func string(_ piece: Piece) -> String {
        String(Substring(piece))
    }
}
