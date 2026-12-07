import Testing
@testable import KeyVox_iOS

struct DictationShortcutSetupPageTests {
    private static let hingeHasActionButton = AppActionButtonPresence.hasActionButton(isPad: false, hasHinge: true)

    @Test func aDeviceWithAnActionButtonShowsEveryActionButtonPageButNotBackTap() {
        let pages = DictationShortcutSetupPage.available(hasActionButton: true)
        #expect(pages == DictationShortcutSetupPage.allCases.filter { $0 != .backTap })
        #expect(DictationShortcutSetupPage.finalPage(hasActionButton: true) == .actionButtonDemoHandoff)
    }

    @Test func anIPhoneWithoutAnActionButtonEndsOnBackTap() {
        let pages = DictationShortcutSetupPage.available(hasActionButton: false, hasBackTap: true)
        #expect(pages == [.shortcutIntro, .addShortcut, .backTap])
    }

    @Test func aDeviceWithoutBackTapSkipsTheActionButtonPagesAndEndsOnAddShortcut() {
        let pages = DictationShortcutSetupPage.available(hasActionButton: Self.hingeHasActionButton, hasBackTap: false)

        #expect(pages == [.shortcutIntro, .addShortcut])
    }

    @Test func aGuideOnAnActionButtonPageLandsOnTheLastPageWhenThePageIsHidden() {
        let lastPage = DictationShortcutSetupPage.finalPage(hasActionButton: Self.hingeHasActionButton)
        for page in DictationShortcutSetupPage.allCases where page.isActionButtonPage {
            #expect(page.shownPage(hasActionButton: Self.hingeHasActionButton) == lastPage)
            #expect(page.shownPage(hasActionButton: true) == page)
        }
    }

    @Test func actionButtonModelsAreRecognized() {
        #expect(AppActionButtonPresence.modelHasActionButton("iPhone13,3") == false) // iPhone 12 Pro
        #expect(AppActionButtonPresence.modelHasActionButton("iPhone15,2") == false) // iPhone 14 Pro
        #expect(AppActionButtonPresence.modelHasActionButton("iPhone15,4") == false) // iPhone 15
        #expect(AppActionButtonPresence.modelHasActionButton("iPhone16,1")) // iPhone 15 Pro
        #expect(AppActionButtonPresence.modelHasActionButton("iPhone17,3")) // iPhone 16
        #expect(AppActionButtonPresence.modelHasActionButton("iPhone18,1")) // iPhone 17 Pro
        #expect(AppActionButtonPresence.modelHasActionButton("iPad16,3") == false)
    }
}
