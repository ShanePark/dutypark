import CoreGraphics
import Foundation

/// The calendar grid sits inside a vertical scroll view and its cells are tappable, so
/// the month swipe claims only a drag that is clearly sideways.
nonisolated enum CalendarMonthSwipe {
    static let releaseDistanceFraction: CGFloat = 1.0 / 3.0

    /// A quick release below this travel is a small adjustment, not a flick.
    static let minimumFlickTravel: CGFloat = 24
    static let outwardFlickVelocity: CGFloat = 650
    static let minimumInwardReleaseVelocity: CGFloat = 80

    static let slideOutDuration: TimeInterval = 0.22
    static let slideInDuration: TimeInterval = 0.22

    /// The resting position of the three-page track: the current month is centered and
    /// its neighbours are one viewport away.
    static func trackOffset(width: CGFloat, drag: CGFloat) -> CGFloat {
        -width + drag
    }

    /// The destination after a committed swipe: `+1` moves the next slot to center.
    static func settledTrackOffset(width: CGFloat, monthOffset: Int) -> CGFloat {
        monthOffset > 0 ? -2 * width : monthOffset < 0 ? 0 : -width
    }

    /// The month offset for a finished pan. A short release commits only as a quick
    /// outward flick, an inward release settles back, and vertical drift no longer
    /// matters.
    static func monthOffset(translation: CGSize, velocity: CGSize, viewportWidth: CGFloat) -> Int {
        guard viewportWidth > 0, translation.width != 0 else { return 0 }
        let isClearlyReturning = translation.width * velocity.width < 0
            && abs(velocity.width) >= minimumInwardReleaseVelocity
        guard !isClearlyReturning else { return 0 }

        let travel = abs(translation.width)
        let reachedReleaseDistance = travel >= viewportWidth * releaseDistanceFraction
        let madeOutwardFlick = travel >= minimumFlickTravel
            && abs(velocity.width) >= outwardFlickVelocity
            && translation.width * velocity.width > 0
        guard reachedReleaseDistance || madeOutwardFlick else { return 0 }

        return translation.width > 0 ? -1 : 1
    }

    /// Ignores vertical drift, so the page does not jump back during a started pan.
    static func followOffset(translation: CGSize, viewportWidth: CGFloat) -> CGFloat {
        guard viewportWidth > 0 else { return 0 }
        return min(max(translation.width, -viewportWidth), viewportWidth)
    }
}

/// Hold the surrounding layout still until the month swipe completes. Adjacent
/// pages can load taller content while the finger reverses or cancels its drag.
nonisolated struct CalendarMonthBodyViewport {
    let height: CGFloat

    init(sourceHeight: CGFloat) {
        height = sourceHeight
    }
}
