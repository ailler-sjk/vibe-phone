import AppKit

// Builds a macOS-style 1024 icon from the iPhone app icon:
// clips it to the standard rounded shape, scales to the 824pt content area
// and adds a soft drop shadow on a transparent canvas.
let args = CommandLine.arguments
guard args.count >= 3,
      let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(1) }
let output = args[2]

let canvas = 1024
let content: CGFloat = 824
let radius: CGFloat = 185
let inset = (CGFloat(canvas) - content) / 2

let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: canvas, height: canvas, bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(2) }

let rect = CGRect(x: inset, y: inset, width: content, height: content)
let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28,
              color: CGColor(colorSpace: space, components: [0, 0, 0, 0.40]))
ctx.setFillColor(CGColor(colorSpace: space, components: [0, 0, 0, 0.65])!)
ctx.addPath(shape)
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(cg, in: rect)
ctx.restoreGState()

guard let composed = ctx.makeImage() else { exit(3) }
let rep = NSBitmapImageRep(cgImage: composed)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(4) }
do { try png.write(to: URL(fileURLWithPath: output)) } catch { exit(5) }
