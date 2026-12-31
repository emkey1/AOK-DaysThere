// Used by screenshots.sh. caption.swift <window.png> <caption> <out.png>
// Sets a window on a 2880 x 1800 background with a caption above it, with no transparency,
// as App Store Connect wants.
import AppKit

let args = CommandLine.arguments
let window = NSBitmapImageRep(data: try! Data(contentsOf: URL(filePath: args[1])))!
let wide = 2880, high = 1800
let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.interpolationQuality = .high
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.20, blue: 0.36, alpha: 1),
           ending: NSColor(srgbRed: 0.04, green: 0.07, blue: 0.15, alpha: 1))!
    .draw(in: NSRect(x: 0, y: 0, width: wide, height: high), angle: -90)
let text = NSAttributedString(string: args[2], attributes: [
    .font: NSFont.systemFont(ofSize: 104, weight: .semibold), .foregroundColor: NSColor.white])
text.draw(at: NSPoint(x: (Double(wide) - text.size().width) / 2, y: 1800 - 142 - text.size().height / 2))
let width = 2240.0, height = width * Double(window.pixelsHigh) / Double(window.pixelsWide)
context.setShadow(offset: CGSize(width: 0, height: -20), blur: 70, color: CGColor(gray: 0, alpha: 0.55))
context.draw(window.cgImage!, in: CGRect(x: (Double(wide) - width) / 2, y: 1800 - 284 - height, width: width, height: height))
try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: args[3]))
