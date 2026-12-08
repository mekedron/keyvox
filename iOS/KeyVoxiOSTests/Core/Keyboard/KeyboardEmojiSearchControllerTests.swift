import KeyVoxPredictiveKeyboard
import Testing
import UIKit
@testable import KeyVox_iOS

/// Leaving and going on with the emoji search, and switching the typing language in it, as the
/// system emoji keyboard's search does (`EmojiLanguageProbeTests`): the emoji key in the search's
/// row goes back to the emoji page keeping the search, which tapping the field goes on with; done
/// ends it on the letter keys; and the space bar's slide switches the language while searching,
/// the search keeping its text and searching in the new language.
@MainActor
struct KeyboardEmojiSearchControllerTests {
    @Test func theEmojiKeyGoesBackToTheEmojiPageKeepingTheSearch() throws {
        let (controller, root) = try Self.searchingKeyboard()
        let keys = root.keyGridView.keyViews.map(\.model.kind)
        #expect(keys.contains(.emoji))
        #expect(keys.contains(.emojiSearchDone))
        Self.type("cat", into: controller)
        #expect(controller.emojiSearchText == "cat")

        #expect(controller.handleKeyActivation(Self.activation(.emoji)))

        #expect(controller.emojiPanel == .browsing)
        #expect(root.emojiPageView.isHidden == false)
        #expect(root.emojiSearchResultsView.isHidden)
        #expect(root.emojiSearchFieldView.isSearching == false)
        #expect(root.emojiSearchFieldView.text == "cat")
        #expect(controller.emojiSearchText == "cat")

        // Tapping the field goes on with the search the emoji key kept.
        root.emojiSearchFieldView.onBegin?()
        #expect(controller.emojiPanel == .searching)
        #expect(controller.emojiSearchText == "cat")
        #expect(root.emojiSearchFieldView.isSearching)
        Self.leave(controller)
    }

    @Test func doneStillEndsTheSearchOnTheLetterKeys() throws {
        let (controller, root) = try Self.searchingKeyboard()
        Self.type("dog", into: controller)

        #expect(controller.handleKeyActivation(Self.activation(.emojiSearchDone)))

        #expect(controller.emojiPanel == .closed)
        #expect(controller.symbolPage == .letters)
        #expect(controller.emojiSearchText.isEmpty)
        #expect(root.emojiSearchFieldView.isHidden)
        #expect(root.keyGridView.keyViews.contains { $0.model.kind == .returnKey })
    }

    @Test func leavingTheEmojiPageForgetsAKeptSearch() throws {
        let (controller, root) = try Self.searchingKeyboard()
        Self.type("sun", into: controller)
        controller.handleKeyActivation(Self.activation(.emoji))
        #expect(root.emojiSearchFieldView.text == "sun")

        controller.emojiPanel = .closed

        #expect(controller.emojiSearchText.isEmpty)
        #expect(root.emojiSearchFieldView.text.isEmpty)
    }

    @Test func theSpaceBarSlideSwitchesTheLanguageInTheSearch() throws {
        let (controller, root) = try Self.searchingKeyboard()
        let grid = root.keyGridView
        #expect(grid.isEmojiSearch)
        let wasAllowed = grid.allowsSpaceLanguageSlide
        defer { grid.allowsSpaceLanguageSlide = wasAllowed }
        let start = CGPoint(x: 150, y: 200)
        let width: CGFloat = 200
        let travel = KeyboardSpaceLanguageSlide.minimumTravel(spaceBarWidth: width)

        // With more than one language a slide switches, in the search as on the letter keys.
        grid.allowsSpaceLanguageSlide = true
        #expect(grid.spaceLanguageSlideOffset(from: start, to: CGPoint(x: start.x + travel, y: start.y), spaceBarWidth: width, trackpadWasActive: false) == 1)
        #expect(grid.spaceLanguageSlideOffset(from: start, to: CGPoint(x: start.x - travel, y: start.y), spaceBarWidth: width, trackpadWasActive: false) == -1)
        // With one, it types a space.
        grid.allowsSpaceLanguageSlide = false
        #expect(grid.spaceLanguageSlideOffset(from: start, to: CGPoint(x: start.x + travel, y: start.y), spaceBarWidth: width, trackpadWasActive: false) == nil)
        Self.leave(controller)
    }

    @Test func aChangeOfLanguageWhileSearchingKeepsTheSearchAndSearchesInTheNewLanguage() throws {
        let (controller, root) = try Self.searchingKeyboard()
        Self.type("cat", into: controller)
        // The search was last asked for in another language, as before a switch.
        KeyboardEmojiSearchIndex.shared.load(language: "de") {}

        controller.applyTypingLanguage()

        #expect(controller.emojiPanel == .searching)
        #expect(controller.emojiSearchText == "cat")
        #expect(root.emojiSearchFieldView.text == "cat")
        #expect(root.keyGridView.isEmojiSearch)
        #expect(root.keyGridView.keyViews.contains { $0.model.kind == .emoji })
        #expect(KeyboardEmojiSearchIndex.shared.language == KeyboardTypingLanguage.current.identifier)
        Self.leave(controller)
    }

    /// A keyboard on screen with the emoji search open, as the field on the emoji page opens it.
    private static func searchingKeyboard() throws -> (KeyboardViewController, KeyboardRootView) {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let root = try #require(controller.rootContainerView)
        controller.openEmojiPage()
        try #require(controller.emojiPanel == .browsing)
        root.emojiSearchFieldView.onBegin?()
        try #require(controller.emojiPanel == .searching)
        return (controller, root)
    }

    private static func type(_ text: String, into controller: KeyboardViewController) {
        for character in text {
            controller.handleKeyActivation(activation(character == " " ? .space : .character(String(character))))
        }
    }

    private static func leave(_ controller: KeyboardViewController) {
        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)
    }

    private static func activation(_ kind: KeyboardKeyKind) -> KeyboardKeyActivation {
        KeyboardKeyActivation(
            kind: kind,
            location: .zero,
            keyFrame: .null,
            timestamp: 0,
            isRepeat: false,
            isHeldKeyChoice: false
        )
    }
}
