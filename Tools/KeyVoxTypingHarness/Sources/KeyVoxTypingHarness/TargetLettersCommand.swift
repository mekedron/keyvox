import CoreGraphics
import Foundation
import KeyVoxPredictiveKeyboard
import KeyVoxTypingSimulation

/// `target-letters`: how often a tap meant for a letter lands on another letter key, with the
/// letter keys at their frames and with their targets following the typing (`AdaptiveKeyTargets`),
/// over many more words than `targets` types whole: every word of the corpus's sentences, by how
/// often the language writes it, each letter tapped many times with Gaussian finger noise after
/// the word's earlier letters typed right and the sentence's words before it. It shows what the
/// targets do to the words a typist means that the keys least expect, rare words and words the
/// dictionary lacks, letter by letter, without autocorrection or the words around changing.
enum TargetLettersCommand {
    static func run(_ options: HarnessCommand.TargetLettersOptions) throws {
        let language = options.languageIdentifier
        let setup = try EngineSetup(languageIdentifier: language)
        let computer = PredictionComputer(engine: setup.engine)
        computer.updateKeyboardGeometry(
            setup.layout.predictionGeometry,
            spaceBars: setup.layout.spaceBarFrames,
            keyboardSize: setup.layout.keyboardSize
        )
        let layout = setup.layout
        let keys = layout.keyFrames.sorted { $0.key < $1.key }.map { AdaptiveKeyTargets.Key(letter: $0.key, frame: $0.value) }
        var shuffle = SeededRandomGenerator(seed: options.seed ^ 0x5EED)
        let sentences = try CorpusLoader.sentences(from: options.corpusPaths)
            .compactMap { SentenceWords(sentence: $0, layout: layout) }
            .shuffled(using: &shuffle)
            .prefix(options.sentenceLimit)
        var taps = SeededRandomGenerator(seed: options.seed)
        // Per setting (plain keys first), per word kind: letters tapped and typed wrong.
        var tallies = [[(letters: Int, wrong: Int)]](
            repeating: Array(repeating: (0, 0), count: TargetsCommand.WordKind.allCases.count),
            count: options.settings.count + 1
        )
        var kindCounts = Array(repeating: 0, count: TargetsCommand.WordKind.allCases.count)
        for sentence in sentences {
            for (index, word) in sentence.words.enumerated() {
                let analysis = try setup.engine.analyze(word: word)
                let kind: TargetsCommand.WordKind = analysis.wordIsValid == false ? .unknown
                    : analysis.unigramLogProbability < log(TargetsCommand.rareWordFrequency) ? .rare : .common
                kindCounts[kind.rawValue] += 1
                let previousWords = Array(sentence.words[..<index].reversed().prefix(3))
                let letters = Array(word.filter { $0 != "'" })
                for (position, letter) in letters.enumerated() {
                    guard layout.popupLetters[letter] == nil, let center = layout.center(of: letter),
                          let intended = keys.firstIndex(where: { $0.letter == letter }) else { continue }
                    let request = KeyTargetsRequest(typedLetters: String(letters[..<position]), previousWords: previousWords)
                    let targets = try options.settings.map { try computer.adaptiveKeyTargets(for: request, parameters: $0) }
                    for _ in 0..<options.tapsPerLetter {
                        let offset = TypingPlanBuilder.gaussianPair(standardDeviation: options.noiseInKeyPitches, generator: &taps)
                        let touch = CGPoint(x: center.x + offset[0] * layout.keyPitch.width, y: center.y + offset[1] * layout.keyPitch.height)
                        let landed = layout.key(at: touch).flatMap { key -> Int? in
                            guard case let .letter(landedLetter) = key.key else { return nil }
                            return keys.firstIndex { $0.letter == landedLetter }
                        }
                        record(&tallies[0][kind.rawValue], typed: landed, intended: intended)
                        for (settingIndex, setting) in targets.enumerated() {
                            let typed = landed.map { landed in
                                setting?.targetIndex(forTouchAt: touch, landedOn: landed, keys: keys, pitch: layout.keyPitch) ?? landed
                            }
                            record(&tallies[settingIndex + 1][kind.rawValue], typed: typed, intended: intended)
                        }
                    }
                }
            }
        }
        print("\(language): \(sentences.count) sentences, words common \(kindCounts[0]), rare \(kindCounts[1]), "
            + "unknown \(kindCounts[2]); \(options.tapsPerLetter) taps a letter, noise \(options.noiseInKeyPitches) key pitches")
        print("setting\t" + TargetsCommand.WordKind.allCases.map { "\($0.name) letters wrong" }.joined(separator: "\t"))
        for (index, tally) in tallies.enumerated() {
            let name = index == 0 ? "plain keys" : describe(options.settings[index - 1])
            print(([name] + tally.map { String(format: "%.2f%% (%d/%d)", 100 * Double($0.wrong) / Double(max($0.letters, 1)), $0.wrong, $0.letters) })
                .joined(separator: "\t"))
        }
    }

    private static func record(_ tally: inout (letters: Int, wrong: Int), typed: Int?, intended: Int) {
        tally.letters += 1
        tally.wrong += typed == intended ? 0 : 1
    }

    private static func describe(_ setting: AdaptiveKeyTargets.Parameters) -> String {
        String(
            format: "spread %.2f weight %.2f reach %.2f floor %.2f%@",
            setting.touchStandardDeviation,
            setting.languageWeight,
            setting.maximumReach,
            setting.letterFloor,
            setting.appliesAtWordStart ? " word start" : ""
        )
    }
}
