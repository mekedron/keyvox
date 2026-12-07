import Foundation
import KeyVoxGigaAM
import KeyVoxParakeet

/// GigaAM-v4 (e2e RNN-T) as a dictation provider. It runs through `ParakeetService`, which owns
/// voice activity, paragraph chunking, and the no-speech gate for transducer models, with the
/// GigaAM Core ML backend in place of Parakeet's.
public enum GigaAMDictationModel {
    /// The compiled model bundles an install must hold, relative to its directory.
    public static var compiledModelDirectoryNames: [String] {
        GigaAMModelFiles.modelNames.map { "\($0).mlmodelc" }
    }

    public static var vocabularyFilename: String {
        GigaAMModelFiles.vocabularyFilename
    }

    @MainActor
    public static func makeService(modelURLResolver: @escaping () -> URL?) -> ParakeetService {
        #if canImport(CoreML)
        ParakeetService(modelURLResolver: modelURLResolver, backendFactory: { modelDirectoryURL in
            try GigaAMCoreMLBackend(modelDirectoryURL: modelDirectoryURL)
        })
        #else
        ParakeetService(modelURLResolver: modelURLResolver)
        #endif
    }

    /// Compiles the downloaded `.mlpackage` bundles in `directoryURL` into `.mlmodelc` bundles
    /// beside them and deletes the packages, so only the compiled models stay installed.
    public static func compileDownloadedModels(in directoryURL: URL) async throws {
        #if canImport(CoreML)
        try await Task.detached(priority: .userInitiated) {
            try GigaAMModelFiles.compileModelPackages(in: directoryURL, removingPackages: true)
        }.value
        #else
        throw ParakeetError.runtimeUnavailable
        #endif
    }

    /// Whether `directoryURL` holds every compiled model.
    public static func hasCompiledModels(in directoryURL: URL, fileManager: FileManager = .default) -> Bool {
        GigaAMModelFiles.hasCompiledModels(in: directoryURL, fileManager: fileManager)
    }
}
