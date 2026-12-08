import Foundation

/// What a finger sliding sideways along the KeyVox keyboard's space bar does, as the user chose in
/// the KeyVox app. Either way, a finger held still on the space bar turns it into a trackpad for
/// the cursor. Shared by the KeyVox app and the keyboard extension; the Transcription AU builds it
/// with the app's settings store.
nonisolated enum KeyboardSpaceBarSlide: String, CaseIterable, Sendable {
    /// A short slide along the space bar turns it into the cursor trackpad at once, so the cursor
    /// follows the finger and no space is typed.
    case moveCursor
    /// A swipe across the space bar, from one end toward the other, switches to the next language
    /// or the previous one.
    case switchLanguage

    /// What the slide does until the user chooses.
    static let `default`: KeyboardSpaceBarSlide = .moveCursor
}
