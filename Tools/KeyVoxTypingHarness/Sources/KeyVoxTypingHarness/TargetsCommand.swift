import Foundation
import KeyVoxPredictiveKeyboard
import KeyVoxTypingSimulation

/// `targets`: types a plan through the shipping typing session as `compare` does, once with the
/// letter keys at their frames and once for each setting of the keys' targets given
/// (`AdaptiveKeyTargets`), and prints for each how many letters and words the taps typed wrong
/// before autocorrection and how many words came out right after it, for every word and for the
/// words by how often the language writes them: common dictionary words, rare ones, and words
/// the dictionary lacks, the words a typist means that the keys least expect.
enum TargetsCommand {
    /// A dictionary word written less often than once in this many words counts as rare.
    static let rareWordFrequency = 1e-6

    enum WordKind: Int, CaseIterable {
        case common, rare, unknown

        var name: String {
            switch self {
            case .common: "common"
            case .rare: "rare"
            case .unknown: "unknown"
            }
        }
    }

    struct Tally {
        var letters = 0
        var letterErrors = 0
        var words = 0
        var mistypedWords = 0
        var correctWords = 0

        mutating func record(tapped: String, typed: String, final: String?, truth: String) {
            letters += tapped.count
            let distance = Self.editDistance(Array(tapped), Array(typed))
            letterErrors += distance
            words += 1
            mistypedWords += distance > 0 ? 1 : 0
            correctWords += final == truth ? 1 : 0
        }

        static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
            var previous = Array(0...b.count)
            for (i, left) in a.enumerated() {
                var current = [i + 1] + Array(repeating: 0, count: b.count)
                for (j, right) in b.enumerated() {
                    current[j + 1] = min(previous[j] + (left == right ? 0 : 1), previous[j + 1] + 1, current[j] + 1)
                }
                previous = current
            }
            return previous[b.count]
        }
    }

    static func run(_ options: HarnessCommand.TargetsOptions) throws {
        let plan = try options.source.resolvePlan()
        let setup = try EngineSetup(languageIdentifier: plan.languageIdentifier)
        let computer = PredictionComputer(engine: setup.engine)
        computer.updateKeyboardGeometry(
            setup.layout.predictionGeometry,
            spaceBars: setup.layout.spaceBarFrames,
            keyboardSize: setup.layout.keyboardSize
        )
        let kinds = try plan.sentences.map { sentence in
            try sentence.truthWords.map { word -> WordKind in
                let analysis = try setup.engine.analyze(word: word)
                guard analysis.wordIsValid else { return .unknown }
                return analysis.unigramLogProbability < log(rareWordFrequency) ? .rare : .common
            }
        }
        let wordCount = kinds.reduce(0) { $0 + $1.count }
        let kindCounts = WordKind.allCases.map { kind in kinds.reduce(0) { $0 + $1.filter { $0 == kind }.count } }
        print("\(plan.languageIdentifier): \(plan.sentences.count) sentences, \(wordCount) words "
            + "(common \(kindCounts[0]), rare \(kindCounts[1]), unknown \(kindCounts[2])), "
            + "noise \(plan.noiseInKeyPitches) key pitches, seed \(plan.seed)")
        try printTimes(plan: plan, computer: computer, parameters: options.settings.first ?? AdaptiveKeyTargets.standardParameters)
        print("setting\tletters wrong\twords mistyped\tfinal correct\t"
            + WordKind.allCases.map { "\($0.name): letters wrong\tmistyped\tfinal correct" }.joined(separator: "\t"))

        let settings: [AdaptiveKeyTargets.Parameters?] = (options.includesPlainKeys ? [nil] : []) + options.settings
        for setting in settings {
            let typer = SessionTyper(
                computer: computer,
                typingLanguage: setup.engine.language,
                layout: setup.layout,
                contestedTaps: ContestedTapPolicy(),
                adaptiveKeyTargets: setting
            )
            var all = Tally()
            var byKind = [Tally](repeating: Tally(), count: WordKind.allCases.count)
            for (sentence, sentenceKinds) in zip(plan.sentences, kinds) {
                let typed = try typer.type(words: sentence.words, taps: sentence.taps)
                let finals = WordAlignment.align(
                    intended: sentence.truthWords,
                    produced: AppleBaselineResults.words(in: typed.text)
                )
                for index in sentence.words.indices {
                    let tapped = sentence.words[index].filter { $0 != "'" }
                    let typedWord = typed.typedWords[index].lowercased().filter { $0 != "'" }
                    all.record(tapped: tapped, typed: typedWord, final: finals[index], truth: sentence.truthWords[index])
                    byKind[sentenceKinds[index].rawValue].record(
                        tapped: tapped,
                        typed: typedWord,
                        final: finals[index],
                        truth: sentence.truthWords[index]
                    )
                }
            }
            let columns = [describe(setting), summary(all)] + byKind.map(summary)
            print(columns.joined(separator: "\t"))
        }
    }

    /// How long working out the targets takes, as the keyboard works them out after every letter:
    /// for every prefix of the plan's first words, after the words before them.
    private static func printTimes(plan: TypingPlan, computer: PredictionComputer, parameters: AdaptiveKeyTargets.Parameters) throws {
        var times: [Double] = []
        for sentence in plan.sentences.prefix(40) {
            for (index, word) in sentence.words.enumerated() {
                let previousWords = Array(sentence.words[..<index].reversed().prefix(3))
                let letters = Array(word.filter { $0 != "'" })
                for count in (parameters.appliesAtWordStart ? 0 : 1)..<max(letters.count, 1) {
                    let request = KeyTargetsRequest(typedLetters: String(letters[..<count]), previousWords: previousWords)
                    let started = ContinuousClock.now
                    _ = try computer.adaptiveKeyTargets(for: request, parameters: parameters)
                    times.append(EngineSetup.milliseconds(since: started))
                }
            }
        }
        times.sort()
        guard times.isEmpty == false else { return }
        print(String(
            format: "targets worked out in %.2f ms on average, %.2f ms at the median, %.2f ms at the 99th percentile, %.2f ms at most, over %d requests",
            times.reduce(0, +) / Double(times.count),
            times[times.count / 2],
            times[min(times.count - 1, times.count * 99 / 100)],
            times.last ?? 0,
            times.count
        ))
    }

    private static func describe(_ setting: AdaptiveKeyTargets.Parameters?) -> String {
        guard let setting else { return "plain keys" }
        return String(
            format: "spread %.2f weight %.2f reach %.2f floor %.2f%@",
            setting.touchStandardDeviation,
            setting.languageWeight,
            setting.maximumReach,
            setting.letterFloor,
            setting.appliesAtWordStart ? " word start" : ""
        )
    }

    private static func summary(_ tally: Tally) -> String {
        String(
            format: "%.2f%% (%d/%d)\t%.2f%% (%d/%d)\t%.2f%% (%d/%d)",
            percent(tally.letterErrors, tally.letters), tally.letterErrors, tally.letters,
            percent(tally.mistypedWords, tally.words), tally.mistypedWords, tally.words,
            percent(tally.correctWords, tally.words), tally.correctWords, tally.words
        )
    }

    private static func percent(_ count: Int, _ total: Int) -> Double {
        EvaluationReport.rate(count, of: total) * 100
    }
}
