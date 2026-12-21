import Combine
import SwiftUI

/// Named for what an interaction means, not for the control that caused it.
nonisolated enum DPHapticKind: Equatable, Sendable {
    case selection
    case routine
    case success
    case warning
    case error

    var sensoryFeedback: SensoryFeedback {
        switch self {
        case .selection:
            return .selection
        case .routine:
            return .impact(flexibility: .soft, intensity: 0.6)
        case .success:
            return .success
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }
}

/// `id` makes two consecutive events of the same kind differ; otherwise SwiftUI's
/// `sensoryFeedback` would not trigger for the second one.
nonisolated struct DPHapticEvent: Equatable, Identifiable, Sendable {
    let id: UInt64
    let kind: DPHapticKind
}

/// Emit an event only once the action or result it describes has been reached.
@MainActor
final class DPHapticCenter: ObservableObject {
    static let shared = DPHapticCenter()

    @Published private(set) var event: DPHapticEvent?
    private var nextEventID: UInt64 = 0

    @discardableResult
    func emit(_ kind: DPHapticKind) -> DPHapticEvent {
        nextEventID &+= 1
        let event = DPHapticEvent(id: nextEventID, kind: kind)
        self.event = event
        return event
    }
}

@MainActor
struct DPHapticEventHost: ViewModifier {
    @StateObject private var center: DPHapticCenter

    init() {
        _center = StateObject(wrappedValue: DPHapticCenter.shared)
    }

    init(center: DPHapticCenter) {
        _center = StateObject(wrappedValue: center)
    }

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: center.event) { _, newEvent in
                newEvent?.kind.sensoryFeedback
            }
    }
}

extension View {
    @MainActor
    func dpHapticEventHost() -> some View {
        modifier(DPHapticEventHost())
    }

    @MainActor
    func dpHapticEventHost(_ center: DPHapticCenter) -> some View {
        modifier(DPHapticEventHost(center: center))
    }
}
