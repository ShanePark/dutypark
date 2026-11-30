import SwiftUI

enum DPNavigationTitleChrome {
    /// The widest title UIKit still centres between a back button and a two-button
    /// trailing group on a 375pt-wide iPhone. Past this it leading-aligns the title.
    static let maximumWidth: CGFloat = 116
    static let minimumScaleFactor: CGFloat = 0.7
}

/// The inline title drawn as the bar's principal item.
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
    /// An inline navigation title that stays centred beside trailing bar buttons.
    ///
    /// UIKit centres an inline title only while it clears the bar items; otherwise it
    /// leading-aligns it, so a screen's title moved with the language: the short Korean
    /// title sat centred while "Manage friends" slid next to the back button. Capping it to
    /// the centred width and shrinking it to fit, rather than truncating, keeps every
    /// language centred. `navigationTitle` still names the screen for the back menu.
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
