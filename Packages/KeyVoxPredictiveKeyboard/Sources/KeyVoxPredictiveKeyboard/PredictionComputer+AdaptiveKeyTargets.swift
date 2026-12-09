import Foundation

extension PredictionComputer {
    /// How many of the dictionary's likeliest words each letter that could come next is weighed
    /// by: the most an exact look under the letters gives at once.
    static let keyTargetWordsPerLetter = 8

    /// The letter keys' targets for the next tap after `request` (`AdaptiveKeyTargets`), or nil
    /// where every key keeps the frame it is drawn with: before a word when `parameters` leave a
    /// word's first letter alone, and after letters that begin no word the keyboard knows.
    ///
    /// How likely each letter is next is how likely, after the words before, the words are that
    /// the typed letters and that letter begin: the dictionary's likeliest words under each letter
    /// of the layout, the words that most often follow the word before (`WordFollowers`), and the
    /// user's own words and offered learned words, each scored in context as suggestions score
    /// them, the user's at least as likely as an everyday word. A word's next letter counts on the
    /// key a tap types it with: its own key, its plain letter's key, or the key whose held popup
    /// offers it. It reads only the words under the exact letters, never a typo-tolerant search,
    /// and leaves the engine's search sessions alone, so it is quick enough to work out after every
    /// change to the text and changes nothing the suggestions find.
    public func adaptiveKeyTargets(
        for request: KeyTargetsRequest,
        parameters: AdaptiveKeyTargets.Parameters
    ) throws -> AdaptiveKeyTargets? {
        let prefix = request.typedLetters
        guard prefix.isEmpty == false || parameters.appliesAtWordStart else { return nil }
        let state = personalState()
        let keys = state.keys
        // Sorted, as are the words below, so the sums come out the same in every process.
        let letters = keys.allLetters.sorted()
        let language = ContextLanguageScorer(engine: engine, vocabulary: state.vocabulary)

        var candidates = Set<String>()
        for letter in letters {
            candidates.formUnion(try engine.likeliestWords(
                startingWith: prefix + String(letter),
                limit: Self.keyTargetWordsPerLetter
            ))
        }
        if let previousWord = request.previousWords.first {
            candidates.formUnion(engine.wordFollowers.words(after: previousWord))
        }
        if prefix.isEmpty == false {
            candidates.formUnion(personalWords(startingWith: prefix))
        }

        var weights: [Character: Double] = [:]
        for candidate in candidates.sorted() {
            let word = candidate.lowercased()
            guard word.hasPrefix(prefix), let next = nextTappedKey(in: word, after: prefix, keys: keys) else { continue }
            let score = try language.score(of: word, previousWords: request.previousWords)
            let logProbability: Double
            if score.isDictionaryWord {
                logProbability = score.logProbability
            } else if state.learned.word(word)?.isOffered == true {
                logProbability = max(score.logProbability, ContextLanguageScorer.personalWordLogProbability)
            } else {
                continue
            }
            weights[next, default: 0] += exp(logProbability)
        }
        return AdaptiveKeyTargets(parameters: parameters, nextLetterWeights: weights, letters: letters)
    }

    /// The letter key a tap types the letter of `word` right after `prefix` with, or nil when no
    /// key does or the word ends there. An apostrophe is skipped, as people type contractions
    /// without it, except in a language whose accent key types it, where it is tapped there.
    private func nextTappedKey(in word: String, after prefix: String, keys: KeyCenterMap) -> Character? {
        var rest = word.dropFirst(prefix.count)
        if engine.language.accentKey == nil {
            rest = rest.drop { $0 == "'" }
        }
        guard let next = rest.first, next.isLetter else { return nil }
        if keys.center(of: next) != nil { return next }
        let plain = String(next).folding(options: .diacriticInsensitive, locale: nil)
        if plain.count == 1, let plainLetter = plain.first, keys.center(of: plainLetter) != nil {
            return plainLetter
        }
        return keys.offeringKey(of: next)
    }
}
