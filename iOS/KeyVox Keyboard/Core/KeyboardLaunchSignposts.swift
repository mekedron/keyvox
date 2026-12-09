import os
import QuartzCore
import UIKit

/// Signposts on the keyboard's way to the screen, in the `KeyboardLaunch` category of the
/// `com.mekedron.keyvox.keyboard` subsystem, for Instruments' os_signpost track (or
/// `xctrace record --template Logging`). Intervals: `ControllerInit`, `viewDidLoad`,
/// `viewWillAppear` with `PresentationViews` (building the keyboard's views) and
/// `InstalledModels` inside it, `TypingMemoryLoad`, and `PrepareField` (reading the field once its
/// state arrives). Events: `FirstLayout`, the first layout pass after the keyboard appears, and
/// `FirstFrame`, the display refresh after it, by which that layout is on screen. Emitting them
/// costs next to nothing while nothing records them. The frame marker runs at every appearance, for
/// one frame, and hands the first frame to `KeyboardPerformanceLog`, which times the launch and the
/// appearance by it.
enum KeyboardLaunchSignposts {
    static let signposter = OSSignposter(subsystem: "com.mekedron.keyvox.keyboard", category: "KeyboardLaunch")

    /// Runs `work` inside an interval named `name`.
    static func interval<T>(_ name: StaticString, _ work: () throws -> T) rethrows -> T {
        try signposter.withIntervalSignpost(name, around: work)
    }

    /// Begins an interval named `name`, for `end` to end, where a closure cannot hold the work.
    static func begin(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name)
    }

    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }

    /// Marks a moment named `name`.
    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }

    /// The controller that appeared and has yet to lay out.
    private static weak var controllerAwaitingLayout: UIViewController?

    /// `controller` is appearing: its next layout pass is the first, and the frame after it the
    /// first on screen.
    static func awaitFirstLayout(of controller: UIViewController) {
        controllerAwaitingLayout = controller
    }

    /// `controller` laid out its view; marks `FirstLayout` and, at the next display refresh,
    /// `FirstFrame` when it is the first layout since it appeared.
    static func noteLayout(of controller: UIViewController) {
        guard controllerAwaitingLayout === controller else { return }
        controllerAwaitingLayout = nil
        event("FirstLayout")
        KeyboardPerformanceLog.shared.noteLaunchStep(.launchToFirstLayout)
        let marker = FirstFrameMarker()
        let link = CADisplayLink(target: marker, selector: #selector(FirstFrameMarker.fire(_:)))
        link.add(to: .main, forMode: .common)
    }

    private final class FirstFrameMarker: NSObject {
        @objc func fire(_ link: CADisplayLink) {
            link.invalidate()
            KeyboardLaunchSignposts.event("FirstFrame")
            KeyboardPerformanceLog.shared.keyboardShowedFirstFrame()
        }
    }
}
