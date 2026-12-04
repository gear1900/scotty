// Erzeugt das App-Icon (exakt 1024 × 1024 px, flach, eine Farbe + Weiß).
// Aufruf aus app/:  swift Skripte/erzeuge-icon.swift Scotty/Ressourcen/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let ziel = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let seite = 1024
let farbraum = CGColorSpace(name: CGColorSpace.sRGB)!
guard let c = CGContext(data: nil, width: seite, height: seite, bitsPerComponent: 8, bytesPerRow: 0,
                        space: farbraum, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError() }

// Hintergrund: Akzentfarbe (gleich wie AccentColor hell), deckend, ohne Verlauf.
c.setFillColor(CGColor(srgbRed: 0.106, green: 0.525, blue: 0.333, alpha: 1))
c.fill(CGRect(x: 0, y: 0, width: seite, height: seite))

let weiss = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
c.setStrokeColor(weiss)
c.setFillColor(weiss)
c.setLineWidth(56)
c.setLineCap(.round)
c.setLineJoin(.round)

// Sucher-Ecken
let rand: CGFloat = 250, laenge: CGFloat = 150
let lo = rand, hi = CGFloat(seite) - rand
for (x, y, dx, dy) in [(lo, lo, 1.0, 1.0), (hi, lo, -1.0, 1.0), (lo, hi, 1.0, -1.0), (hi, hi, -1.0, -1.0)] {
    c.move(to: CGPoint(x: x, y: y + dy * laenge))
    c.addLine(to: CGPoint(x: x, y: y))
    c.addLine(to: CGPoint(x: x + dx * laenge, y: y))
    c.strokePath()
}
// Auslöser-Punkt in der Mitte
let r: CGFloat = 112
c.fillEllipse(in: CGRect(x: 512 - r, y: 512 - r, width: 2 * r, height: 2 * r))

let bild = c.makeImage()!
let url = URL(fileURLWithPath: ziel)
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, bild, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("PNG nicht geschrieben") }
print("geschrieben: \(ziel) (\(bild.width) × \(bild.height))")
