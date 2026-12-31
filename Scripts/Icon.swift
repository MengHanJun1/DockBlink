import AppKit

// Usage: xcrun swift Scripts/Icon.swift build/AppIcon.iconset
// Render the selected original into the native 824/1024 macOS icon footprint.
// No generated images are requested or downloaded during a build.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Resources/Artwork/PeekingCat.png")
guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
      let original = CGImageSourceCreateImageAtIndex(imageSource, 0, nil),
      original.width == 1254, original.height == 1254 else {
    fatalError("Expected the 1254 px Peeking Cat concept in Resources/Artwork.")
}

func canvas(_ n: Int) -> CGContext {
    let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    return c
}

// Inset the clipping path just inside the coloured edge of the original tile.
// Native transparent margins let the shadow blend with any Finder background.
func tilePath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 512, y: 100))
    for corner in 0..<4 {
        func pt(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            switch corner {
            case 0: return CGPoint(x: 924 - u, y: 100 + v)
            case 1: return CGPoint(x: 924 - v, y: 924 - u)
            case 2: return CGPoint(x: 100 + u, y: 924 - v)
            default: return CGPoint(x: 100 + v, y: 100 + u)
            }
        }
        p.addLine(to: pt(248, 0))
        p.addCurve(to: pt(58, 58), control1: pt(156, 0), control2: pt(106, 10))
        p.addCurve(to: pt(0, 248), control1: pt(10, 106), control2: pt(0, 156))
    }
    p.closeSubpath()
    return p
}

let tile = tilePath()
let full = canvas(1024)
full.saveGState()
full.setShadow(offset: CGSize(width: 0, height: -10), blur: 20,
               color: CGColor(gray: 0, alpha: 0.28))
full.addPath(tile)
full.setFillColor(CGColor(gray: 0, alpha: 1))
full.fillPath()
full.restoreGState()
full.addPath(tile)
full.clip()

// Centre the face and preserve the source aspect ratio. Values are the visual
// centre and usable diameter in source pixels, measured from the bottom left.
let ratio: CGFloat = 824 / 1040
full.draw(original, in: CGRect(x: 512 - 623 * ratio, y: 512 - 618 * ratio,
                              width: 1254 * ratio, height: 1254 * ratio))
let master = full.makeImage()!
for size in [16, 32, 128, 256, 512] {
    for multiplier in 1...2 {
        let pixels = size * multiplier
        let c = canvas(pixels)
        c.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
        let suffix = multiplier == 2 ? "@2x" : ""
        let name = "icon_\(size)x\(size)\(suffix).png"
        let data = bitmap.representation(using: .png, properties: [:])!
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}
