import SwiftUI

enum DPNavigationTitleChrome {
    /// The widest title UIKit still centres between a back button and a two-button
    /// trailing group on a 375pt-wide iPhone. Past this it leading-aligns the title.
    static let maximumWidth: CGFloat = 116
    static let minimumScaleFactor: CGFloat = 0.7
}

struct DPNavigationTitle: View {
    let title: String

    var body: some View {
        Text(verbatim: title)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(DPNavigationTitleChrome.minimumScaleFactor)
            .frame(maxWidth: DPNavigationTitleChrome.maximumWidth)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// An inline title that stays centred beside trailing bar buttons in every language. UIKit
    /// leading-aligns a title that does not clear the bar items, so this one is capped to the
    /// centred width and shrunk to fit. `navigationTitle` still names the screen for the back menu.
    func dpCenteredNavigationTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    DPNavigationTitle(title: title)
                }
            }
    }
}
