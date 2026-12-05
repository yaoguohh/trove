import SwiftUI
import Testing
@testable import Trove

struct ThemeTests {
    @Test func newPinboardsCycleTheIdentityHuesWithoutTheRetiredOnes() {
        #expect(!PinboardColor.palette.contains("orange"))
        #expect(!PinboardColor.palette.contains("pink"))
        // The names handed out and the hues a source app can get by hash are one set.
        #expect(PinboardColor.palette.map(PinboardColor.color(named:)) == Theme.Hue.all)
    }

    // A new pinboard takes the first color no pinboard shows yet; a retired orange shows as yellow, so
    // it takes yellow's place. With all six taken, the palette goes round by count.
    @Test func aNewPinboardTakesTheFirstFreeColor() {
        #expect(PinboardColor.nextColorName(after: []) == "red")
        #expect(PinboardColor.nextColorName(after: ["yellow"]) == "red")
        #expect(PinboardColor.nextColorName(after: ["red", "orange"]) == "green")
        #expect(PinboardColor.nextColorName(after: ["blue", "red", "pink"]) == "yellow")
        #expect(PinboardColor.nextColorName(after: PinboardColor.palette) == PinboardColor.palette[0])
        #expect(PinboardColor.nextColorName(after: PinboardColor.palette + ["red"]) == PinboardColor.palette[1])
    }

    @Test func retiredPinboardColorsStillShow() {
        // "orange" was the accent itself; stored pinboards keep their name and show yellow.
        #expect(PinboardColor.color(named: "orange") == Theme.Hue.yellow)
        #expect(PinboardColor.shown("orange") == "yellow")
        #expect(PinboardColor.color(named: "pink") == Theme.Hue.pink)
    }

    // Reduced motion drops what moves or scales and keeps what fades (ADR 0029). `ease` has no reduced
    // form at all: it returns an `Animation`, not an optional one.
    @Test func reducedMotionDropsMovementOnly() {
        let move = Theme.Motion.Duration.move
        #expect(Theme.Motion.out(move, reduce: true) == nil)
        #expect(Theme.Motion.out(move, reduce: false) != nil)
        #expect(Theme.Motion.press(reduce: true) == nil)
        #expect(Theme.Motion.press(reduce: false) != nil)
        #expect(Theme.Motion.outSeconds(move, reduce: true) == 0)
        #expect(Theme.Motion.outSeconds(move, reduce: false) == move)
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
