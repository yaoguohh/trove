import SwiftUI
import Testing
@testable import Trove

struct ThemeTests {
    @Test func newPinboardsCycleTheIdentityHuesWithoutTheRetiredOnes() {
        #expect(!PinboardColor.palette.contains("orange"))
        #expect(!PinboardColor.palette.contains("pink"))
        // The names handed out and the hues a source app can get by hash are one set.
        #expect(PinboardColor.palette.map(PinboardColor.color(named:)) == Theme.Hue.all)
        #expect(PinboardColor.nextColorName(forExistingCount: PinboardColor.palette.count) == PinboardColor.palette[0])
    }

    @Test func retiredPinboardColorsStillShow() {
        // "orange" was the accent itself; stored pinboards keep their name and show yellow.
        #expect(PinboardColor.color(named: "orange") == Theme.Hue.yellow)
        #expect(PinboardColor.color(named: "pink") == Theme.Hue.pink)
    }

    @Test func cardTypeComesFromTheTypeScale() {
        let scale = [Theme.FontSize.subheadline, Theme.FontSize.callout, Theme.FontSize.body, Theme.FontSize.title3, Theme.FontSize.title2]
        for size in CardMetrics.Size.allCases {
            let metrics = CardMetrics(size: size)
            for value in [metrics.nameSize, metrics.detailSize, metrics.titleSize, metrics.bodySize, metrics.captionSize] {
                #expect(scale.contains(value))
            }
        }
    }
}
