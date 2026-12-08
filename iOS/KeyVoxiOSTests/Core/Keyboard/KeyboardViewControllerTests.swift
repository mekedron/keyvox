import UIKit
import Testing
@testable import KeyVox_iOS

@MainActor
struct KeyboardViewControllerTests {
    @Test func disappearanceLeavesTheConstrainedViewsMountedAndStopsIPC() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let root = try #require(controller.rootContainerView)
        let overlay = try #require(controller.popupOverlayView)

        #expect(controller.debugIPCObserverRegistrationActive)

        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)

        #expect(root.superview === controller.view)
        #expect(overlay.superview === controller.view)
        #expect(root.isHidden)
        #expect(overlay.isHidden)
        #expect(controller.debugIPCObserverRegistrationActive == false)
        #expect(controller.debugHasHostLifecycleObservers)
    }

    @Test func reappearingShowsAndRebindsTheSameViews() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let root = try #require(controller.rootContainerView)

        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)
        controller.viewWillAppear(false)

        #expect(controller.rootContainerView === root)
        #expect(root.isHidden == false)
        #expect(controller.debugIPCObserverRegistrationActive)
    }

    @Test func fullAccessInstructionsCloseAcrossPresentations() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        controller.setFullAccessInstructionsPresented(true)
        let instructions = try #require(controller.fullAccessView)

        #expect(instructions.isHidden == false)

        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)
        controller.viewWillAppear(false)

        #expect(instructions.superview === controller.view)
        #expect(instructions.isHidden)
        #expect(controller.rootContainerView?.isHidden == false)
    }

    @Test func hostBackgroundingKeepsThePresentationBound() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let root = try #require(controller.rootContainerView)

        NotificationCenter.default.post(name: NSNotification.Name.NSExtensionHostWillResignActive, object: nil)
        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)
        NotificationCenter.default.post(name: NSNotification.Name.NSExtensionHostDidBecomeActive, object: nil)

        #expect(controller.rootContainerView === root)
        #expect(root.isHidden == false)
        #expect(controller.debugIPCObserverRegistrationActive)
        #expect(controller.debugHasHostLifecycleObservers)
    }

    @Test func dictationIsPreparedOnceTheKeysAreIdleAfterAppearing() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)

        let firstPreparation = try #require(controller.dictationPreparation)
        #expect(controller.isDictationPrepared == false)

        // A key pressed puts it off again.
        controller.deferDictationPreparation()
        let deferredPreparation = try #require(controller.dictationPreparation)
        #expect(deferredPreparation !== firstPreparation)
        #expect(firstPreparation.isCancelled)

        // The keys stay idle until it runs.
        deferredPreparation.perform()
        #expect(controller.isDictationPrepared)
        #expect(controller.dictationPreparation == nil)

        // Prepared once per presentation; a key pressed after that waits for nothing.
        controller.deferDictationPreparation()
        #expect(controller.dictationPreparation == nil)
    }

    @Test func pressingTheMicrophonePreparesDictationRightAway() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let preparation = try #require(controller.dictationPreparation)

        controller.prepareDictationNow()

        #expect(controller.isDictationPrepared)
        #expect(controller.dictationPreparation == nil)
        #expect(preparation.isCancelled)
    }

    @Test func dismissingTheKeyboardCancelsDictationPreparation() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        controller.prepareDictationNow()

        controller.viewWillDisappear(false)
        controller.viewDidDisappear(false)

        #expect(controller.dictationPreparation == nil)
        #expect(controller.isDictationPrepared == false)

        // The next presentation prepares again.
        controller.viewWillAppear(false)
        #expect(controller.dictationPreparation != nil)
    }

    @Test func changesMadeTogetherUpdateTheKeyboardOnceAtTheEnd() throws {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let root = try #require(controller.rootContainerView)
        let wasLocked = root.capsLockButton.isLocked

        controller.updatingUIOnce {
            controller.isCapsLockEnabled = !wasLocked
            #expect(root.capsLockButton.isLocked == wasLocked)
            controller.updatingUIOnce {
                controller.updateUI()
            }
            // An inner batch leaves the update to the outermost one.
            #expect(root.capsLockButton.isLocked == wasLocked)
        }

        #expect(root.capsLockButton.isLocked == !wasLocked)
        #expect(controller.needsDeferredUIUpdate == false)
        controller.isCapsLockEnabled = wasLocked
        #expect(root.capsLockButton.isLocked == wasLocked)
    }

    @Test func deallocationLeavesRemovalToTheHostViewOwner() throws {
        weak var releasedController: KeyboardViewController?
        let (hostView, root) = try autoreleasepool {
            let controller = KeyboardViewController(nibName: nil, bundle: nil)
            controller.loadViewIfNeeded()
            controller.viewWillAppear(false)
            releasedController = controller
            let hostView = try #require(controller.view)
            let root = try #require(controller.rootContainerView)
            // Model UIKit retaining the old input view after disconnecting the controller.
            controller.view = UIView()
            return (hostView, root)
        }

        #expect(releasedController == nil)
        #expect(root.superview === hostView)
    }
}
