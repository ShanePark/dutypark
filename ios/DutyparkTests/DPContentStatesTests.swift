import SwiftUI
import Testing
import UIKit
@testable import Dutypark

@MainActor
struct DPContentStatesTests {
    @Test
    func errorStateRendersEveryCallSiteShape() {
        let shapes: [(name: String, view: AnyView)] = [
            ("title only", AnyView(DPErrorState(title: "Failed"))),
            ("title and message", AnyView(DPErrorState(title: "Failed", message: "Try again later"))),
            (
                "with retry",
                AnyView(
                    DPErrorState(
                        title: "Failed",
                        message: "Try again later",
                        retryTitle: "Retry",
                        retryAction: {}
                    )
                )
            )
        ]

        for shape in shapes {
            let size = fittingSize(of: shape.view)
            #expect(size.width > 0, "\(shape.name) width was \(size.width)")
            #expect(size.height > 0, "\(shape.name) height was \(size.height)")
        }
    }

    /// Callers pass copy their localization helpers already resolved. Taking it as a
    /// `String` keeps SwiftUI from looking it up again as a key or reading it as Markdown.
    @Test
    func statesKeepAlreadyLocalizedCopyVerbatim() {
        let copy = "**Couldn't** load [the list]"
        let error = DPErrorState(title: copy, message: copy, retryTitle: copy, retryAction: {})
        let loading = DPLoadingState(label: copy)

        #expect(error.title == copy)
        #expect(error.message == copy)
        #expect(error.retryTitle == copy)
        #expect(loading.label == copy)
    }

    private func fittingSize<V: View>(of view: V) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(
            in: CGSize(width: 320, height: 1_000)
        )
    }
}
