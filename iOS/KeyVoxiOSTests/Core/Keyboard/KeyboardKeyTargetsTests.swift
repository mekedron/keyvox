import CoreGraphics
import Foundation
import KeyVoxPredictiveKeyboard
import Testing
import UIKit
@testable import KeyVox_iOS

/// The letter keys' touch targets on the keyboard (`AdaptiveKeyTargets`): the key grid gives a
/// touch near a likely letter's key to it as the finger lands, only on the letter page's letter
/// keys and never deep inside another key; a hold opens the popup of the key under the finger; the
/// coordinator works the targets out off the main thread and hands them over, none after a
/// deletion; and they follow the typing only where the field expects words and the setting is on.
@MainActor
struct KeyboardKeyTargetsTests {
    /// Targets where "e" is by far the likeliest letter next.
    private static let likelyE = AdaptiveKeyTargets(
        parameters: AdaptiveKeyTargets.standardParameters,
        nextLetterWeights: ["e": 1],
        letters: "qwertyuiopasdfghjklzxcvbnm"
    )

    private func grid() -> KeyboardKeyGridView {
        let grid = KeyboardKeyGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 216))
        grid.layoutIfNeeded()
        return grid
    }

    private func key(_ letter: String, in grid: KeyboardKeyGridView) throws -> KeyboardKeyView {
        try #require(grid.keyViews.first { $0.model.kind == .character(letter) })
    }

    private func frame(of keyView: KeyboardKeyView, in grid: KeyboardKeyGridView) -> CGRect {
        keyView.convert(keyView.bounds, to: grid)
    }

    @Test func aTouchBesideALikelyLettersKeyPressesThatKey() throws {
        let grid = grid()
        let e = try key("e", in: grid)
        let r = try key("r", in: grid)
        let besideE = CGPoint(x: frame(of: r, in: grid).minX + 2, y: frame(of: r, in: grid).midY)

        #expect(grid.keyView(at: besideE) === r)
        #expect(grid.targetedKeyView(at: besideE, targets: Self.likelyE) === e)
        #expect(grid.targetedKeyView(at: besideE, targets: nil) === r)
    }

    @Test func aTouchWellInsideAKeyPressesThatKey() throws {
        let grid = grid()
        let r = try key("r", in: grid)
        let middle = CGPoint(x: frame(of: r, in: grid).midX, y: frame(of: r, in: grid).midY)

        #expect(grid.targetedKeyView(at: middle, targets: Self.likelyE) === r)
    }

    @Test func otherPagesAndTheEmojiSearchKeepTheKeysToTheirFrames() throws {
        let grid = grid()
        grid.setLayout(
            symbolPage: .letters,
            keysMode: .full,
            isEmojiSearch: true,
            showsEmojiKey: true,
            showsNextKeyboardKey: false,
            fieldKeys: .standard
        )
        grid.layoutIfNeeded()
        let r = try key("r", in: grid)
        let besideE = CGPoint(x: frame(of: r, in: grid).minX + 2, y: frame(of: r, in: grid).midY)
        #expect(grid.targetedKeyView(at: besideE, targets: Self.likelyE) === r)

        grid.setLayout(
            symbolPage: .primary,
            keysMode: .full,
            isEmojiSearch: false,
            showsEmojiKey: true,
            showsNextKeyboardKey: false,
            fieldKeys: .standard
        )
        grid.layoutIfNeeded()
        let point = CGPoint(x: 100, y: 30)
        #expect(grid.targetedKeyView(at: point, targets: Self.likelyE) === grid.keyView(at: point))
    }

    @Test func aFingerLandingWhileAnotherFingersLetterWaitsHasNoTargets() throws {
        let grid = grid()
        grid.keyTargets = Self.likelyE
        #expect(grid.landingKeyTargets == Self.likelyE)

        let waiting = KeyboardKeyTouchSession(keyView: try key("a", in: grid), location: .zero, timestamp: 0)
        let finger = NSObject()
        grid.touchSessions[ObjectIdentifier(finger)] = waiting
        #expect(grid.landingKeyTargets == nil)

        waiting.hasTyped = true
        #expect(grid.landingKeyTargets == Self.likelyE)
    }

    @Test func aHoldIsOnTheKeyUnderTheFinger() throws {
        let grid = grid()
        let e = try key("e", in: grid)
        let r = try key("r", in: grid)
        let besideE = CGPoint(x: frame(of: r, in: grid).minX + 2, y: frame(of: r, in: grid).midY)
        let session = KeyboardKeyTouchSession(keyView: e, location: besideE, timestamp: 0)
        session.keyTargets = Self.likelyE

        #expect(grid.heldKeyView(for: session) === r)
        grid.pressHeldKey(r, for: session)
        #expect(session.keyView === r)

        let untargeted = KeyboardKeyTouchSession(keyView: e, location: besideE, timestamp: 0)
        #expect(grid.heldKeyView(for: untargeted) === e)
    }

    @Test func theCoordinatorHandsOverTargetsForATappedWordAndNoneAfterADeletion() async throws {
        var text = "so "
        let coordinator = KeyboardPredictionCoordinator(
            memory: TypingMemory(),
            textBeforeCursor: { text },
            selectedText: { nil },
            textAfterCursor: { nil },
            documentIdentifier: { nil }
        )
        coordinator.reset()
        var handedOver: [AdaptiveKeyTargets?] = []
        coordinator.onKeyTargetsChange = { handedOver.append($0) }
        for letter in "th" {
            text.append(letter)
            coordinator.recordTap(at: .zero)
            coordinator.textDidChange()
        }

        coordinator.updateKeyTargets(parameters: AdaptiveKeyTargets.standardParameters)
        #expect(handedOver.count == 1 && handedOver[0] == nil, "nothing is ready the moment the text changes")
        let targets = try #require(await nextTargets(after: 1, in: { handedOver }))
        let e = try #require(targets.letterLogProbabilities["e"])
        let w = try #require(targets.letterLogProbabilities["w"])
        #expect(e > w)

        // Worked out once the finger lands on the next letter, they are handed over with it.
        coordinator.prepareKeyTargets(afterTyping: "e")
        try await Task.sleep(for: .seconds(3))
        text.append("e")
        coordinator.recordTap(at: .zero)
        coordinator.textDidChange()
        let countBeforeE = handedOver.count
        coordinator.updateKeyTargets(parameters: AdaptiveKeyTargets.standardParameters)
        #expect(handedOver.count == countBeforeE + 1)
        #expect(handedOver.last.flatMap { $0 } != nil)

        text.removeLast()
        coordinator.textDidChange()
        coordinator.updateKeyTargets(parameters: AdaptiveKeyTargets.standardParameters)
        #expect(handedOver.last.flatMap { $0 } == nil)
        let countAfterDeletion = handedOver.count
        try await Task.sleep(for: .milliseconds(500))
        #expect(handedOver.count == countAfterDeletion, "nothing is worked out until the word ends")

        coordinator.updateKeyTargets(parameters: nil)
        #expect(handedOver.last.flatMap { $0 } == nil)
    }

    /// The first targets handed over after the first `count`, waiting up to ten seconds.
    private func nextTargets(after count: Int, in handedOver: () -> [AdaptiveKeyTargets?]) async -> AdaptiveKeyTargets? {
        for _ in 0..<200 {
            if let targets = handedOver().dropFirst(count).compactMap({ $0 }).first {
                return targets
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    @Test func theTargetsFollowTheTypingOnlyWhereTheFieldExpectsWords() throws {
        let suite = "KeyboardKeyTargetsTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let settings = KeyboardAppSettingsStore(defaults: defaults)
        func allows(_ proxy: FieldProxy) -> Bool {
            KeyboardTypingTraits(proxy: proxy, settings: settings, language: .bundledEnglish).allowsAdaptiveKeyTargets
        }

        #expect(allows(FieldProxy()))
        #expect(allows(FieldProxy(keyboardType: .URL)) == false)
        #expect(allows(FieldProxy(keyboardType: .emailAddress)) == false)
        #expect(allows(FieldProxy(contentType: .username)) == false)
        #expect(allows(FieldProxy(autocorrection: .no)) == false)
        #expect(allows(FieldProxy(contentType: .password)) == false)

        // The user's Auto-Correction setting leaves them be; their own setting turns them off.
        defaults.set(false, forKey: UserDefaultsKeys.autoCorrectionEnabled)
        #expect(allows(FieldProxy()))
        defaults.set(false, forKey: UserDefaultsKeys.adaptiveKeyTargetsEnabled)
        #expect(allows(FieldProxy()) == false)
        defaults.removePersistentDomain(forName: suite)
    }
}

private extension TypingLanguage {
    static let bundledEnglish: TypingLanguage = {
        do {
            return try TypingLanguage.bundled(identifier: "en")
        } catch {
            fatalError("the bundled English typing language did not load: \(error)")
        }
    }()
}

/// A text field with the keyboard type, content type, and autocorrection it is given.
private final class FieldProxy: NSObject, UITextDocumentProxy {
    var keyboardType: UIKeyboardType
    var autocorrectionType: UITextAutocorrectionType
    var textContentType: UITextContentType!

    init(
        keyboardType: UIKeyboardType = .default,
        contentType: UITextContentType? = nil,
        autocorrection: UITextAutocorrectionType = .default
    ) {
        self.keyboardType = keyboardType
        textContentType = contentType
        autocorrectionType = autocorrection
    }

    var documentContextBeforeInput: String? { nil }
    var documentContextAfterInput: String? { nil }
    var selectedText: String? { nil }
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier: UUID { UUID() }
    var hasText: Bool { false }

    func adjustTextPosition(byCharacterOffset offset: Int) {}
    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}
    func insertText(_ text: String) {}
    func deleteBackward() {}
}
