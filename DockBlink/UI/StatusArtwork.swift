import AppKit

/// A one-colour version of the peeking cat for the menu bar. The eye openings
/// use negative space, so they also work with macOS's dark template tint.
enum StatusArtwork {
    static let active: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            let cat = NSBezierPath()
            cat.move(to: NSPoint(x: 1, y: 12))
            cat.curve(to: NSPoint(x: 2.45, y: 2.1),
                      controlPoint1: NSPoint(x: 1, y: 8.9), controlPoint2: NSPoint(x: 1.3, y: 4.2))
            cat.curve(to: NSPoint(x: 4, y: 1.7),
                      controlPoint1: NSPoint(x: 2.8, y: 1.4), controlPoint2: NSPoint(x: 3.3, y: 1.25))
            cat.line(to: NSPoint(x: 7.4, y: 4.2))
            cat.curve(to: NSPoint(x: 12.6, y: 4.2),
                      controlPoint1: NSPoint(x: 9, y: 3.7), controlPoint2: NSPoint(x: 11, y: 3.7))
            cat.line(to: NSPoint(x: 16, y: 1.7))
            cat.curve(to: NSPoint(x: 17.55, y: 2.1),
                      controlPoint1: NSPoint(x: 16.7, y: 1.25), controlPoint2: NSPoint(x: 17.2, y: 1.4))
            cat.curve(to: NSPoint(x: 19, y: 12),
                      controlPoint1: NSPoint(x: 18.7, y: 4.2), controlPoint2: NSPoint(x: 19, y: 8.9))
            cat.curve(to: NSPoint(x: 17.5, y: 13),
                      controlPoint1: NSPoint(x: 19, y: 12.85), controlPoint2: NSPoint(x: 18.5, y: 13))
            cat.line(to: NSPoint(x: 2.5, y: 13))
            cat.curve(to: NSPoint(x: 1, y: 12),
                      controlPoint1: NSPoint(x: 1.5, y: 13), controlPoint2: NSPoint(x: 1, y: 12.85))
            cat.close()
            cat.windingRule = .evenOdd
            for x: CGFloat in [6, 14] {
                cat.appendOval(in: NSRect(x: x - 2.5, y: 6.65, width: 5, height: 5))
            }
            cat.fill()
            for (x, offset): (CGFloat, CGFloat) in [(6, 0.55), (14, -0.55)] {
                NSBezierPath(ovalIn: NSRect(x: x + offset - 1.05, y: 7.1, width: 2.1, height: 3.5)).fill()
            }
            for x: CGFloat in [2, 14] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 14, width: 4, height: 2.75),
                             xRadius: 1.375, yRadius: 1.375).fill()
            }
            NSBezierPath(roundedRect: NSRect(x: 7, y: 14.5, width: 6, height: 1.5),
                         xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "DockBlink"
        return image
    }()
}
