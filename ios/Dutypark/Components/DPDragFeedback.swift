import SwiftUI

/// Haptics for screens that lift a card under the finger. The dragged ID is `nil` while
/// nothing is held, so a tap stays silent and a lift fires once, not on every update.
///
/// Impacts avoid `impact(weight:)` for the reason given on `DPButtonFeedback`.
nonisolated enum DPDragFeedback {
    /// Deliberately heavier than the button press tick.
    static let lift: SensoryFeedback = .impact(flexibility: .solid, intensity: 0.8)

    static let drop: SensoryFeedback = .impact(flexibility: .soft, intensity: 0.5)

    /// Matches the system list reorder.
    static let retarget: SensoryFeedback = .selection

    static func firesOnLift<ID>(previous: ID?, next: ID?) -> Bool {
        previous == nil && next != nil
    }

    /// Also fires for a cancelled drag, which puts the card back down too.
    static func firesOnDrop<ID>(previous: ID?, next: ID?) -> Bool {
        previous != nil && next == nil
    }

    /// Silent when the first slot is gained or the last one lost: lift and drop cover those.
    static func firesOnRetarget<Target: Equatable>(previous: Target?, next: Target?) -> Bool {
        guard let previous, let next else { return false }
        return previous != next
    }
}

extension View {
    func dpDragFeedback<ID: Equatable>(dragID: ID?) -> some View {
        sensoryFeedback(DPDragFeedback.lift, trigger: dragID) { previous, next in
            DPDragFeedback.firesOnLift(previous: previous, next: next)
        }
        .sensoryFeedback(DPDragFeedback.drop, trigger: dragID) { previous, next in
            DPDragFeedback.firesOnDrop(previous: previous, next: next)
        }
    }

    /// Ticks once each time the slot the card would drop into changes.
    func dpDragRetargetFeedback<Target: Equatable>(target: Target?) -> some View {
        sensoryFeedback(DPDragFeedback.retarget, trigger: target) { previous, next in
            DPDragFeedback.firesOnRetarget(previous: previous, next: next)
        }
    }
}
