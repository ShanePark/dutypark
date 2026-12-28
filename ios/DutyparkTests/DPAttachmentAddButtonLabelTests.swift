import SwiftUI
import Testing
import UIKit
@testable import Dutypark

@MainActor
struct DPAttachmentAddButtonLabelTests {
    @Test(arguments: [CGFloat(180), 219, 279, 343])
    func compactLabelFitsTheLimitAndKeepsATouchTarget(width: CGFloat) {
        for (title, limit) in [("Choose file", "Up to 10 MB"), ("파일 선택", "최대 10 MB")] {
            let label = DPAttachmentAddButtonLabel(title: title, sizeLimit: limit)
            let size = UIHostingController(rootView: label.dynamicTypeSize(.large))
                .sizeThatFits(in: CGSize(width: width, height: 1_000))
            #expect(size.height == DPSize.minimumTouchTarget)
            #expect(size.width <= width)
        }
    }

    /// 219pt is the schedule editor's content column on an iPhone 13 mini in English,
    /// where the old label wrapped "Add attachment" onto two centred lines.
    @Test(arguments: [CGFloat(219), 279, 343])
    func theLabelStaysOneRowInEveryEditorColumn(width: CGFloat) {
        for title in ["Add attachment", "첨부파일 추가"] {
            let size = UIHostingController(rootView: DPAttachmentAddButtonLabel(title: title))
                .sizeThatFits(in: CGSize(width: width, height: 1_000))
            #expect(size.height == DPAttachmentAddButtonLabel.minimumHeight, "\(title) at \(width) was \(size.height)")
            #expect(size.width <= width)
        }
    }
}
