import Accelerate
import Foundation

/// Splits audio longer than the encoder's fixed window into windows that each fit it.
///
/// Each cut goes at the quietest stretch near the end of the window, so a word is rarely split,
/// the way GigaAM's own long-form transcription cuts at pauses. Windows do not overlap, so no
/// text needs merging; the decoded windows are joined with a space.
enum GigaAMAudioWindowPlanner {
    struct Window: Equatable {
        let startSample: Int
        let endSample: Int
    }

    /// How far back from a window's end the cut may move to find a pause.
    static let searchSpanSamples = 8 * GigaAMLogMelFrontend.sampleRate
    /// The stretch whose energy picks the cut.
    static let energyBlockSamples = GigaAMLogMelFrontend.sampleRate / 10
    static let energyHopSamples = GigaAMLogMelFrontend.sampleRate / 50

    static func windows(sampleCount: Int, maximumWindowSamples: Int, samples: [Float]) -> [Window] {
        guard sampleCount > 0 else { return [] }
        guard sampleCount > maximumWindowSamples else {
            return [Window(startSample: 0, endSample: sampleCount)]
        }

        var windows: [Window] = []
        var start = 0
        while sampleCount - start > maximumWindowSamples {
            let latestEnd = start + maximumWindowSamples
            let earliestEnd = max(start + maximumWindowSamples / 2, latestEnd - searchSpanSamples)
            let cut = quietestCut(in: samples, from: earliestEnd, to: latestEnd)
            windows.append(Window(startSample: start, endSample: cut))
            start = cut
        }
        windows.append(Window(startSample: start, endSample: sampleCount))
        return windows
    }

    /// The middle of the lowest-energy block between `lowerBound` and `upperBound`, preferring
    /// the latest block among equals so windows stay long.
    static func quietestCut(in samples: [Float], from lowerBound: Int, to upperBound: Int) -> Int {
        guard upperBound - lowerBound > energyBlockSamples else { return upperBound }

        var bestEnergy = Float.greatestFiniteMagnitude
        var bestCut = upperBound
        var blockStart = upperBound - energyBlockSamples
        samples.withUnsafeBufferPointer { buffer in
            while blockStart >= lowerBound {
                var energy: Float = 0
                vDSP_svesq(buffer.baseAddress! + blockStart, 1, &energy, vDSP_Length(energyBlockSamples))
                if energy < bestEnergy {
                    bestEnergy = energy
                    bestCut = blockStart + energyBlockSamples / 2
                }
                blockStart -= energyHopSamples
            }
        }
        return bestCut
    }
}
