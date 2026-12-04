import AppKit

/// The menu-bar icon: Trove's mark (`TroveMark`) cut down to what reads at menu-bar size, the front card
/// as an outline with its clip and two lines of text; the card behind it would show only as a sliver.
/// A template image, so the menu bar inks it for its own appearance. A new version waiting adds a dot at
/// the top right, also template-colored, with a clear ring around it (docs/DESIGN.md "菜单栏图标").
enum MenuBarIcon {
    /// The image's square; the menu bar centers it in the status item.
    static let size: CGFloat = 18
    /// The mark's height, top of the tilted card to its bottom.
    static let inkHeight: CGFloat = 16
    /// The card's outline and the text lines.
    static let lineWidth: CGFloat = 1.35
    /// The update dot, and the clear ring that sets it off the card.
    static let dot = CGRect(x: size - 6.5, y: size - 6.5, width: 6, height: 6)
    static let dotRing: CGFloat = 1.5

    static func image(updateWaiting: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: context)
            if updateWaiting { drawDot(in: context) }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Trove"
        return image
    }

    /// Art space to the image: the tilted card's outline fills `inkHeight`, centered in the square.
    private static var placement: CGAffineTransform {
        let card = TroveMark.front
        var tilt = card.tilt()
        let bounds = CGPath(roundedRect: card.rect, cornerWidth: TroveMark.cardRadius, cornerHeight: TroveMark.cardRadius, transform: &tilt)
            .boundingBoxOfPath
        let scale = inkHeight / bounds.height
        return CGAffineTransform(translationX: size / 2, y: size / 2)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
    }

    private static func draw(in context: CGContext) {
        let card = TroveMark.front
        var place = placement
        var toImage = card.tilt().concatenating(place)
        // The outline's outer edge is the card's: the stroke is drawn half a line inside it.
        let inset = lineWidth / 2 / place.a
        let outline = CGPath(
            roundedRect: card.rect.insetBy(dx: inset, dy: inset),
            cornerWidth: TroveMark.cardRadius - inset, cornerHeight: TroveMark.cardRadius - inset,
            transform: &toImage
        )
        context.setFillColor(.black)
        context.setStrokeColor(.black)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.addPath(outline)
        context.strokePath()
        // The first two lines of text, as strokes along their middles: at this size the art's lines
        // would be thinner than a pixel.
        for line in TroveMark.lines(in: card.rect).prefix(2) {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: line.minX + line.height / 2, y: line.midY), transform: toImage)
            path.addLine(to: CGPoint(x: line.maxX - line.height / 2, y: line.midY), transform: toImage)
            context.addPath(path)
        }
        context.strokePath()
        // The clip, upright as in the app icon.
        context.addPath(CGPath(roundedRect: TroveMark.clip, cornerWidth: TroveMark.clipRadius, cornerHeight: TroveMark.clipRadius, transform: &place))
        context.fillPath()
    }

    private static func drawDot(in context: CGContext) {
        context.setBlendMode(.clear)
        context.fillEllipse(in: dot.insetBy(dx: -dotRing, dy: -dotRing))
        context.setBlendMode(.normal)
        context.setFillColor(.black)
        context.fillEllipse(in: dot)
    }
}
