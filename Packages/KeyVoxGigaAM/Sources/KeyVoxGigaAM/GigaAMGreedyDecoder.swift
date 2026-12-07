import Accelerate
import Foundation

/// One step of an RNN-T: the prediction network and the joint network.
protocol GigaAMTransducerSteps {
    associatedtype Prediction

    /// The prediction for the start of a decode: the blank token from a zero state.
    func initialPrediction() throws -> Prediction

    /// The prediction after `tokenID` was emitted on top of `prediction`.
    func prediction(after tokenID: Int, from prediction: Prediction) throws -> Prediction

    /// The joint network's logits over the vocabulary plus blank for one encoder frame.
    func logits(encoderFrame: Int, prediction: Prediction) throws -> [Float]
}

struct GigaAMEmittedToken: Equatable {
    let tokenID: Int
    let encoderFrame: Int
    /// The softmax probability of the emitted token.
    let confidence: Float
}

/// Greedy RNN-T decoding as in `gigaam.decoding.RNNTGreedyDecoding`: blank moves to the next
/// encoder frame and keeps the prediction state; any other token is emitted, advances the
/// prediction network, and stays on the frame, at most `maxSymbolsPerFrame` times.
enum GigaAMGreedyDecoder {
    static let defaultMaxSymbolsPerFrame = 10

    static func decode<Steps: GigaAMTransducerSteps>(
        encoderFrameCount: Int,
        blankTokenID: Int,
        maxSymbolsPerFrame: Int = defaultMaxSymbolsPerFrame,
        steps: Steps,
        checkCancellation: () throws -> Void = {}
    ) throws -> [GigaAMEmittedToken] {
        guard encoderFrameCount > 0 else { return [] }

        var emitted: [GigaAMEmittedToken] = []
        var prediction = try steps.initialPrediction()
        var frame = 0
        var symbolsOnFrame = 0

        while frame < encoderFrameCount {
            if frame % 32 == 0, symbolsOnFrame == 0 {
                try checkCancellation()
            }
            let logits = try steps.logits(encoderFrame: frame, prediction: prediction)
            let (tokenID, confidence) = argmaxWithSoftmaxProbability(logits)

            if tokenID == blankTokenID || tokenID < 0 {
                frame += 1
                symbolsOnFrame = 0
                continue
            }

            emitted.append(GigaAMEmittedToken(tokenID: tokenID, encoderFrame: frame, confidence: confidence))
            prediction = try steps.prediction(after: tokenID, from: prediction)
            symbolsOnFrame += 1
            if symbolsOnFrame >= maxSymbolsPerFrame {
                frame += 1
                symbolsOnFrame = 0
            }
        }

        return emitted
    }

    static func argmaxWithSoftmaxProbability(_ logits: [Float]) -> (index: Int, probability: Float) {
        guard !logits.isEmpty else { return (-1, 0) }
        var maximum: Float = 0
        var maximumIndex: vDSP_Length = 0
        vDSP_maxvi(logits, 1, &maximum, &maximumIndex, vDSP_Length(logits.count))

        var shifted = [Float](repeating: 0, count: logits.count)
        var negativeMaximum = -maximum
        vDSP_vsadd(logits, 1, &negativeMaximum, &shifted, 1, vDSP_Length(logits.count))
        var count = Int32(logits.count)
        vvexpf(&shifted, shifted, &count)
        var sum: Float = 0
        vDSP_sve(shifted, 1, &sum, vDSP_Length(shifted.count))
        let probability = sum > 0 && sum.isFinite ? 1 / sum : 0
        return (Int(maximumIndex), probability)
    }
}
