import SwiftUI

/// A menu row tints a plain `Image(systemName:)` with the app's blue even when the row is
/// destructive red, so the glyph is built pre-tinted.
struct DPReportBeaconIcon: View {
    static let systemImage = "light.beacon.max"

    var body: some View {
        if let beacon = UIImage(systemName: Self.systemImage)?
            .withTintColor(UIColor(DPColor.danger), renderingMode: .alwaysOriginal) {
            Image(uiImage: beacon)
        } else {
            Image(systemName: Self.systemImage)
        }
    }
}
