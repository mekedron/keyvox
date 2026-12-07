import Foundation

/// Approximate download sizes shown before a download, written with the user's language's units.
enum ApproximateDownloadSize {
    static let whisperBaseBytes: Int64 = 190_000_000
    static let parakeetBytes: Int64 = 335_000_000
    static let parakeetUltraBytes: Int64 = 631_000_000
    static let gigaAMBytes: Int64 = 483_000_000
    static let vibesAIBytes: Int64 = 491_000_000
    static let speakEngineBytes: Int64 = 642_000_000

    static var whisperBase: String { text(for: whisperBaseBytes) }
    static var parakeet: String { text(for: parakeetBytes) }
    static var parakeetUltra: String { text(for: parakeetUltraBytes) }
    static var gigaAM: String { text(for: gigaAMBytes) }
    static var vibesAI: String { text(for: vibesAIBytes) }
    static var speakEngine: String { text(for: speakEngineBytes) }

    static func dictationModel(_ modelID: DictationModelID) -> String {
        switch modelID {
        case .whisperBase: whisperBase
        case .parakeetTdtV3: parakeet
        case .parakeetUltra: parakeetUltra
        case .gigaAMV4: gigaAM
        }
    }

    static func speakVoice(_ voice: AppSettingsStore.TTSVoice) -> String {
        text(for: PocketTTSModelCatalog.voiceDownloadBytes(for: voice))
    }

    static func speakEngineAndVoice(_ voice: AppSettingsStore.TTSVoice) -> String {
        text(for: speakEngineBytes + PocketTTSModelCatalog.voiceDownloadBytes(for: voice))
    }

    static func text(for bytes: Int64) -> String {
        AppTypography.fontSupportedSpacing("~" + bytes.formatted(.byteCount(style: .file, allowedUnits: .mb)))
    }
}
