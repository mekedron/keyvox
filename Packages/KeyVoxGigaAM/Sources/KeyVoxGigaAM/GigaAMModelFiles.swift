#if canImport(CoreML)
import CoreML
#endif
import Foundation

/// The files of the `smkrv/gigaam-v4-e2e-rnnt-coreml` export, and the compiled models the
/// runtime loads.
///
/// The export ships `.mlpackage` bundles, which Core ML compiles on the device into `.mlmodelc`
/// bundles. The compiled bundles live beside the packages in the install directory, so a model
/// is compiled once, at install, and every later load (including the Transcription AU's) skips
/// compiling.
public enum GigaAMModelFiles {
    public static let vocabularyFilename = "tokens.json"
    public static let encoderModelName = "GigaAMv4Encoder"
    public static let decoderModelName = "GigaAMv4DecoderStep"
    public static let jointModelName = "GigaAMv4JointStep"

    public static let modelNames = [encoderModelName, decoderModelName, jointModelName]

    public static func compiledModelURL(named name: String, in directoryURL: URL) -> URL {
        directoryURL.appendingPathComponent("\(name).mlmodelc", isDirectory: true)
    }

    public static func modelPackageURL(named name: String, in directoryURL: URL) -> URL {
        directoryURL.appendingPathComponent("\(name).mlpackage", isDirectory: true)
    }

    /// Whether every model has a compiled bundle in `directoryURL`.
    public static func hasCompiledModels(in directoryURL: URL, fileManager: FileManager = .default) -> Bool {
        modelNames.allSatisfy { name in
            let compiledURL = compiledModelURL(named: name, in: directoryURL)
            return fileManager.fileExists(atPath: compiledURL.appendingPathComponent("coremldata.bin").path)
        }
    }

    #if canImport(CoreML)
    /// Compiles every model package in `directoryURL` that has no compiled bundle yet, and with
    /// `removingPackages` deletes each package once its compiled bundle is in place.
    public static func compileModelPackages(
        in directoryURL: URL,
        removingPackages: Bool,
        fileManager: FileManager = .default
    ) throws {
        for name in modelNames {
            let compiledURL = compiledModelURL(named: name, in: directoryURL)
            let packageURL = modelPackageURL(named: name, in: directoryURL)
            if !fileManager.fileExists(atPath: compiledURL.appendingPathComponent("coremldata.bin").path) {
                guard fileManager.fileExists(atPath: packageURL.path) else {
                    throw GigaAMError.missingModel(name)
                }
                try compile(packageURL, to: compiledURL, fileManager: fileManager)
            }
            if removingPackages, fileManager.fileExists(atPath: packageURL.path) {
                try fileManager.removeItem(at: packageURL)
            }
        }
    }

    /// Compiles into a hidden sibling first and renames it, so an interrupted compile never
    /// leaves a partial bundle under the final name.
    private static func compile(_ packageURL: URL, to compiledURL: URL, fileManager: FileManager) throws {
        let temporaryCompiledURL = try MLModel.compileModel(at: packageURL)
        defer { try? fileManager.removeItem(at: temporaryCompiledURL) }

        let partialURL = compiledURL.deletingLastPathComponent()
            .appendingPathComponent(".\(compiledURL.lastPathComponent).partial", isDirectory: true)
        if fileManager.fileExists(atPath: partialURL.path) {
            try fileManager.removeItem(at: partialURL)
        }
        do {
            try fileManager.moveItem(at: temporaryCompiledURL, to: partialURL)
        } catch {
            try fileManager.copyItem(at: temporaryCompiledURL, to: partialURL)
        }
        if fileManager.fileExists(atPath: compiledURL.path) {
            try fileManager.removeItem(at: compiledURL)
        }
        try fileManager.moveItem(at: partialURL, to: compiledURL)
    }
    #endif
}
