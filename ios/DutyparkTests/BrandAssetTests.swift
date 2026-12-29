import UIKit
import Testing
@testable import Dutypark

struct BrandAssetTests {
    @Test func visualParityAssetsAreAvailable() {
        let names = [
            "DefaultProfile",
            "DutyparkLogo",
            "KakaoLogo",
            "NaverLogo"
        ]

        for name in names {
            #expect(UIImage(named: name) != nil, "Missing asset: \(name)")
        }
    }

    @Test(arguments: ["ko", "en"], ["calendar", "team", "social", "todo", "dday", "home"])
    func landingScreensMatchTheWebHandset(language: String, screen: String) throws {
        for suffix in ["", "-dark"] {
            let name = screen + suffix
            let url = try #require(Bundle.main.url(
                forResource: name, withExtension: "webp", subdirectory: "art/\(language)"
            ))
            let image = try #require(UIImage(contentsOfFile: url.path))
            #expect(image.size == CGSize(width: 880, height: 1912))
        }
    }

    @Test func launchScreenUsesCurrentEvolvedSplashAsset() {
        #expect(UIImage(named: LaunchSplashPresentation.assetName) != nil)
        #expect(
            Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") as? String
                == "LaunchScreen"
        )
        #expect(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") == nil)
    }
}
