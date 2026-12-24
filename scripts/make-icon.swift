import AppKit
import SwiftUI

let symbol = NSImage(contentsOfFile: CommandLine.arguments[1])!
let folder = CommandLine.arguments[2]

/// Draws on a 1024 point canvas.
func drawIcon() {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    NSColor.white.setFill()
    NSBezierPath(cgPath: RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: tile).cgPath).fill()
    symbol.draw(in: tile.insetBy(dx: 172, dy: 172))
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = graphics
        graphics.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        drawIcon()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size)\(suffix).png"))
    }
}
