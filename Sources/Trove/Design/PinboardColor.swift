import SwiftUI

/// Pinboard colors by stored NAME ("red", "blue", …), so the hues can change without migrating data.
/// The hues themselves are `Theme.Hue`.
enum PinboardColor {
    /// What a new pinboard is given, in turn. "orange" and "pink" are retired: no new pinboard gets them.
    static let palette = ["red", "yellow", "green", "teal", "blue", "purple"]

    static func color(named name: String) -> Color {
        switch name {
        case "red": Theme.Hue.red
        // "orange" was the accent itself, so an orange pinboard read as selected; it shows yellow now.
        case "yellow", "orange": Theme.Hue.yellow
        case "green": Theme.Hue.green
        case "teal": Theme.Hue.teal
        case "purple": Theme.Hue.purple
        case "pink": Theme.Hue.pink
        default: Theme.Hue.blue
        }
    }

    static func nextColorName(forExistingCount count: Int) -> String {
        palette[count % palette.count]
    }
}
