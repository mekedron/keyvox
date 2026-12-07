import Foundation

/// Whether the device has an Action Button, for the setup pages and copy that teach it. iPad,
/// devices with a hinge, and iPhones from before the iPhone 15 Pro have none; those iPhones are
/// taught Back Tap instead.
enum AppActionButtonPresence {
    static func hasActionButton(
        isPad: Bool,
        hasHinge: Bool,
        modelHasActionButton: Bool = true
    ) -> Bool {
        isPad == false && hasHinge == false && modelHasActionButton
    }

    /// Whether the iPhone model named `identifier` has an Action Button: the iPhone 15 Pro and
    /// 15 Pro Max (`iPhone16,1` and `iPhone16,2`) and every iPhone from `iPhone17,x` on. A model
    /// that isn't an iPhone has none.
    static func modelHasActionButton(_ identifier: String) -> Bool {
        guard identifier.hasPrefix("iPhone") else { return false }
        let version = identifier.dropFirst("iPhone".count).split(separator: ",")
        guard version.count == 2, let major = Int(version[0]), let minor = Int(version[1]) else {
            // An identifier this code can't read belongs to a newer iPhone, not an older one.
            return true
        }
        if major >= 17 { return true }
        return major == 16 && (minor == 1 || minor == 2)
    }

    /// Whether the device is an iPhone, which can run a shortcut from Back Tap.
    static func hasBackTap(isPad: Bool) -> Bool {
        isPad == false
    }
}

extension AppHingePresence {
    /// Whether this device has an Action Button. It reads the published hinge state, so a view
    /// that observes this object updates when the system reports a hinge after launch.
    var hasActionButton: Bool {
        AppActionButtonPresence.hasActionButton(
            isPad: AppDevice.isPad,
            hasHinge: hasHinge,
            modelHasActionButton: AppDevice.modelHasActionButton
        )
    }
}
