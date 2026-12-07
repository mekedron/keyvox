#if canImport(CoreML)
import Accelerate
import CoreML
import Foundation
import KeyVoxParakeet

/// GigaAM-v4's e2e RNN-T head on Core ML, behind the Parakeet provider seam: the Swift log-mel
/// front end, the fixed 30 s Zapformer encoder, and greedy decoding with the one-step prediction
/// and joint networks. Its text comes punctuated and capitalized, numbers as digits.
///
/// The encoder runs on the CPU by default. On the Neural Engine its fp16 output drifts far from
/// PyTorch's (max abs diff ~4 against ~0.1 on the CPU), which drops punctuation on some clips, and
/// the GPU cannot run while the app is in the background, where dictation often runs.
public final class GigaAMCoreMLBackend: ParakeetRuntimeBackend {
    public static let encoderFrameCapacity = 2_999
    static let encodedFrameCapacity = 750
    static let encoderHiddenSize = 768
    static let predictorHiddenSize = 320

    /// The most audio one encoder window holds: 30 s.
    public static var maximumWindowSamples: Int {
        (encoderFrameCapacity - 1) * GigaAMLogMelFrontend.hopLength + GigaAMLogMelFrontend.fftLength
    }

    private let encoder: MLModel
    private let decoder: MLModel
    private let joint: MLModel
    private let vocabulary: GigaAMVocabulary
    private let frontend = GigaAMLogMelFrontend()
    private let lock = NSLock()
    private var activeRequestID = UUID()

    /// Loads the models from `modelDirectoryURL`, compiling any model that has only its package
    /// there first.
    public init(
        modelDirectoryURL: URL,
        encoderComputeUnits: MLComputeUnits = .cpuOnly
    ) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: modelDirectoryURL.path) else {
            throw ParakeetError.modelNotFound
        }

        do {
            try GigaAMModelFiles.compileModelPackages(
                in: modelDirectoryURL,
                removingPackages: false,
                fileManager: fileManager
            )
            vocabulary = try GigaAMVocabulary(
                contentsOf: modelDirectoryURL.appendingPathComponent(GigaAMModelFiles.vocabularyFilename)
            )

            let encoderConfiguration = MLModelConfiguration()
            encoderConfiguration.computeUnits = encoderComputeUnits
            let stepConfiguration = MLModelConfiguration()
            stepConfiguration.computeUnits = .cpuOnly

            encoder = try MLModel(
                contentsOf: GigaAMModelFiles.compiledModelURL(named: GigaAMModelFiles.encoderModelName, in: modelDirectoryURL),
                configuration: encoderConfiguration
            )
            decoder = try MLModel(
                contentsOf: GigaAMModelFiles.compiledModelURL(named: GigaAMModelFiles.decoderModelName, in: modelDirectoryURL),
                configuration: stepConfiguration
            )
            joint = try MLModel(
                contentsOf: GigaAMModelFiles.compiledModelURL(named: GigaAMModelFiles.jointModelName, in: modelDirectoryURL),
                configuration: stepConfiguration
            )
        } catch GigaAMError.missingModel {
            throw ParakeetError.modelNotFound
        } catch {
            Self.debugLog("load failed: \(error)")
            throw ParakeetError.initializationFailed
        }
    }

    public func transcribe(audioFrames: [Float], params: ParakeetParams) async throws -> ParakeetTranscriptionResult {
        let requestID = beginRequest()
        var samples = audioFrames
        if samples.count < GigaAMLogMelFrontend.fftLength {
            samples.append(contentsOf: repeatElement(0, count: GigaAMLogMelFrontend.fftLength - samples.count))
        }

        let windows = GigaAMAudioWindowPlanner.windows(
            sampleCount: samples.count,
            maximumWindowSamples: Self.maximumWindowSamples,
            samples: samples
        )

        var texts: [String] = []
        var confidences: [Float] = []
        for window in windows {
            await Task.yield()
            try throwIfCancelled(requestID)

            let emitted: [GigaAMEmittedToken]
            do {
                emitted = try samples[window.startSample..<window.endSample].withUnsafeBufferPointer { buffer in
                    try decodeWindow(buffer, requestID: requestID)
                }
            } catch let error as ParakeetError {
                throw error
            } catch {
                throw ParakeetError.transcriptionFailed(code: -1, message: String(describing: error))
            }

            let text = vocabulary.text(for: emitted.map(\.tokenID))
            if !text.isEmpty {
                texts.append(text)
            }
            confidences.append(contentsOf: emitted.map(\.confidence))
        }

        await Task.yield()
        try throwIfCancelled(requestID)

        let text = texts.joined(separator: " ")
        let averageConfidence = confidences.isEmpty ? nil : confidences.reduce(0, +) / Float(confidences.count)
        let durationMilliseconds = Int((Double(audioFrames.count) / Double(GigaAMLogMelFrontend.sampleRate)) * 1_000)
        let segments = text.isEmpty
            ? []
            : [
                ParakeetSegment(
                    startTime: 0,
                    endTime: max(0, durationMilliseconds),
                    text: text,
                    confidence: averageConfidence,
                    noSpeechProbability: nil
                ),
            ]
        return ParakeetTranscriptionResult(segments: segments)
    }

    public func cancelCurrentTranscription() {
        lock.lock()
        activeRequestID = UUID()
        lock.unlock()
    }

    public func unload() {
        cancelCurrentTranscription()
    }

    // MARK: - Window decoding

    private func decodeWindow(_ samples: UnsafeBufferPointer<Float>, requestID: UUID) throws -> [GigaAMEmittedToken] {
        let features = try MLMultiArray(
            shape: [1, NSNumber(value: GigaAMLogMelFrontend.melBinCount), NSNumber(value: Self.encoderFrameCapacity)],
            dataType: .float32
        )
        let melFrameCount = features.withUnsafeMutableBytes { bytes, _ in
            frontend.writePaddedFeatures(
                for: samples,
                into: bytes.baseAddress!.assumingMemoryBound(to: Float.self),
                frameStride: Self.encoderFrameCapacity
            )
        }
        guard melFrameCount > 0 else { return [] }

        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: Int32(melFrameCount))

        let encoderOutput = try encoder.prediction(
            from: MLDictionaryFeatureProvider(dictionary: [
                "features": MLFeatureValue(multiArray: features),
                "length": MLFeatureValue(multiArray: length),
            ])
        )
        try throwIfCancelled(requestID)

        guard let encoded = encoderOutput.featureValue(for: "encoded")?.multiArrayValue else {
            throw GigaAMError.unexpectedModelOutput("encoded")
        }
        let encodedFrameCount = min(Self.encodedFrameCount(forMelFrameCount: melFrameCount), Self.encodedFrameCapacity)
        let frames = try Self.frameMajorEncoderFrames(from: encoded, frameCount: encodedFrameCount)

        let steps = try CoreMLTransducerSteps(
            decoder: decoder,
            joint: joint,
            encoderFrames: frames,
            blankTokenID: vocabulary.blankTokenID
        )
        return try GigaAMGreedyDecoder.decode(
            encoderFrameCount: encodedFrameCount,
            blankTokenID: vocabulary.blankTokenID,
            steps: steps,
            checkCancellation: { try self.throwIfCancelled(requestID) }
        )
    }

    /// The encoder's 4x subsampling: two stride-2 stages, `((frames + 1) / 2 + 1) / 2`.
    static func encodedFrameCount(forMelFrameCount melFrameCount: Int) -> Int {
        ((melFrameCount + 1) / 2 + 1) / 2
    }

    /// Converts the encoder's `[1, 768, 750]` output (fp16 or fp32, any strides) into
    /// `frameCount` frames of 768 floats each.
    static func frameMajorEncoderFrames(from encoded: MLMultiArray, frameCount: Int) throws -> [Float] {
        let shape = encoded.shape.map(\.intValue)
        guard shape.count == 3, shape[0] == 1, shape[1] == encoderHiddenSize, shape[2] >= frameCount else {
            throw GigaAMError.unexpectedModelOutput("encoded shape \(shape)")
        }
        let strides = encoded.strides.map(\.intValue)
        let hidden = encoderHiddenSize
        var channelMajor = [Float](repeating: 0, count: hidden * frameCount)

        try encoded.withUnsafeBytes { bytes in
            switch encoded.dataType {
            case .float16:
                let source = bytes.baseAddress!.assumingMemoryBound(to: UInt16.self)
                if strides[2] == 1 {
                    channelMajor.withUnsafeMutableBufferPointer { destination in
                        var sourceBuffer = vImage_Buffer(
                            data: UnsafeMutableRawPointer(mutating: source),
                            height: vImagePixelCount(hidden),
                            width: vImagePixelCount(frameCount),
                            rowBytes: strides[1] * MemoryLayout<UInt16>.stride
                        )
                        var destinationBuffer = vImage_Buffer(
                            data: destination.baseAddress!,
                            height: vImagePixelCount(hidden),
                            width: vImagePixelCount(frameCount),
                            rowBytes: frameCount * MemoryLayout<Float>.stride
                        )
                        vImageConvert_Planar16FtoPlanarF(&sourceBuffer, &destinationBuffer, vImage_Flags(kvImageNoFlags))
                    }
                } else {
                    for channel in 0..<hidden {
                        for frame in 0..<frameCount {
                            let bits = source[channel * strides[1] + frame * strides[2]]
                            channelMajor[channel * frameCount + frame] = Float(float16Bits: bits)
                        }
                    }
                }
            case .float32:
                let source = bytes.baseAddress!.assumingMemoryBound(to: Float.self)
                for channel in 0..<hidden {
                    for frame in 0..<frameCount {
                        channelMajor[channel * frameCount + frame] = source[channel * strides[1] + frame * strides[2]]
                    }
                }
            default:
                throw GigaAMError.unexpectedModelOutput("encoded data type \(encoded.dataType.rawValue)")
            }
        }

        var frameMajor = [Float](repeating: 0, count: hidden * frameCount)
        vDSP_mtrans(channelMajor, 1, &frameMajor, 1, vDSP_Length(frameCount), vDSP_Length(hidden))
        return frameMajor
    }

    // MARK: - Requests

    private func beginRequest() -> UUID {
        lock.lock()
        defer { lock.unlock() }
        let requestID = UUID()
        activeRequestID = requestID
        return requestID
    }

    private func throwIfCancelled(_ requestID: UUID) throws {
        lock.lock()
        let isCurrent = activeRequestID == requestID
        lock.unlock()
        if Task.isCancelled || !isCurrent {
            throw ParakeetError.cancelled
        }
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        print("[GigaAMCoreML] \(message)")
        #endif
    }
}

/// The prediction and joint networks as Core ML steps over one window's encoder frames.
private struct CoreMLTransducerSteps: GigaAMTransducerSteps {
    struct Prediction {
        let output: MLMultiArray
        let hidden: MLMultiArray
        let cell: MLMultiArray
    }

    let decoder: MLModel
    let joint: MLModel
    let encoderFrames: [Float]
    let blankTokenID: Int
    let encoderFrame: MLMultiArray

    init(decoder: MLModel, joint: MLModel, encoderFrames: [Float], blankTokenID: Int) throws {
        self.decoder = decoder
        self.joint = joint
        self.encoderFrames = encoderFrames
        self.blankTokenID = blankTokenID
        self.encoderFrame = try MLMultiArray(
            shape: [1, NSNumber(value: GigaAMCoreMLBackend.encoderHiddenSize)],
            dataType: .float32
        )
    }

    func initialPrediction() throws -> Prediction {
        let shape: [NSNumber] = [1, 1, NSNumber(value: GigaAMCoreMLBackend.predictorHiddenSize)]
        let hidden = try MLMultiArray(shape: shape, dataType: .float32)
        let cell = try MLMultiArray(shape: shape, dataType: .float32)
        for array in [hidden, cell] {
            array.withUnsafeMutableBytes { bytes, _ in
                _ = bytes.initializeMemory(as: UInt8.self, repeating: 0)
            }
        }
        return try step(tokenID: blankTokenID, hidden: hidden, cell: cell)
    }

    func prediction(after tokenID: Int, from prediction: Prediction) throws -> Prediction {
        try step(tokenID: tokenID, hidden: prediction.hidden, cell: prediction.cell)
    }

    func logits(encoderFrame frame: Int, prediction: Prediction) throws -> [Float] {
        let hidden = GigaAMCoreMLBackend.encoderHiddenSize
        encoderFrames.withUnsafeBufferPointer { source in
            encoderFrame.withUnsafeMutableBytes { bytes, _ in
                bytes.baseAddress!.copyMemory(
                    from: source.baseAddress! + frame * hidden,
                    byteCount: hidden * MemoryLayout<Float>.stride
                )
            }
        }

        let output = try joint.prediction(
            from: MLDictionaryFeatureProvider(dictionary: [
                "enc_t": MLFeatureValue(multiArray: encoderFrame),
                "dec_t": MLFeatureValue(multiArray: prediction.output),
            ])
        )
        guard let logits = output.featureValue(for: "logits")?.multiArrayValue else {
            throw GigaAMError.unexpectedModelOutput("logits")
        }
        return try Self.floats(from: logits)
    }

    private func step(tokenID: Int, hidden: MLMultiArray, cell: MLMultiArray) throws -> Prediction {
        let token = try MLMultiArray(shape: [1, 1], dataType: .int32)
        token[0] = NSNumber(value: Int32(tokenID))
        let output = try decoder.prediction(
            from: MLDictionaryFeatureProvider(dictionary: [
                "token": MLFeatureValue(multiArray: token),
                "h_in": MLFeatureValue(multiArray: hidden),
                "c_in": MLFeatureValue(multiArray: cell),
            ])
        )
        guard let decoded = output.featureValue(for: "dec_out")?.multiArrayValue,
              let nextHidden = output.featureValue(for: "h_out")?.multiArrayValue,
              let nextCell = output.featureValue(for: "c_out")?.multiArrayValue else {
            throw GigaAMError.unexpectedModelOutput("dec_out/h_out/c_out")
        }
        return Prediction(output: decoded, hidden: nextHidden, cell: nextCell)
    }

    /// The values of a `[1, n]` array in order.
    static func floats(from array: MLMultiArray) throws -> [Float] {
        let count = array.count
        let stride = array.strides.last?.intValue ?? 1
        return try array.withUnsafeBytes { bytes in
            switch array.dataType {
            case .float32:
                let source = bytes.baseAddress!.assumingMemoryBound(to: Float.self)
                return (0..<count).map { source[$0 * stride] }
            case .float16:
                let source = bytes.baseAddress!.assumingMemoryBound(to: UInt16.self)
                return (0..<count).map { Float(float16Bits: source[$0 * stride]) }
            default:
                throw GigaAMError.unexpectedModelOutput("logits data type \(array.dataType.rawValue)")
            }
        }
    }
}

extension Float {
    /// An IEEE 754 half-precision value, without `Float16`, which Intel Macs lack.
    init(float16Bits bits: UInt16) {
        let sign = UInt32(bits & 0x8000) << 16
        let exponent = Int((bits >> 10) & 0x1F)
        let mantissa = UInt32(bits & 0x03FF)
        let value: UInt32
        if exponent == 0 {
            if mantissa == 0 {
                value = sign
            } else {
                var normalizedMantissa = mantissa
                var shift = 0
                while normalizedMantissa & 0x0400 == 0 {
                    normalizedMantissa <<= 1
                    shift += 1
                }
                value = sign | UInt32(127 - 15 - shift + 1) << 23 | (normalizedMantissa & 0x03FF) << 13
            }
        } else if exponent == 0x1F {
            value = sign | 0x7F80_0000 | mantissa << 13
        } else {
            value = sign | UInt32(exponent - 15 + 127) << 23 | mantissa << 13
        }
        self = Float(bitPattern: value)
    }
}
#endif
