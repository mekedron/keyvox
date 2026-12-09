import Foundation
import KeyVoxPredictiveKeyboard
import KeyVoxTypingSimulation

/// `bars`: for each probe, types its context words and the first letters of a word through
/// the shipping KeyVox typing session, every tap at its key's center, and records the
/// suggestion bar, in the format the Apple keyboard baseline runner records bars in. A probe
/// with `text` instead reads the bar for that text before the cursor, punctuation included,
/// and records how long the bar took to work out. With `--ranked`, a bar is recorded best
/// first, without the typed letters, for scoring how often the bar offers the word meant.
enum BarsCommand {
    struct Probe: Codable {
        let context: [String]
        let prefix: String
        let text: String?
        var bar: [String]?
        /// How long the prediction for a `text` probe took, in milliseconds.
        var milliseconds: Double?
    }

    static func run(_ options: HarnessCommand.BarsOptions) throws {
        var probes = try JSONDecoder().decode(
            [Probe].self,
            from: Data(contentsOf: URL(fileURLWithPath: options.probesPath))
        )
        let setup = try EngineSetup(languageIdentifier: options.languageIdentifier)
        let computer = PredictionComputer(engine: setup.engine, parameters: options.parameters)
        computer.updateKeyboardGeometry(
            setup.layout.predictionGeometry,
            spaceBars: setup.layout.spaceBarFrames,
            keyboardSize: setup.layout.keyboardSize
        )
        try computer.updateVocabulary(PersonalVocabulary(
            words: options.personalWords,
            knownNames: options.knownNames,
            textReplacements: []
        ))
        let typer = SessionTyper(
            computer: computer,
            typingLanguage: setup.engine.language,
            layout: setup.layout,
            contestedTaps: ContestedTapPolicy(parameters: ContestedTapPolicy.standardParameters)
        )
        var elapsed: [Double] = []
        for index in probes.indices {
            let bar: SuggestionBar
            if let text = probes[index].text {
                let request = PredictiveTypingSession(language: setup.engine.language).request(textBeforeCursor: text + probes[index].prefix)
                let started = ContinuousClock.now
                bar = try computer.compute(request).bar
                let milliseconds = EngineSetup.milliseconds(since: started)
                probes[index].milliseconds = milliseconds
                elapsed.append(milliseconds)
            } else {
                bar = try typer.bar(afterTyping: probes[index].context, prefix: probes[index].prefix)
            }
            probes[index].bar = options.ranked
                ? [bar.primary, bar.leading, bar.trailing].compactMap { $0 }.filter { $0.kind != .typed }.map(\.text)
                : bar.items.map(\.text)
        }
        try JSONEncoder().encode(probes).write(to: URL(fileURLWithPath: options.outputPath))
        print("\(probes.count) bars written to \(options.outputPath)")
        let sorted = elapsed.sorted()
        if let slowest = sorted.last {
            let percentile = { (fraction: Double) in sorted[Int((Double(sorted.count - 1) * fraction).rounded())] }
            print(String(
                format: "bars worked out in %.3f ms on average, %.3f ms at the median, %.3f ms at the 95th percentile, %.3f ms at most, over %d requests",
                sorted.reduce(0, +) / Double(sorted.count), percentile(0.5), percentile(0.95), slowest, sorted.count
            ))
        }
        print(String(
            format: "engine started in %.1f ms adding %.1f MB; the process's footprint is now %.1f MB",
            setup.startupMilliseconds,
            MemoryFootprint.megabytes(setup.startupFootprintBytes),
            MemoryFootprint.megabytes(MemoryFootprint.current())
        ))
    }
}
