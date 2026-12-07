import UIKit

/// How much taller the keyboard grows for its draft: by a draft area over the keys, whose action
/// row takes the toolbar's place, or, expanded, to nearly the whole screen.
enum KeyboardDraftGeometry {
    /// The draft area's height on an upright iPhone.
    static let draftAreaHeight: CGFloat = 140
    /// On an iPhone on its side, where the screen is short.
    static let landscapeDraftAreaHeight: CGFloat = 80
    /// On iPad, upright and on its side.
    static let padDraftAreaHeight: CGFloat = 180
    static let padLandscapeDraftAreaHeight: CGFloat = 140

    /// The room an expanded draft leaves above the keyboard: the status bar's on an upright
    /// iPhone, a strip of the app on its side.
    static let expandedTopRoom: CGFloat = 64
    static let landscapeExpandedTopRoom: CGFloat = 24
    /// The share of an iPad's screen an expanded draft takes at most, so the app stays in view.
    static let padExpandedScreenShare: CGFloat = 0.7

    /// How much the draft adds to the keyboard's height `keyboardHeight`, which already has the
    /// toolbar's row the action row takes; on a screen `screenHeight` tall when expanded. Under
    /// Display Zoom the draft area shrinks with the keys.
    static func addedHeight(
        keyboardHeight: CGFloat,
        isExpanded: Bool,
        isLandscape: Bool,
        display: KeyboardDisplay,
        zoom: KeyboardDisplayZoom,
        screenHeight: CGFloat
    ) -> CGFloat {
        let collapsed = draftArea(isLandscape: isLandscape, display: display) * zoom.sizeScale
        guard isExpanded, screenHeight > 0 else { return collapsed }
        let expandedHeight: CGFloat
        if display == .pad {
            expandedHeight = screenHeight * padExpandedScreenShare
        } else {
            expandedHeight = screenHeight - (isLandscape ? landscapeExpandedTopRoom : expandedTopRoom)
        }
        return max(collapsed, expandedHeight - keyboardHeight)
    }

    static func draftArea(isLandscape: Bool, display: KeyboardDisplay) -> CGFloat {
        switch (display == .pad, isLandscape) {
        case (true, false):
            padDraftAreaHeight
        case (true, true):
            padLandscapeDraftAreaHeight
        case (false, true):
            landscapeDraftAreaHeight
        case (false, false):
            draftAreaHeight
        }
    }
}
