import Foundation

enum KeyboardDictationModelStatus {
    enum Availability {
        case ready
        case notInstalled
        case actionRequired(String)
    }

    private enum Provider: String {
        case whisper
        case parakeet
        case parakeetUltra
        case gigaAM

        var displayName: String {
            switch self {
            case .whisper:
                return "Whisper"
            case .parakeet:
                return "Parakeet"
            case .parakeetUltra:
                return "Parakeet Ultra"
            case .gigaAM:
                return "GigaAM"
            }
        }
    }

    static func availability(fileManager: FileManager = .default) -> Availability {
        guard let modelsDirectory = fileManager
            .containerURL(forSecurityApplicationGroupIdentifier: KeyVoxIPCBridge.appGroupID)?
            .appendingPathComponent("Models", isDirectory: true) else {
            return .notInstalled
        }

        let provider = activeProvider()
        let state = modelState(for: provider, in: modelsDirectory, fileManager: fileManager)

        switch state {
        case .ready:
            return .ready
        case .missing:
            return .notInstalled
        case .repairRequired:
            return .actionRequired(String(localized: "Open KeyVox Settings and repair \(provider.displayName)", comment: "Warning shown in the keyboard toolbar when the dictation model needs repair. KeyVox is a brand name and stays in English; Settings is the KeyVox app's Settings tab. %@ is the dictation model name (a brand name)."))
        }
    }

    private enum ModelState {
        case missing
        case ready
        case repairRequired
    }

    private static func activeProvider() -> Provider {
        let defaults = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID)
        guard let rawValue = defaults?.string(forKey: UserDefaultsKeys.App.activeDictationProvider),
              let provider = Provider(rawValue: rawValue) else {
            return .whisper
        }

        return provider
    }

    private static func modelState(
        for provider: Provider,
        in modelsDirectory: URL,
        fileManager: FileManager
    ) -> ModelState {
        switch provider {
        case .whisper:
            return whisperState(in: modelsDirectory, fileManager: fileManager)
        case .parakeet:
            return parakeetState(in: modelsDirectory, fileManager: fileManager)
        case .parakeetUltra:
            return parakeetState(in: modelsDirectory, fileManager: fileManager, directoryName: "parakeet-ultra")
        case .gigaAM:
            return gigaAMState(in: modelsDirectory, fileManager: fileManager)
        }
    }

    private static func whisperState(in modelsDirectory: URL, fileManager: FileManager) -> ModelState {
        let rootURL = modelsDirectory.appendingPathComponent("whisper", isDirectory: true)
        let modelURL = rootURL.appendingPathComponent("ggml-base.bin", isDirectory: false)
        let encoderURL = rootURL.appendingPathComponent("ggml-base-encoder.mlmodelc", isDirectory: true)
        let encoderZipURL = rootURL.appendingPathComponent("ggml-base-encoder.mlmodelc.zip", isDirectory: false)
        let manifestURL = rootURL.appendingPathComponent("install-manifest.json", isDirectory: false)

        let hasAnyArtifact = [
            rootURL,
            modelURL,
            encoderURL,
            encoderZipURL,
            manifestURL,
        ].contains { fileManager.fileExists(atPath: $0.path) }

        guard hasAnyArtifact else { return .missing }

        guard fileManager.fileExists(atPath: modelURL.path),
              fileManager.fileExists(atPath: encoderURL.path),
              fileManager.fileExists(atPath: manifestURL.path),
              fileManager.fileExists(atPath: encoderZipURL.path) == false else {
            return .repairRequired
        }

        return .ready
    }

    private static func parakeetState(
        in modelsDirectory: URL,
        fileManager: FileManager,
        directoryName: String = "parakeet"
    ) -> ModelState {
        let rootURL = modelsDirectory.appendingPathComponent(directoryName, isDirectory: true)
        let manifestURL = rootURL.appendingPathComponent("install-manifest.json", isDirectory: false)
        let configURL = rootURL.appendingPathComponent("config.json", isDirectory: false)
        let vocabURL = rootURL.appendingPathComponent("parakeet_vocab.json", isDirectory: false)
        let legacyEncoderURL = rootURL.appendingPathComponent("Encoder.mlmodelc", isDirectory: true)
        let legacyJointURL = rootURL.appendingPathComponent("JointDecision.mlmodelc", isDirectory: true)
        let legacyJointV2URL = rootURL.appendingPathComponent("JointDecisionv2.mlmodelc", isDirectory: true)
        let currentEncoderURL = rootURL.appendingPathComponent("EncoderInt4.mlmodelc", isDirectory: true)
        let currentJointURL = rootURL.appendingPathComponent("JointDecisionv3.mlmodelc", isDirectory: true)

        let hasAnyArtifact = [
            rootURL,
            manifestURL,
            configURL,
            vocabURL,
            legacyEncoderURL,
            legacyJointURL,
            legacyJointV2URL,
            currentEncoderURL,
            currentJointURL,
        ].contains { fileManager.fileExists(atPath: $0.path) }

        guard hasAnyArtifact else { return .missing }

        let hasBaseArtifacts = fileManager.fileExists(atPath: manifestURL.path)
            && fileManager.fileExists(atPath: configURL.path)
            && fileManager.fileExists(atPath: vocabURL.path)
        // Parakeet Ultra keeps v3's joint with an int8 encoder named `Encoder.mlmodelc`.
        let hasCurrentArtifacts = (
            fileManager.fileExists(atPath: currentEncoderURL.path)
                || fileManager.fileExists(atPath: legacyEncoderURL.path)
        ) && fileManager.fileExists(atPath: currentJointURL.path)
        let hasLegacyArtifacts = fileManager.fileExists(atPath: legacyEncoderURL.path)
            && (
                fileManager.fileExists(atPath: legacyJointURL.path)
                    || fileManager.fileExists(atPath: legacyJointV2URL.path)
            )

        guard hasBaseArtifacts else { return .repairRequired }

        if hasCurrentArtifacts || hasLegacyArtifacts {
            return .ready
        }

        return .repairRequired
    }

    /// A GigaAM install is ready once the app has compiled its three models; the downloaded
    /// packages are gone by then.
    private static func gigaAMState(in modelsDirectory: URL, fileManager: FileManager) -> ModelState {
        let rootURL = modelsDirectory.appendingPathComponent("gigaam", isDirectory: true)
        let manifestURL = rootURL.appendingPathComponent("install-manifest.json", isDirectory: false)
        let vocabularyURL = rootURL.appendingPathComponent("tokens.json", isDirectory: false)
        let compiledModelURLs = ["GigaAMv4Encoder", "GigaAMv4DecoderStep", "GigaAMv4JointStep"].map {
            rootURL
                .appendingPathComponent("\($0).mlmodelc", isDirectory: true)
                .appendingPathComponent("coremldata.bin", isDirectory: false)
        }

        guard fileManager.fileExists(atPath: rootURL.path) else { return .missing }

        guard fileManager.fileExists(atPath: manifestURL.path),
              fileManager.fileExists(atPath: vocabularyURL.path),
              compiledModelURLs.allSatisfy({ fileManager.fileExists(atPath: $0.path) }) else {
            return .repairRequired
        }

        return .ready
    }
}
