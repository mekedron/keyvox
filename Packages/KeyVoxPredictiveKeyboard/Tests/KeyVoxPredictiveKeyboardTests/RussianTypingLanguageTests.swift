import XCTest
@testable import KeyVoxPredictiveKeyboard

extension TypingLanguage {
    /// The bundled Russian language.
    static let russian: TypingLanguage = {
        do {
            return try TypingLanguage.bundled(identifier: "ru")
        } catch {
            fatalError("the bundled Russian typing language did not load: \(error)")
        }
    }()
}

/// Russian on the ЙЦУКЕН layout, as Apple's Russian keyboard lays it out.
final class RussianTypingLanguageTests: XCTestCase {
    private var computer: PredictionComputer!

    override func setUpWithError() throws {
        computer = PredictionComputer(engine: try PredictiveEngine(language: .russian))
    }

    func testRussianShowsTheCyrillicLayout() {
        let russian = TypingLanguage.russian
        XCTAssertEqual(russian.letterLayout.identifier, "Russian")
        XCTAssertEqual(russian.letterLayouts, ["Russian"])
        let rows = russian.letterLayout.rows.map { row in
            row.items.compactMap { item -> String? in
                if case let .character(character) = item { return character }
                return nil
            }.joined()
        }
        XCTAssertEqual(rows, ["йцукенгшщзх", "фывапролджэ", "ячсмитьбю"])
        XCTAssertEqual(russian.letterLayout.defaultGeometry.count, 31)
    }

    func testEditsTryEveryRussianLetter() {
        let letters = Set(TypingLanguage.russian.editLetters)
        for letter in "абвгдеёжзийклмнопрстуфхцчшщъыьэюя" {
            XCTAssertTrue(letters.contains(letter), String(letter))
        }
    }

    func testHeldKeysOfferЁAndЪ() throws {
        let held = try HeldKeyCharacters.bundled(for: .russian)
        XCTAssertEqual(held.offer(forKey: "е")?.characters, ["е", "ё"])
        XCTAssertEqual(held.offer(forKey: "ь")?.characters, ["ь", "ъ"])
        XCTAssertEqual(held.offer(forKey: "Е")?.characters, ["Е", "Ё"])
    }

    func testQuoteKeyTypesGuillemets() {
        let quotes = TypingLanguage.russian.quotes
        XCTAssertEqual(quotes.text(for: "\"", after: nil), "«")
        XCTAssertEqual(quotes.text(for: "\"", after: "«Привет"), "»")
    }

    func testASentenceStartsAfterAPeriod() {
        XCTAssertTrue(TypingLanguage.russian.startsSentence(after: "Привет. "))
        XCTAssertFalse(TypingLanguage.russian.startsSentence(after: "Привет, "))
    }

    func testCommonTyposAreCorrected() throws {
        XCTAssertEqual(try autocorrection(typing: "превет"), "привет")
        XCTAssertEqual(try autocorrection(typing: "я тебя лбблю"), "люблю")
        // A vowel written as heard, far from its key, is offered rather than replaced.
        let request = PredictiveTypingSession(language: .russian).request(textBeforeCursor: "спосибо")
        let words = try computer.compute(request).bar.items.map(\.text)
        XCTAssertTrue(words.contains("спасибо"), "Observed suggestions: \(words)")
    }

    func testEverydayWordsStayAsTyped() throws {
        for text in ["привет", "как дела", "я думаю что", "ещё", "сегодня"] {
            XCTAssertNil(try autocorrection(typing: text), "\(text) was changed")
        }
    }

    func testAMisspelledWordIsSuggestedRight() throws {
        let request = PredictiveTypingSession(language: .russian).request(textBeforeCursor: "здраствуйте")
        let words = try computer.compute(request).bar.items.map(\.text)
        XCTAssertTrue(words.contains("здравствуйте"), "Observed suggestions: \(words)")
    }

    func testAWordIsCompletedAndTheNextOneSuggested() throws {
        let completions = try computer.compute(
            PredictiveTypingSession(language: .russian).request(textBeforeCursor: "Спасиб")
        ).bar.items.map(\.text)
        XCTAssertTrue(completions.contains { $0.lowercased() == "спасибо" }, "Observed suggestions: \(completions)")

        let next = try computer.compute(
            PredictiveTypingSession(language: .russian).request(textBeforeCursor: "Как ")
        ).bar.items.map(\.text)
        XCTAssertFalse(next.isEmpty)
    }

    /// The space-bar replacement for the last typed word, with each letter tapped at its key's
    /// center.
    private func autocorrection(typing text: String) throws -> String? {
        let request = PredictiveTypingSession(language: .russian).request(textBeforeCursor: text)
        return try computer.compute(request).autocorrection
    }
}
