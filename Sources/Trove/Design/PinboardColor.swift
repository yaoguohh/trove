import SwiftUI

/// Pinboard colors by stored NAME ("red", "blue", …), so the hues can change without migrating data.
/// The hues themselves are `Theme.Hue`.
enum PinboardColor {
    /// What a pinboard can be given, and the order new ones get them in. "orange" and "pink" are retired:
    /// no pinboard is given them any more.
    static let palette = ["red", "yellow", "green", "teal", "blue", "purple"]

    /// The color a stored name shows as. "orange" was the accent itself, so an orange pinboard read as
    /// selected; it shows yellow now (its stored name stays).
    static func shown(_ name: String) -> String {
        name == "orange" ? "yellow" : name
    }

    static func color(named name: String) -> Color {
        switch shown(name) {
        case "red": Theme.Hue.red
        case "yellow": Theme.Hue.yellow
        case "green": Theme.Hue.green
        case "teal": Theme.Hue.teal
        case "purple": Theme.Hue.purple
        case "pink": Theme.Hue.pink
        default: Theme.Hue.blue
        }
    }

    /// A palette color's name, for the pinboard menu's Color list.
    static func title(named name: String) -> String {
        switch shown(name) {
        case "red": String(localized: "Red", bundle: .module)
        case "yellow": String(localized: "Yellow", bundle: .module)
        case "green": String(localized: "Green", bundle: .module)
        case "teal": String(localized: "Teal", bundle: .module)
        case "purple": String(localized: "Purple", bundle: .module)
        default: String(localized: "Blue", bundle: .module)
        }
    }

    /// A new pinboard's color: the first in the palette that no pinboard shows yet, so the first six
    /// never repeat one; once all are taken, round the palette by count.
    static func nextColorName(after existing: [String]) -> String {
        let taken = Set(existing.map(shown))
        return palette.first { !taken.contains($0) } ?? palette[existing.count % palette.count]
    }
}
