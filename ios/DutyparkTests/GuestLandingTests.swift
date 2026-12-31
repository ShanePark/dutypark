import SwiftUI
import Testing
@testable import Dutypark

@MainActor
struct GuestLandingTests {
    @Test func opensOnCalendarFlankedByHomeAndTeam() {
        let tour = GuestTour(position: 0)
        #expect(GuestFeature.allCases.map(\.rawValue) == ["calendar", "team", "social", "todo", "dday", "home"])
        #expect(tour.isIntro)
        #expect(tour.active == .calendar)
        #expect(tour.slot(.home) == -1)
        #expect(tour.slot(.team) == 1)
        #expect(tour.closeUp == 0)
        #expect(abs(GuestTour(position: 0.5).closeUp - 0.5) < 0.001)
    }

    @Test func eachFeatureHasTwoNeighborsAndAStableScrollTarget() {
        for feature in GuestFeature.allCases {
            let target = CGFloat(feature.stop)
            for position in [target - 0.01, target, target + 0.01] {
                let tour = GuestTour(position: position)
                #expect(!tour.isIntro)
                #expect(tour.active == feature)
                #expect(tour.closeUp == 1)
                #expect(tour.slot(feature) == 0)
                let slots = GuestFeature.allCases.map { tour.slot($0) }.filter { abs($0) <= 1 }
                #expect(slots.sorted() == [-1, 0, 1])
            }
        }
        #expect(GuestTour(position: -0.1).isIntro)
        #expect(GuestTour(position: 6.4).active == .home)
    }

    @Test func smallScreensAndAccessibilityUseStaticArticles() {
        let mini = CGSize(width: 375, height: 812)
        #expect(!GuestTour.linear(size: mini, reduceMotion: false, voiceOver: false, type: .large))
        #expect(GuestTour.linear(size: mini, reduceMotion: true, voiceOver: false, type: .large))
        #expect(GuestTour.linear(size: mini, reduceMotion: false, voiceOver: true, type: .large))
        #expect(GuestTour.linear(size: mini, reduceMotion: false, voiceOver: false, type: .accessibility2))
        for size in [CGSize(width: 812, height: 375), CGSize(width: 320, height: 650)] {
            #expect(GuestTour.linear(size: size, reduceMotion: false, voiceOver: false, type: .large))
        }
    }

    @Test func navigationFeedbackOnlyFiresForANewDestination() {
        #expect(GuestTour.feedback(from: 0, to: GuestFeature.calendar.stop) == .selection)
        #expect(GuestTour.feedback(from: 2, to: 2) == nil)
        #expect(GuestTour.feedback(from: 4, to: 0) == .routine)
    }

    @Test func everyFeatureHasLocalizedCopy() {
        for language in ["ko", "en"] {
            for feature in GuestFeature.allCases {
                for field in ["label", "title", "description"] {
                    let key = "guest.feature.\(feature.rawValue).\(field)"
                    let value = GuestLocalization.text(key, locale: Locale(identifier: language))
                    #expect(!value.isEmpty && value != key)
                }
            }
        }
    }
}
