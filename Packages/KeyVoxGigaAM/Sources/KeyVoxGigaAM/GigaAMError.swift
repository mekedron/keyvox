import Foundation

/// Failures inside the GigaAM runtime. The backend reports them to `KeyVoxParakeet` callers as
/// `ParakeetError`, the error type of the provider seam it plugs into.
public enum GigaAMError: Error, Equatable {
    case invalidVocabulary
    case missingModel(String)
    case unexpectedModelOutput(String)
}
