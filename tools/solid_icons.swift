// Renders the flat app icon variants: swift tools/solid_icons.swift Assets
// Geometry matches the glossy originals, so switching never shifts the Dock icon.
import AppKit

func rgb(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

let white = 0xFFFFFF
let variants: [(String, Int, [Int])] = [
    ("ruby-solid", 0xD3122E, Array(repeating: white, count: 9)),
    ("classic-solid", 0xF2F2F7, [0xFF3B30, 0xFF9500, 0xFFCC00, 0x34C759, 0x00C7BE,
                                 0x32ADE6, 0x007AFF, 0xAF52DE, 0xFF2D55])
]
for (name, ground, tiles) in variants {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func fill(_ rect: CGRect, _ radius: CGFloat, _ color: Int) {
        let layer = CALayer()
        layer.frame = CGRect(origin: .zero, size: rect.size)
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        layer.backgroundColor = rgb(color)
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        layer.render(in: ctx)
        ctx.restoreGState()
    }
    fill(CGRect(x: 100, y: 100, width: 824, height: 824), 186, ground)
    for i in 0..<9 {
        let x = 212 + CGFloat(i % 3) * 212, y = 636 - CGFloat(i / 3) * 212
        fill(CGRect(x: x, y: y, width: 176, height: 176), 44, tiles[i])
    }
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try rep.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
}
